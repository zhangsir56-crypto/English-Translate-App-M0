"""Offline queue scheduling and failure injection with temporary SQLite databases."""
import json
import sqlite3
import time
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory
from threading import Event, Thread
from unittest.mock import Mock, patch

from benchmark_idle import idle_checks
from transcription_http import TranscriptionServer
from transcription_jobs import QuotaExceeded, RetryUnavailable, TranscriptionJobs


class SchedulingTests(unittest.TestCase):
    def setUp(self):
        root = self.enterContext(TemporaryDirectory())
        self.jobs = TranscriptionJobs(Path(root) / "tasks.db")
        self.server = self.enterContext(TranscriptionServer(0, self.jobs, 500))
        self.audio = (250, b"offline")
        self.stop = Event()

    def enqueue(self, letter="a", owner="owner"):
        return self.jobs.reserve(owner, letter * 64, 250, 500, audio=self.audio)

    @staticmethod
    def recognize(wav, fingerprint, duration):
        return json.dumps({"mediaSHA256": fingerprint,
                           "captions": [{"text": "Test", "startMs": 0, "endMs": 100}]}).encode()

    def test_virtual_day(self):
        self.assertEqual(idle_checks(), [288, 288])

    def test_unknown_preserves_budget_without_blocking_reserved_work(self):
        a, b = self.enqueue(), self.enqueue("b")
        self.jobs.claim(with_audio=True)
        self.jobs.mark_unknown(a)
        self.assertEqual(self.enqueue(), a)
        with self.assertRaises(QuotaExceeded):
            self.enqueue("c")
        with self.assertRaises(RetryUnavailable):
            self.jobs.reserve_retry("owner", a, "a" * 64, 0, "azure", 999, 250, self.audio)
        self.assertIsNone(self.jobs.claim(with_audio=True))
        self.server.quota_ms = 499
        self.assertFalse(self.server.process_one(self.recognize))
        self.server.quota_ms = 500
        self.assertTrue(self.server.process_one(self.recognize))
        self.assertEqual(self.jobs.read("owner", a)["state"], "unknown")
        self.assertEqual(self.jobs.read("owner", b)["state"], "ready")
        self.assertFalse(self.server.process_one(self.recognize))

    def test_youdao_budget_and_due_wakeup(self):
        a, b = self.enqueue(), self.enqueue("b")
        self.jobs.claim(with_audio=True)
        self.jobs.mark_interrupted(a, 0)
        self.jobs.claim(with_audio=True)
        self.jobs.mark_unknown(b)
        self.jobs.reserve_retry("owner", a, "a" * 64, 0, "youdao", 250, 250, self.audio)
        self.assertIsNone(self.jobs.claim(with_audio=True, allow_youdao=True, youdao_limit=249))
        self.assertEqual(self.jobs.claim(with_audio=True, allow_youdao=True, youdao_limit=250)["id"], a)
        now = int(time.time())
        self.jobs.remember_youdao_task(a, 1, "remote", now + 12)
        self.jobs.defer_youdao_poll(a, 1, now + 12)
        self.server.youdao_quota_ms = 250
        with patch("time.time", return_value=now), patch.object(
                self.server.work_event, "wait", side_effect=lambda delay: self.stop.set()) as wait:
            self.server.run_worker(self.stop, self.recognize)
        wait.assert_called_once_with(12)
        self.assertEqual(self.jobs.claim(now + 12, with_audio=True, allow_youdao=True)["remote_id"], "remote")

    def test_commit_between_claim_and_wait_is_not_lost(self):
        empty, committed = Event(), Event()
        self.server.notice_event.clear()
        original = self.jobs.claim
        def claim(**kwargs):
            result = original(**kwargs)
            if result is None and not empty.is_set():
                self.server.notice_event.clear()
                empty.set()
                committed.wait(3)
            return result
        done = Event()
        def recognize(*args):
            done.set()
            return self.recognize(*args)
        with patch.object(self.jobs, "claim", side_effect=claim):
            worker = Thread(target=self.server.run_worker, args=(self.stop, recognize), daemon=True)
            worker.start()
            try:
                self.assertTrue(empty.wait(3))
                task = self.enqueue()
                self.server.work_event.set()
                committed.set()
                self.assertTrue(done.wait(3))
            finally:
                self.stop.set()
                self.server.work_event.set()
                worker.join(3)
            self.assertFalse(worker.is_alive())
            self.assertEqual(self.jobs.read("owner", task)["state"], "ready")
            self.assertTrue(self.server.notice_event.is_set())

    def test_persistent_database_error_backs_off_and_stops(self):
        delays = []
        def wait(seconds):
            delays.append(seconds)
            if len(delays) == 8:
                self.stop.set()
        with (patch.object(self.jobs, "claim", side_effect=sqlite3.OperationalError()),
              patch.object(self.stop, "wait", side_effect=wait),
              self.assertLogs(level="ERROR")):
            self.server.run_worker(self.stop, self.recognize)
        self.assertEqual(delays, [1, 2, 4, 8, 16, 32, 60, 60])

    def test_failed_finalization_does_not_repeat_recognition(self):
        a, b = self.enqueue(), self.enqueue("b")
        recognize = Mock(side_effect=self.recognize)
        finish = self.jobs.finish
        with (patch.object(self.jobs, "finish") as store,
              patch.object(self.jobs, "mark_unknown", side_effect=sqlite3.OperationalError()),
              patch.object(self.stop, "wait", side_effect=[False, SystemExit("unexpected retry")]) as retry,
              patch.object(self.server.work_event, "wait", side_effect=lambda delay: self.stop.set()),
              self.assertLogs(level="ERROR")):
            def fail_first(task, *args, **kwargs):
                if task == a:
                    raise sqlite3.OperationalError()
                return finish(task, *args, **kwargs)
            store.side_effect = fail_first
            self.server.run_worker(self.stop, recognize)
        retry.assert_called_once_with(1)
        self.assertEqual([call.args[1] for call in recognize.call_args_list], ["a" * 64, "b" * 64])
        self.assertEqual(self.jobs.read("owner", a)["state"], "unknown")
        self.assertEqual(self.jobs.read("owner", b)["state"], "ready")

    def test_notice_journal_error_never_resends_attempt(self):
        owner, _ = self.jobs.bind(self.jobs.issue_binding())
        self.jobs.set_push_token(owner, "aa" * 32)
        self.enqueue(owner=owner)
        self.server.process_one(self.recognize)
        send = Mock(return_value=(200, None))
        with (patch.object(self.jobs, "finish_notice", side_effect=sqlite3.OperationalError()),
              patch.object(self.stop, "wait", side_effect=[False, SystemExit("unexpected retry")]) as retry,
              patch.object(self.server.notice_event, "wait", side_effect=lambda delay: self.stop.set()),
              self.assertLogs(level="ERROR")):
            self.server.run_notice_worker(self.stop, send)
        send.assert_called_once()
        retry.assert_called_once_with(1)
        self.assertIsNone(self.jobs.claim_notice())
