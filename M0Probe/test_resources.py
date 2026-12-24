"""OPT-2 local SQLite, upload admission and conversion checks."""
import hashlib
import http.client
import json
import sqlite3
import unittest
import wave
from contextlib import contextmanager
from pathlib import Path
from tempfile import TemporaryDirectory
from types import SimpleNamespace
from threading import Thread
from unittest.mock import patch

from azure_audio import PreparedAudio, prepare_azure_audio
from benchmark_reads import measure
from transcription_http import TranscriptionServer
from transcription_jobs import RETENTION_SECONDS, TranscriptionJobs


class ResourceTests(unittest.TestCase):
    def setUp(self):
        self.root = Path(self.enterContext(TemporaryDirectory()))
        self.jobs = TranscriptionJobs(self.root / "queue.db")
        self.owner, self.token = self.jobs.bind(self.jobs.issue_binding())
        self.fp = "a" * 64

    def test_read_paths_during_write_reservation(self):
        self.assertEqual(measure(rounds=2), (0, 0))
        task = self.jobs.reserve(self.owner, self.fp, 250, 500)
        with self.jobs.transaction() as writer:
            writer.execute("UPDATE transcription_job SET state = 'running' WHERE id = ?", (task,))
            self.assertEqual(self.jobs.authenticate(self.token), self.owner)
            self.assertEqual(self.jobs.task_for_media(self.owner, self.fp), task)
            self.assertEqual(self.jobs.status(self.owner, task, 500, None)["state"], "queued")
            self.assertEqual(self.jobs.read(self.owner, task)["state"], "queued")
        with self.jobs.snapshot() as db, self.assertRaises(sqlite3.OperationalError):
            db.execute("DELETE FROM transcription_job")

    def test_expiry_is_enforced_before_background_cleanup(self):
        now = 1800000000
        task = self.jobs.reserve(self.owner, self.fp, 250, 500, now)
        self.jobs.claim(now)
        result = json.dumps({"mediaSHA256": self.fp, "captions": [
            {"text": "Hi", "startMs": 0, "endMs": 100}]}).encode()
        self.jobs.finish(task, result, now)
        due = now + RETENTION_SECONDS
        self.assertEqual(self.jobs.status(self.owner, task, 500, None, due)["state"], "expired")
        self.assertIsNone(self.jobs.read(self.owner, task, due)["result"])
        self.jobs.claim(due)
        with self.jobs.snapshot() as db:
            row = db.execute("SELECT state, result FROM transcription_job WHERE id = ?", (task,)).fetchone()
            self.assertEqual(tuple(row), ("expired", None))

    def test_download_only_expiry_loop_sleeps_after_cleanup(self):
        from threading import Event
        stop = Event()
        with (TranscriptionServer(0, self.jobs) as server,
              patch.object(self.jobs, "expire", wraps=self.jobs.expire) as expire,
              patch.object(server.work_event, "wait", side_effect=lambda delay: stop.set()) as wait):
            server._run_queue(stop, server.work_event, expire)
        expire.assert_called_once()
        wait.assert_called_once_with(300)

    def test_reuse_never_skips_missing_audio_or_first_retry(self):
        task = self.jobs.reserve(self.owner, self.fp, 250, 500)
        reuse = self.jobs.reusable_upload
        self.assertIsNone(reuse(self.owner, self.fp, None, None))
        audio = (250, b"wav")
        self.jobs.reserve(self.owner, self.fp, 250, 500, audio=audio)
        self.assertIsNone(reuse("other", self.fp, None, None))
        with self.assertRaises(LookupError):
            reuse("other", self.fp, task, 0)
        self.assertEqual(reuse(self.owner, self.fp, None, None), task)
        self.jobs.claim(with_audio=True)
        self.jobs.mark_interrupted(task, 0)
        self.assertIsNone(reuse(self.owner, self.fp, task, 0))
        self.jobs.reserve_retry(self.owner, task, self.fp, 0, "azure", 500, 250, audio)
        self.assertEqual(reuse(self.owner, self.fp, task, 0), task)

    def test_stream_digest_and_bounded_ffmpeg(self):
        src = self.root / "sample.mp3"
        src.write_bytes(b"synthetic")
        digest = hashlib.sha256(b"synthetic")
        with self.assertRaises(ValueError), prepare_azure_audio(src, self.fp, 100, 500):
            self.fail("invalid fingerprint")
        def run(args, **kwargs):
            if args[0] == "ffprobe":
                return SimpleNamespace(stdout=b'{"streams":[{"codec_type":"audio"}],"format":{"duration":"0.25"}}')
            self.assertEqual(args[args.index("-threads") + 1], "1")
            self.assertEqual(args[args.index("-filter_threads") + 1], "1")
            with wave.open(args[-1], "wb") as pcm:
                pcm.setparams((1, 2, 16000, 0, "NONE", "not compressed"))
                pcm.writeframes(bytes(8000))
        with (patch("azure_audio.subprocess.run", side_effect=run),
              patch("azure_audio.hashlib.file_digest", side_effect=AssertionError("reread")),
              prepare_azure_audio(src, digest.hexdigest(), 100, 500, upload_digest=digest) as result):
            self.assertEqual(result.pcm_duration_ms, 250)
        self.assertFalse(result.path.exists())

    def test_upload_overload_and_release_after_failure(self):
        server = self.enterContext(TranscriptionServer(0, self.jobs, 500))
        worker = Thread(target=server.serve_forever)
        worker.start()
        self.addCleanup(worker.join)
        self.addCleanup(server.shutdown)
        body = b"sample"
        def post():
            client = http.client.HTTPConnection("127.0.0.1", server.server_port, timeout=5)
            try:
                client.request("POST", "/v1/tasks", body, {
                    "Authorization": "Bearer " + self.token, "Content-Type": "audio/mpeg",
                    "X-Media-SHA256": hashlib.sha256(body).hexdigest()})
                response = client.getresponse()
                response.read()
                return response.status
            finally:
                client.close()

        @contextmanager
        def convert(source, fingerprint, *args, **kwargs):
            self.assertFalse(server.conversion_slot.acquire(blocking=False))
            yield PreparedAudio(source, fingerprint, 250, 250)

        with server.upload_slots, server.upload_slots, server.upload_slots:
            self.assertEqual(post(), 503)
        with patch("transcription_http.UPLOAD_SECONDS", 0):
            self.assertEqual(post(), 408)
        with patch.object(server.conversion_slot, "acquire", return_value=False):
            self.assertEqual(post(), 503)
        with patch("transcription_http.prepare_azure_audio", side_effect=ValueError()):
            self.assertEqual(post(), 400)
        with patch("transcription_http.prepare_azure_audio", side_effect=convert):
            self.assertEqual(post(), 202)
        for _ in range(3):
            self.assertTrue(server.upload_slots.acquire(blocking=False))
