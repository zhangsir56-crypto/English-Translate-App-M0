"""Offline checks for the Azure task journal and bilingual result."""
import concurrent.futures
import hashlib
import http.client
import json
import unittest
import wave
from contextlib import contextmanager
from pathlib import Path
from tempfile import TemporaryDirectory
from threading import Thread
from unittest.mock import Mock, patch

from azure_audio import PreparedAudio
from transcription_http import MEDIA_MAX_BYTES, TranscriptionServer
from transcript_result import add_chinese_translations
from transcription_jobs import QuotaExceeded, RETENTION_SECONDS, TranscriptionJobs


class TranscriptionTests(unittest.TestCase):
    def setUp(self):
        self.directory = TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        self.db = Path(self.directory.name) / "tasks.sqlite3"
        self.jobs = TranscriptionJobs(self.db)
        self.now = 1800000000

    def result_for(self, fingerprint="a" * 64):
        return json.dumps({"mediaSHA256": fingerprint,
                           "captions": [{"text": "Hello.", "startMs": 20, "endMs": 100}]}).encode()

    def test_device_binding_expires_and_can_only_be_used_once(self):
        expired = self.jobs.issue_binding(self.now)
        with self.assertRaises(LookupError):
            self.jobs.bind(expired, self.now + 600)
        code = self.jobs.issue_binding(self.now)
        device, token = self.jobs.bind(code, self.now)
        with self.assertRaises(LookupError):
            self.jobs.bind(code, self.now)
        self.assertEqual(TranscriptionJobs(self.db).authenticate(token), device)
        self.jobs.revoke_device(device)
        with self.assertRaises(LookupError):
            self.jobs.authenticate(token)

    def test_http_delivery_requires_binding_and_matching_receipt(self):
        code = self.jobs.issue_binding()
        with TranscriptionServer(0, self.jobs) as server:
            thread = Thread(target=server.serve_forever)
            thread.start()
            try:
                connection = http.client.HTTPConnection("127.0.0.1", server.server_port, timeout=5)
                try:
                    def request(method, path, data=None, token=None):
                        headers = {} if token is None else {"Authorization": "Bearer " + token}
                        connection.request(method, path, None if data is None else json.dumps(data), headers)
                        response = connection.getresponse()
                        return response.status, response.getheader("X-Result-SHA256"), response.read()
                    status, _, data = request("POST", "/v1/devices/bind", {"code": code})
                    self.assertEqual(status, 201)
                    device = json.loads(data)
                    token = device["token"]
                    self.assertEqual(request("POST", "/v1/devices/bind", {"code": code})[0], 401)
                    task = self.jobs.reserve(device["deviceId"], "a" * 64, 250, 500)
                    path = "/v1/tasks/" + task
                    media_path = "/v1/tasks/by-media/" + "a" * 64
                    _, other_token = self.jobs.bind(self.jobs.issue_binding())
                    self.assertEqual(request("GET", media_path)[0], 401)
                    status, _, data = request("GET", media_path, token=other_token)
                    self.assertEqual((status, json.loads(data)), (404, {"error": "media_task_not_found"}))
                    status, _, data = request("GET", media_path, token=token)
                    self.assertEqual((status, json.loads(data)), (200, {"taskId": task}))
                    self.assertEqual(request("GET", path)[0], 401)
                    self.assertEqual(request("GET", path, token=token)[0], 200)
                    self.assertEqual(request("GET", path + "/result", token=token)[0], 409)
                    self.jobs.claim()
                    body = self.result_for()
                    digest = self.jobs.finish(task, body)
                    self.assertEqual(request("GET", path + "/result", token=token), (200, digest, body))
                    self.assertEqual(request("POST", path + "/receipt", {"sha256": "b" * 64}, token)[0], 404)
                    for _ in range(2):
                        self.assertEqual(request("POST", path + "/receipt", {"sha256": digest}, token)[0], 200)
                    self.assertEqual(request("GET", path + "/result", token=token)[0], 410)
                    status, _, data = request("GET", media_path, token=token)
                    self.assertEqual((status, json.loads(data)), (200, {"taskId": task}))
                    self.jobs.revoke_device(device["deviceId"])
                    self.assertEqual(request("GET", path, token=token)[0], 401)
                finally:
                    connection.close()
            finally:
                server.shutdown()
                thread.join()

    def test_uploaded_media_runs_once_with_verified_duration_and_quota(self):
        _, token = self.jobs.bind(self.jobs.issue_binding())
        wav = Path(self.directory.name) / "prepared.wav"
        with wave.open(str(wav), "wb") as audio:
            audio.setparams((1, 2, 16000, 0, "NONE", "not compressed"))
            audio.writeframes(bytes(4160 * 2))

        @contextmanager
        def prepare(source, fingerprint, maximum_bytes, maximum_duration_ms):
            if hashlib.sha256(source.read_bytes()).hexdigest() != fingerprint:
                raise ValueError("Media fingerprint mismatch")
            yield PreparedAudio(wav, fingerprint, 250, 260)

        def recognize(stream, fingerprint, duration_ms):
            self.assertEqual(stream.read(), wav.read_bytes())
            self.assertEqual(duration_ms, 250)
            return self.result_for(fingerprint)

        with TranscriptionServer(0, self.jobs, quota_ms=260) as server, \
                patch("transcription_http.prepare_azure_audio", side_effect=prepare) as convert:
            thread = Thread(target=server.serve_forever)
            thread.start()
            try:
                def upload(data, **overrides):
                    headers = {
                        "Authorization": "Bearer " + token, "Content-Type": "audio/mpeg",
                        "X-Media-SHA256": hashlib.sha256(data).hexdigest(),
                    }
                    headers.update(overrides)
                    connection = http.client.HTTPConnection("127.0.0.1", server.server_port, timeout=5)
                    try:
                        connection.request("POST", "/v1/tasks", data, headers)
                        response = connection.getresponse()
                        return response.status, json.loads(response.read())
                    finally:
                        connection.close()

                self.assertEqual(upload(b"x", Authorization="")[0], 401)
                self.assertEqual(upload(b"x", **{"Content-Length": str(MEDIA_MAX_BYTES + 1)})[0], 413)
                self.assertEqual(upload(b"x", **{"Content-Type": "application/pdf"})[0], 415)
                convert.assert_not_called()
                self.assertEqual(upload(b"x", **{"X-Media-SHA256": "b" * 64})[0], 400)

                with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
                    first, duplicate = pool.map(upload, (b"source", b"source"))
                self.assertEqual(first[0], 202)
                self.assertEqual(first, duplicate)
                task = first[1]["taskId"]
                self.assertEqual(upload(b"second"), (409, {"error": "speech_quota_exceeded"}))
                speech = Mock(side_effect=recognize)
                with TranscriptionServer(0, TranscriptionJobs(self.db)) as restarted:
                    self.assertTrue(restarted.process_one(speech))
                    self.assertFalse(restarted.process_one(speech))
                    self.assertEqual(upload(b"source"), first)
                    self.assertFalse(restarted.process_one(speech))
                speech.assert_called_once()
                owner = self.jobs.authenticate(token)
                self.assertEqual(self.jobs.read(owner, task)["state"], "ready")
                with self.jobs.transaction() as db:
                    self.assertEqual(db.execute("SELECT COUNT(*) FROM queued_audio").fetchone()[0], 0)
            finally:
                server.shutdown()
                thread.join()

    def test_provider_failure_and_worker_restart_do_not_resubmit(self):
        for lost_worker in (False, True):
            with self.subTest(lost_worker=lost_worker), TemporaryDirectory() as directory:
                jobs = TranscriptionJobs(Path(directory) / "tasks.sqlite3")
                task = jobs.reserve("owner", "a" * 64, 250, 500, audio=(250, b"wav"))
                recognize = Mock(side_effect=TimeoutError())
                with TranscriptionServer(0, jobs) as server:
                    if lost_worker:
                        self.assertEqual(jobs.claim(with_audio=True)["id"], task)
                        jobs.recover_running()
                        recognize.assert_not_called()
                    else:
                        with self.assertLogs(level="ERROR"):
                            self.assertTrue(server.process_one(recognize))
                        recognize.assert_called_once()
                    self.assertEqual(jobs.read("owner", task)["state"], "unknown")
                    self.assertEqual(jobs.reserve("owner", "a" * 64, 250, 500, audio=(250, b"wav")), task)
                    self.assertFalse(server.process_one(Mock(side_effect=AssertionError)))
                    with jobs.transaction() as db:
                        self.assertEqual(db.execute("SELECT COUNT(*) FROM queued_audio").fetchone()[0], 0)

    def test_retry_and_owner_boundaries(self):
        def submit(_):
            return TranscriptionJobs(self.db).reserve("owner", "a" * 64, 250, 250, self.now)

        with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
            result = set(pool.map(submit, range(8)))
        self.assertEqual(len(result), 1)
        task = result.pop()
        resumed = TranscriptionJobs(self.db)
        self.assertEqual(resumed.read("owner", task, self.now)["state"], "queued")
        self.assertEqual(resumed.claim(self.now)["id"], task)
        with self.assertRaises(QuotaExceeded):
            resumed.reserve("owner", "b" * 64, 1, 250, self.now)
        with self.assertRaises(LookupError):
            resumed.read("another-owner", task, self.now)
        resumed.mark_unknown(task)
        self.assertEqual(resumed.read("owner", task, self.now)["state"], "unknown")
        self.assertIsNone(resumed.claim(self.now))

    def test_delivery_is_owner_bound_and_idempotent(self):
        task = self.jobs.reserve("owner", "a" * 64, 250, 500, self.now)
        self.assertEqual(self.jobs.claim(self.now)["id"], task)
        body = self.result_for()
        with self.assertRaises(ValueError):
            self.jobs.finish(task, self.result_for("b" * 64), self.now)
        self.assertEqual(self.jobs.read("owner", task, self.now)["state"], "running")
        digest = self.jobs.finish(task, body, self.now)
        self.assertEqual(digest, hashlib.sha256(body).hexdigest())
        self.assertFalse(self.jobs.acknowledge("other", task, digest, self.now))
        self.assertFalse(self.jobs.acknowledge("owner", task, "wrong", self.now))
        self.assertEqual(self.jobs.read("owner", task, self.now)["result"], body)
        self.assertTrue(self.jobs.acknowledge("owner", task, digest, self.now))
        self.assertTrue(TranscriptionJobs(self.db).acknowledge("owner", task, digest, self.now))
        self.assertEqual(self.jobs.read("owner", task, self.now), dict(state="delivered", digest=digest, result=None))

    def test_ready_result_expires_even_after_polling(self):
        task = self.jobs.reserve("owner", "a" * 64, 250, 500, self.now)
        self.jobs.claim(self.now)
        self.jobs.finish(task, self.result_for(), self.now)
        self.assertEqual(self.jobs.read("owner", task, self.now + RETENTION_SECONDS - 1)["state"], "ready")
        expired = self.jobs.read("owner", task, self.now + RETENTION_SECONDS)
        self.assertEqual(expired["state"], "expired")
        self.assertIsNone(expired["result"])

    def test_bilingual_extension_does_not_mutate_english(self):
        rows = [{"text": "Hello.", "startMs": 20, "endMs": 100},
                {"text": "Goodbye.", "startMs": 120, "endMs": 200}]
        original = json.dumps({"mediaSHA256": "a" * 64, "captions": rows}).encode()
        for incomplete in ([], ["one"], ["one", " "], "ab"):
            with self.assertRaises(ValueError):
                add_chinese_translations(original, incomplete)
        translated = json.loads(add_chinese_translations(original, ["你好。", "再见。"]))["captions"]
        self.assertEqual(translated, [dict(rows[0], translation="你好。"),
                                      dict(rows[1], translation="再见。")])
        self.assertEqual(json.loads(original)["captions"], rows)


if __name__ == "__main__":
    unittest.main()
