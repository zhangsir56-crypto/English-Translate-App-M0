"""Offline checks for the Azure task journal and bilingual result."""
import concurrent.futures
import hashlib
import http.client
import json
import sqlite3
import unittest
import wave
from contextlib import closing, contextmanager
from datetime import datetime, timezone
from io import BytesIO
from pathlib import Path
from tempfile import TemporaryDirectory
from threading import Thread
from types import SimpleNamespace
from unittest.mock import Mock, patch
from urllib.parse import parse_qs

from apns import TOPIC, completion_message
from azure_audio import PreparedAudio
from azure_recognition import ConfirmedInterruption, IncompleteRecognition, recognize_pcm
from azure_translation import TranslationError, request_azure_batch, translate_english
from transcription_http import MEDIA_MAX_BYTES, TranscriptionServer
from transcript_result import add_chinese_translations
from transcription_jobs import QuotaExceeded, RETENTION_SECONDS, RetryUnavailable, TranscriptionJobs, read_translation_meter
from youdao_recognition import YoudaoRecognition, encode_youdao_transcript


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
        def prepare(source, fingerprint, maximum_bytes, maximum_duration_ms, *, upload_digest):
            self.assertEqual(upload_digest.hexdigest(), fingerprint)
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
                def upload(data, *, send_body=True, **overrides):
                    headers = {
                        "Authorization": "Bearer " + token, "Content-Type": "audio/mpeg",
                        "X-Media-SHA256": hashlib.sha256(data).hexdigest(),
                        "X-Subtitle-Language": "en-zh", "Content-Length": str(len(data)),
                    }
                    headers.update(overrides)
                    connection = http.client.HTTPConnection("127.0.0.1", server.server_port, timeout=5)
                    try:
                        connection.request("POST", "/v1/tasks", data if send_body else None, headers)
                        response = connection.getresponse()
                        return response.status, json.loads(response.read())
                    finally:
                        connection.close()

                self.assertEqual(upload(b"x", send_body=False, Authorization="")[0], 401)
                self.assertEqual(upload(b"x", send_body=False, **{"Content-Length": str(MEDIA_MAX_BYTES + 1)})[0], 413)
                self.assertEqual(upload(b"x", send_body=False, **{"Content-Type": "application/pdf"})[0], 415)
                self.assertEqual(upload(b"x", send_body=False, **{"X-Subtitle-Language": "zh"})[0], 400)
                convert.assert_not_called()
                self.assertEqual(upload(b"x", **{"X-Media-SHA256": "b" * 64})[0], 400)

                with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
                    first, duplicate = pool.map(upload, (b"source", b"source"))
                self.assertEqual(first[0], 202)
                self.assertTrue(server.work_event.is_set())
                self.assertEqual(first, duplicate)
                self.assertEqual(convert.call_count, 1)
                task = first[1]["taskId"]
                self.assertEqual(upload(b"second"), (409, {"error": "speech_quota_exceeded"}))
                speech = Mock(side_effect=recognize)
                translation = Mock(side_effect=lambda data, *_: add_chinese_translations(data, ["你好。"]))
                with TranscriptionServer(0, TranscriptionJobs(self.db), translate=translation) as restarted:
                    self.assertTrue(restarted.process_one(speech))
                    self.assertFalse(restarted.process_one(speech))
                    convert.reset_mock()
                    self.assertEqual(upload(b"source"), first)
                    self.assertEqual(upload(b"wrong", **{"X-Media-SHA256": hashlib.sha256(b"source").hexdigest()})[0], 400)
                    convert.assert_not_called()
                    self.assertFalse(restarted.process_one(speech))
                speech.assert_called_once()
                translation.assert_called_once()
                owner = self.jobs.authenticate(token)
                stored = self.jobs.read(owner, task)
                self.assertEqual(stored["state"], "ready")
                self.assertEqual(json.loads(stored["result"])["captions"][0]["translation"], "你好。")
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

    def test_only_azure_connection_cancel_confirms_an_interruption(self):
        for code, expected in (("ConnectionFailure", ConfirmedInterruption),
                               ("AuthenticationFailure", IncompleteRecognition)):
            with self.subTest(code=code):
                buffer = BytesIO()
                with wave.open(buffer, "wb") as audio:
                    audio.setparams((1, 2, 16000, 0, "NONE", "not compressed"))
                    audio.writeframes(bytes(250 * 2))
                buffer.seek(0)
                with wave.open(buffer, "rb") as audio:
                    stream, recognizer = Mock(), Mock()

                    def send_then_cancel(_):
                        callback = recognizer.canceled.connect.call_args.args[0]
                        callback(SimpleNamespace(cancellation_details=SimpleNamespace(
                            reason=SimpleNamespace(name="Error"), code=SimpleNamespace(name=code),
                        )))

                    stream.write.side_effect = send_then_cancel
                    with self.assertRaises(expected) as failure:
                        recognize_pcm(audio, stream, recognizer)
                    self.assertIs(type(failure.exception), expected)
                    recognizer.stop_continuous_recognition_async.assert_called_once()

    def test_azure_retry_rejects_unknown_running_wrong_owner_and_over_budget(self):
        task = self.jobs.reserve("owner", "a" * 64, 250, 500, audio=(250, b"full wav"))
        self.jobs.claim(with_audio=True)

        def retry(quota=500, owner="owner", provider="azure"):
            return self.jobs.reserve_retry(owner, task, "a" * 64, 0, provider, quota, 250, (250, b"full wav"))

        with self.assertRaises(RetryUnavailable):
            retry()
        self.jobs.mark_unknown(task)
        with self.assertRaises(RetryUnavailable):
            retry()
        self.assertEqual(self.jobs.status("owner", task, 500, None), {"state": "unknown"})
        with self.jobs.transaction() as db:
            db.execute("UPDATE transcription_job SET state = 'running' WHERE id = ?", (task,))
        self.jobs.mark_interrupted(task, 0)
        with self.assertRaises(LookupError):
            retry(owner="other")
        with self.assertRaises(QuotaExceeded):
            retry(quota=499)
        with self.assertRaises(RetryUnavailable):
            retry(provider="youdao", quota=None)
        self.assertEqual(self.jobs.status("owner", task, 500, None)["retry"],
                         dict(number=0, durationMs=250, azureUsedMs=250, azureQuotaMs=500, youdaoEnabled=False))

        with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
            self.assertEqual(set(pool.map(lambda _: retry(), range(6))), {task})
        with self.assertRaises(QuotaExceeded):
            self.jobs.reserve("owner", "b" * 64, 1, 500)
        with TranscriptionServer(0, TranscriptionJobs(self.db)) as restarted:
            def recognize(stream, fingerprint, duration):
                self.assertEqual((stream.read(), fingerprint, duration), (b"full wav", "a" * 64, 250))
                return self.result_for()

            azure = Mock(side_effect=recognize)
            self.assertTrue(restarted.process_one(azure))
            self.assertFalse(restarted.process_one(azure))
            azure.assert_called_once()
        self.assertEqual(self.jobs.read("owner", task)["state"], "ready")

    def test_late_original_result_wins_and_releases_unstarted_retry(self):
        task = self.jobs.reserve("owner", "a" * 64, 250, 500, audio=(250, b"wav"))
        with TranscriptionServer(0, self.jobs) as server:
            self.assertTrue(server.process_one(Mock(side_effect=ConfirmedInterruption())))
            self.jobs.reserve_retry("owner", task, "a" * 64, 0, "azure", 500, 250, (250, b"wav"))
            original_digest = self.jobs.finish(task, self.result_for())
            self.assertEqual(self.jobs.reserve_retry("owner", task, "a" * 64, 0, "youdao", 500,
                                                    250, (250, b"wav")), task)
            recognize = Mock()
            self.assertFalse(server.process_one(recognize))
            recognize.assert_not_called()
            self.assertTrue(self.jobs.acknowledge("owner", task, original_digest))
            with self.jobs.transaction() as db:
                self.assertEqual(db.execute("SELECT COUNT(*) FROM transcription_retry").fetchone()[0], 0)
            self.jobs.reserve("owner", "b" * 64, 250, 500)

    def test_retry_http_binds_task_to_media_and_two_choices_cannot_both_run(self):
        owner, token = self.jobs.bind(self.jobs.issue_binding())
        other, other_token = self.jobs.bind(self.jobs.issue_binding())
        original = b"synthetic original"
        fingerprint = hashlib.sha256(original).hexdigest()
        task = self.jobs.reserve(owner, fingerprint, 250, 500, audio=(250, b"prepared"), bilingual=True)
        wav = Path(self.directory.name) / "prepared.wav"
        wav.write_bytes(b"prepared")
        azure = Mock(side_effect=ConfirmedInterruption())
        youdao = Mock()

        @contextmanager
        def prepare(source, digest, *_, upload_digest):
            self.assertEqual(upload_digest.hexdigest(), digest)
            if hashlib.sha256(source.read_bytes()).hexdigest() != digest:
                raise ValueError("Wrong media")
            yield PreparedAudio(wav, digest, 250, 250)

        with TranscriptionServer(0, self.jobs, 249, youdao=youdao, youdao_quota_ms=249) as server, \
                patch("transcription_http.prepare_azure_audio", side_effect=prepare):
            thread = Thread(target=server.serve_forever)
            thread.start()
            try:
                path = f"/v1/tasks/{task}"

                def request(provider=None, credential=token, data=original):
                    headers = {"Authorization": "Bearer " + credential}
                    if provider is not None:
                        headers.update({"Content-Type": "audio/mpeg", "X-Retry-Number": "0",
                                        "X-Retry-Provider": provider,
                                        "X-Media-SHA256": hashlib.sha256(data).hexdigest()})
                    connection = http.client.HTTPConnection("127.0.0.1", server.server_port, timeout=5)
                    try:
                        connection.request("GET" if provider is None else "POST",
                                           path if provider is None else path + "/retry",
                                           None if provider is None else data, headers)
                        response = connection.getresponse()
                        return response.status, json.loads(response.read())
                    finally:
                        connection.close()

                self.assertEqual(request(), (200, {"state": "queued"}))
                self.assertEqual(request("azure"), (412, {"error": "retry_unavailable"}))
                self.assertTrue(server.process_one(azure))
                self.assertEqual(request()[1]["retry"]["azureUsedMs"], 250)
                self.assertEqual(request("azure", other_token)[0], 404)
                self.assertEqual(request("youdao", data=b"wrong media")[0], 404)
                self.assertEqual(request("youdao")[1]["error"], "speech_quota_exceeded")
                server.quota_ms, server.youdao_quota_ms = 500, 250
                with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
                    responses = list(pool.map(request, ("azure", "youdao")))
                self.assertEqual(responses, [(202, {"taskId": task})] * 2)
                self.assertTrue(server.work_event.is_set())
                self.assertIsNone(self.jobs.task_for_media(other, fingerprint))
                with self.jobs.transaction() as db:
                    self.assertEqual(db.execute("SELECT COUNT(*) FROM transcription_retry").fetchone()[0], 1)
                    self.assertEqual(db.execute("SELECT state FROM transcription_job WHERE id = ?", (task,))
                                     .fetchone()[0], "retry_queued")
                azure.assert_called_once()
                youdao.submit.assert_not_called()
            finally:
                server.shutdown()
                thread.join()

    def test_youdao_known_id_recovers_after_merge_reply_or_worker_is_lost(self):
        task = self.jobs.reserve("owner", "a" * 64, 250, 500, audio=(250, b"wav"), bilingual=True)
        azure = Mock(side_effect=ConfirmedInterruption())
        youdao = Mock()
        self.assertEqual(self.jobs.task_for_media("owner", "a" * 64), task)

        def merge_with_lost_reply(_audio, remember):
            remember("saved-youdao-id")
            # Simulate a restarted backend seeing this exact crash window.
            TranscriptionJobs(self.db).recover_running()
            raise TimeoutError()

        youdao.submit.side_effect = merge_with_lost_reply
        youdao.poll.side_effect = (TimeoutError(), None, self.result_for())
        translate = Mock(side_effect=lambda data, *_: add_chinese_translations(data, ["你好。"]))
        with patch("transcription_http.POLL_SECONDS", 0):
            with TranscriptionServer(0, self.jobs, youdao=youdao, youdao_quota_ms=250) as server:
                self.assertTrue(server.process_one(azure))
                self.jobs.reserve_retry("owner", task, "a" * 64, 0, "youdao", 250, 250, (250, b"wav"))
                with self.assertLogs(level="WARNING"):
                    self.assertTrue(server.process_one(azure))
            with TranscriptionServer(0, TranscriptionJobs(self.db), translate=translate,
                                     youdao=youdao, youdao_quota_ms=250) as restarted:
                self.assertEqual(self.jobs.status("owner", task, 500, 250),
                                 {"state": "polling", "provider": "youdao"})
                for _ in range(3):
                    self.assertTrue(restarted.process_one(azure))
                self.assertFalse(restarted.process_one(azure))
        azure.assert_called_once()
        youdao.submit.assert_called_once()
        self.assertEqual([call.args[0] for call in youdao.poll.call_args_list], ["saved-youdao-id"] * 3)
        translate.assert_called_once()
        saved = self.jobs.read("owner", task)
        self.assertEqual(json.loads(saved["result"])["captions"][0]["translation"], "你好。")
        self.assertTrue(self.jobs.acknowledge("owner", task, saved["digest"]))
        self.assertIsNone(self.jobs.read("owner", task)["result"])

    def test_youdao_missing_prepare_reply_freezes_same_task_without_resubmitting(self):
        task = self.jobs.reserve("owner", "a" * 64, 250, 500, audio=(250, b"wav"))
        azure = Mock(side_effect=ConfirmedInterruption())
        youdao = Mock()
        youdao.submit.side_effect = TimeoutError()
        with TranscriptionServer(0, self.jobs, youdao=youdao, youdao_quota_ms=250) as server:
            self.assertTrue(server.process_one(azure))
            self.jobs.reserve_retry("owner", task, "a" * 64, 0, "youdao", 250, 250, (250, b"wav"))
            with self.assertLogs(level="ERROR"):
                self.assertTrue(server.process_one(azure))
            self.jobs.recover_running()
            self.assertEqual(self.jobs.status("owner", task, 500, 250), {"state": "unknown", "provider": "youdao"})
            self.assertEqual(self.jobs.reserve_retry("owner", task, "a" * 64, 0, "azure", 500,
                                                    250, (250, b"wav")), task)
            with self.assertRaises(RetryUnavailable):
                self.jobs.reserve_retry("owner", task, "a" * 64, 1, "azure", 500, 250, (250, b"wav"))
            self.assertFalse(server.process_one(azure))
        azure.assert_called_once()
        youdao.submit.assert_called_once()
        youdao.poll.assert_not_called()

    def test_youdao_slices_keep_order_and_only_complete_timestamps_are_published(self):
        provider = YoudaoRecognition("test-app", "test-secret")
        original = bytes(1025)
        segments = [
            dict(sentence="First. Again.", partial=True, words=["First.", "Again."],
                 word_timestamps=[20, 100], word_timestamps_eds=[95, 120]),
            dict(sentence="Last.", partial=False, words=["Last."],
                 word_timestamps=[200], word_timestamps_eds=[242]),
        ]
        events = []

        def request(stage, fields, audio=None):
            events.append(stage)
            if stage == "prepare":
                self.assertEqual((fields["sliceNum"], fields["fileSize"], fields["format"]), ("2", "1025", "wav"))
                return "test-id"
            self.assertEqual(fields["q"], "test-id")
            if stage == "upload":
                self.assertEqual(len(audio), 1024 if fields["sliceId"] == "1" else 1)
            if stage == "get_progress":
                return [{"status": "9", "taskId": "test-id"}]
            if stage == "get_result":
                return segments

        with patch.object(provider, "request", side_effect=request), patch("youdao_recognition.SLICE_BYTES", 1024):
            provider.submit(original, lambda value: events.append(value))
            result = json.loads(provider.poll("test-id", "a" * 64, 250))
        self.assertEqual(events, ["prepare", "test-id", "upload", "upload", "merge", "get_progress", "get_result"])
        self.assertEqual([(cue["startMs"], cue["endMs"]) for cue in result["captions"]],
                         [(20, 95), (100, 120), (200, 242)])
        segments[-1]["partial"] = True
        with self.assertRaises(ValueError):
            encode_youdao_transcript(segments, "a" * 64, 250)

    def test_youdao_clamps_only_a_small_final_word_end_overflow(self):
        duration_ms = 29651
        preceding = dict(sentence="First.", partial=True, words=["First."],
                         word_timestamps=[29100], word_timestamps_eds=[29400])
        for provider_end in (29670, duration_ms + 30):
            with self.subTest(provider_end=provider_end):
                final = dict(sentence="Last.", partial=False, words=["Last."],
                             word_timestamps=[29610], word_timestamps_eds=[provider_end])
                result = json.loads(encode_youdao_transcript([preceding, final], "a" * 64, duration_ms))
                self.assertEqual(result["captions"], [
                    dict(text="First.", startMs=29100, endMs=29400, wordTimes=[[29100, 29400]]),
                    dict(text="Last.", startMs=29610, endMs=duration_ms, wordTimes=[[29610, duration_ms]]),
                ])
                self.assertEqual(final["word_timestamps_eds"], [provider_end])

    def test_youdao_still_rejects_unsafe_word_boundaries(self):
        duration_ms = 29651
        for case, starts, ends in (
            ("beyond allowance", [29100, 29610], [29400, duration_ms + 31]),
            ("starts at media end", [29100, duration_ms], [29400, 29670]),
            ("overlaps the previous word", [29100, 29390], [29400, 29670]),
            ("ends before it starts", [29100, 29610], [29400, 29500]),
            ("nonfinal word past media end", [29100, 29610], [29660, 29640]),
        ):
            with self.subTest(case=case):
                result = [dict(sentence="First. Last.", partial=False, words=["First.", "Last."],
                               word_timestamps=starts, word_timestamps_eds=ends)]
                with self.assertRaisesRegex(ValueError, "Invalid Youdao word time"):
                    encode_youdao_transcript(result, "a" * 64, duration_ms)

    def test_youdao_transport_signs_form_and_sends_raw_audio(self):
        provider = YoudaoRecognition("test-app", "test-secret")
        with patch("youdao_recognition.http.client.HTTPSConnection") as connect, \
                patch("youdao_recognition.time.time", return_value=self.now):
            connection = connect.return_value
            response = connection.getresponse.return_value
            response.status = 200
            response.read.side_effect = (b'{"errorCode":"0","result":"id"}', b'{"errorCode":"0","result":null}')
            self.assertEqual(provider.request("prepare", {"format": "wav"}), "id")
            method, path, body, headers = connection.request.call_args.args
            self.assertEqual((method, path), ("POST", "/api/audio/prepare"))
            self.assertEqual(headers["Content-Type"], "application/x-www-form-urlencoded")
            fields = parse_qs(body.decode())
            expected = hashlib.sha256(f"test-app{fields['salt'][0]}{self.now}test-secret".encode()).hexdigest()
            self.assertEqual(fields["sign"], [expected])
            provider.request("upload", {"q": "id", "sliceId": "1"}, b"RIFF\x00\xff")
            _, path, body, headers = connection.request.call_args.args
            self.assertEqual(path, "/api/audio/upload")
            self.assertTrue(headers["Content-Type"].startswith("multipart/form-data; boundary="))
            self.assertIn(b'name="file"; filename="lesson.wav"', body)
            self.assertIn(b"\r\n\r\nRIFF\x00\xff\r\n", body)
            connect.assert_called_with("openapi.youdao.com", timeout=30)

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

    def test_azure_meter_records_per_response_even_if_body_is_invalid(self):
        record = Mock()
        with patch("azure_translation.HTTPSConnection") as connect:
            response = connect.return_value.getresponse.return_value
            response.status = 200
            response.read.return_value = b"[]"
            response.getheader.return_value = "56"
            self.assertEqual(request_azure_batch([], 1, key="test", region=None, record_usage=record), [])
            response.getheader.assert_called_with("X-metered-usage")
            response.getheader.return_value = "14"
            response.read.return_value = b"invalid JSON"
            with self.assertRaises(TranslationError):
                request_azure_batch([], 1, key="test", region=None, record_usage=record)
            response.read.return_value = b"[]"
            for header in (None, "-10"):
                response.getheader.return_value = header
                self.assertEqual(request_azure_batch([], 1, key="test", region=None, record_usage=record), [])
        self.assertEqual([entry.args for entry in record.call_args_list], [(56,), (14,), (None,), (None,)])

    def test_translation_meter_persists_and_resets_at_china_month_boundary(self):
        boundary = int(datetime(2027, 1, 1, tzinfo=timezone.utc).timestamp()) - 8 * 3600
        self.jobs.reserve_translation(50, 50, now=boundary - 1)
        with concurrent.futures.ThreadPoolExecutor() as pool:
            list(pool.map(lambda _: self.jobs.record_translation_usage(30, now=boundary - 1), range(8)))
        reopened = TranscriptionJobs(self.db)
        reopened.record_translation_usage(None, now=boundary - 1)
        reopened.record_translation_usage(7, now=boundary)
        self.assertEqual(read_translation_meter(self.db, now=boundary - 1), {
            "month": "2026-12",
            "metered_chars": 240,
            "unmetered_responses": 1,
            "estimated_f0_remaining_chars": 1_999_760,
        })
        self.assertEqual(read_translation_meter(self.db, now=boundary), {
            "month": "2027-01",
            "metered_chars": 7,
            "unmetered_responses": 0,
            "estimated_f0_remaining_chars": 1_999_993,
        })
        with self.assertRaises(QuotaExceeded):
            reopened.reserve_translation(1, 50, now=boundary - 1)

    def test_translation_meter_write_error_is_logged_without_failing_translation(self):
        with patch.object(self.jobs, "transaction", side_effect=sqlite3.OperationalError("disk is full")):
            with self.assertLogs(level="ERROR") as logs:
                self.jobs.record_translation_usage(56)
        self.assertIn("Could not record Azure Translator metered usage", logs.output[0])

    def test_bilingual_context_extracts_only_the_target_and_reserves_before_call(self):
        fingerprint = "a" * 64
        cues = [{"text": f"Line {i} < &", "startMs": i * 200, "endMs": (i + 1) * 200} for i in range(26)]
        english = json.dumps({"mediaSHA256": fingerprint, "captions": cues}).encode()
        reserve = Mock()
        requests = []

        def batch(entries, timeout):
            reserve.assert_called_once()
            self.assertGreater(timeout, 0)
            requests.append(entries)
            return [{"translations": [{"to": "zh-Hans", "text": "<p>上一句 <b>中文 &amp; 文本</b> 下一句</p>"}]}
                    for _ in entries]

        result = translate_english(english, fingerprint, 5200, batch, reserve)
        self.assertEqual([len(entries) for entries in requests], [25, 1])
        self.assertEqual(requests[0][0]["Text"], "<p><b>Line 0 &lt; &amp;</b> Line 1 &lt; &amp;</p>")
        self.assertEqual(requests[0][1]["Text"],
                         "<p>Line 0 &lt; &amp; <b>Line 1 &lt; &amp;</b> Line 2 &lt; &amp;</p>")
        self.assertEqual(requests[1][0]["Text"], "<p>Line 24 &lt; &amp; <b>Line 25 &lt; &amp;</b></p>")
        total = sum(len(entry["Text"].encode("utf-16-le")) // 2 for entries in requests for entry in entries)
        reserve.assert_called_once_with(total)
        combined = json.loads(result)["captions"]
        self.assertEqual([cue.pop("translation") for cue in combined], ["中文 & 文本"] * len(cues))
        self.assertEqual(combined, cues)

    def test_bilingual_rejects_missing_markers_and_checks_budget_before_network(self):
        fingerprint = "a" * 64
        english = self.result_for(fingerprint)
        provider = Mock()
        with self.assertRaises(QuotaExceeded):
            translate_english(english, fingerprint, 250, provider,
                              lambda count: self.jobs.reserve_translation(count, 0))
        provider.assert_not_called()

        provider.return_value = [{"translations": [{"to": "zh-Hans", "text": "<p><b>你好</b><b>重复</b></p>"}]}]
        with self.assertRaises(TranslationError):
            translate_english(english, fingerprint, 250, provider,
                              lambda count: self.jobs.reserve_translation(count, 10_000))
        provider.assert_called_once()
        self.assertNotIn("translation", json.loads(english)["captions"][0])

    def test_bilingual_worker_defaults_to_english_and_preserves_it_on_translation_failure(self):
        jobs = self.jobs
        translator = Mock(side_effect=TranslationError("bad result"))
        recognize = Mock(side_effect=lambda wav, fingerprint, duration: self.result_for(fingerprint))
        with TranscriptionServer(0, jobs, translate=translator) as server:
            english = jobs.reserve("owner", "a" * 64, 250, 750, audio=(250, b"wav"))
            self.assertTrue(server.process_one(recognize))
            translator.assert_not_called()
            bilingual = jobs.reserve("owner", "b" * 64, 250, 750, audio=(250, b"wav"), bilingual=True)
            with self.assertLogs(level="WARNING"):
                self.assertTrue(server.process_one(recognize))
            translator.assert_called_once()
            self.assertEqual(jobs.read("owner", bilingual)["result"], self.result_for("b" * 64))
            translator.side_effect = lambda data, *_: add_chinese_translations(data, ["你好。"])
            successful = jobs.reserve("owner", "c" * 64, 250, 750, audio=(250, b"wav"), bilingual=True)
            self.assertTrue(server.process_one(recognize))
            self.assertEqual(json.loads(jobs.read("owner", successful)["result"])["captions"][0]["translation"], "你好。")
            self.assertEqual(jobs.read("owner", english)["result"], self.result_for())
            self.assertEqual(recognize.call_count, 3)

    def test_worker_restart_publishes_saved_english_without_resubmitting_speech(self):
        task = self.jobs.reserve("owner", "a" * 64, 250, 500, self.now, audio=(250, b"wav"), bilingual=True)
        self.jobs.claim(self.now, with_audio=True)
        self.jobs.finish(task, self.result_for(), self.now, pending_translation=True)
        self.assertEqual(self.jobs.read("owner", task, self.now)["state"], "running")

        restarted = TranscriptionJobs(self.db)
        restarted.recover_running()
        self.assertEqual(restarted.read("owner", task, self.now)["state"], "ready")
        self.assertEqual(restarted.read("owner", task, self.now)["result"], self.result_for())
        self.assertIsNone(restarted.claim(self.now, with_audio=True))

    def test_existing_queued_audio_migrates_to_english_only_and_supports_rollback(self):
        older_db = Path(self.directory.name) / "old.sqlite3"
        with closing(sqlite3.connect(older_db)) as db, db:
            db.execute("""
                CREATE TABLE transcription_job (
                    id TEXT PRIMARY KEY, owner TEXT NOT NULL, fingerprint TEXT NOT NULL,
                    duration_ms INTEGER NOT NULL, quota_month TEXT NOT NULL, state TEXT NOT NULL,
                    result BLOB, digest TEXT, expires_at INTEGER, UNIQUE (owner, fingerprint)
                )
            """)
            db.execute("CREATE TABLE queued_audio (task_id TEXT PRIMARY KEY, media_duration_ms INTEGER, wav BLOB)")
            db.execute("""
                INSERT INTO transcription_job (id, owner, fingerprint, duration_ms, quota_month, state)
                VALUES (?, ?, ?, ?, ?, 'queued')
            """, ("older", "owner", "a" * 64, 250, "2027-01"))
            db.execute("INSERT INTO queued_audio VALUES (?, ?, ?)", ("older", 250, b"wav"))
        jobs = TranscriptionJobs(older_db)
        task = jobs.claim(self.now, with_audio=True)
        self.assertEqual((task["id"], task["bilingual"], task["wav"]), ("older", 0, b"wav"))
        with jobs.transaction() as db:
            db.execute("""
                INSERT INTO transcription_job (id, owner, fingerprint, duration_ms, quota_month, state)
                VALUES (?, ?, ?, ?, ?, 'queued')
            """, ("rollback", "owner", "b" * 64, 250, "2027-01"))
            db.execute("INSERT INTO queued_audio VALUES (?, ?, ?)", ("rollback", 250, b"wav"))
            self.assertEqual(db.execute("SELECT bilingual FROM transcription_job WHERE id = 'rollback'").fetchone()[0], 0)

    def test_supplement_endpoint_authenticates_and_translates_without_creating_audio_job(self):
        owner, token = self.jobs.bind(self.jobs.issue_binding())
        fingerprint = "a" * 64
        english = self.result_for()
        translator = Mock(side_effect=lambda data, *_: add_chinese_translations(data, ["你好。"]))
        with TranscriptionServer(0, self.jobs, translate=translator) as server:
            thread = Thread(target=server.serve_forever)
            thread.start()

            def request(credential=None):
                headers = {"Content-Type": "application/json", "X-Media-SHA256": fingerprint,
                           "X-Media-Duration-Ms": "250"}
                if credential:
                    headers["Authorization"] = "Bearer " + credential
                connection = http.client.HTTPConnection("127.0.0.1", server.server_port, timeout=5)
                try:
                    connection.request("POST", "/v1/translations", english if credential else None, headers)
                    response = connection.getresponse()
                    return response.status, response.getheader("X-Result-SHA256"), response.read()
                finally:
                    connection.close()

            try:
                self.assertEqual(request()[0], 401)
                translator.assert_not_called()
                status, digest, result = request(token)
                self.assertEqual(status, 200)
                self.assertEqual(digest, hashlib.sha256(result).hexdigest())
                self.assertEqual(json.loads(result)["captions"][0]["translation"], "你好。")
                translator.assert_called_once_with(english, fingerprint, 250)
                translator.side_effect = QuotaExceeded()
                self.assertEqual(request(token)[0], 409)
                translator.side_effect = TranslationError()
                self.assertEqual(request(token)[0], 502)
                self.assertIsNone(self.jobs.task_for_media(owner, fingerprint))
            finally:
                server.shutdown()
                thread.join()

    def test_apns_only_claims_ready_task_once_and_leaves_subtitles_available(self):
        owner, _ = self.jobs.bind(self.jobs.issue_binding())
        self.jobs.set_push_token(owner, "ee" * 32)
        task = self.jobs.reserve(owner, "a" * 64, 250, 500)
        self.jobs.claim()
        self.jobs.finish(task, self.result_for(), pending_translation=True)
        provider = Mock(return_value=(200, None))
        with TranscriptionServer(0, self.jobs) as server:
            self.assertFalse(server.process_notice(provider))
            self.jobs.finish(task, self.result_for())
            with concurrent.futures.ThreadPoolExecutor(max_workers=3) as pool:
                attempts = list(pool.map(lambda _: server.process_notice(provider), range(3)))
            self.assertEqual(attempts.count(True), 1)
        provider.assert_called_once()
        notice = provider.call_args.args[0]
        headers, payload = completion_message(notice)
        self.assertEqual(headers["apns-topic"], TOPIC)
        self.assertEqual(headers["apns-push-type"], "alert")
        self.assertEqual(headers["apns-collapse-id"], task)
        self.assertEqual(payload["taskId"], task)
        self.assertEqual(payload["mediaSHA256"], "a" * 64)
        self.assertNotIn("Hello.", json.dumps(payload))
        self.assertNotIn(notice["token"], json.dumps(payload))
        restarted = TranscriptionJobs(self.db)
        self.assertIsNone(restarted.claim_notice())
        self.assertEqual(restarted.read(owner, task)["result"], self.result_for())

    def test_apns_uncertain_attempt_is_not_sent_again_and_revocation_keeps_results(self):
        owner, _ = self.jobs.bind(self.jobs.issue_binding())
        self.jobs.set_push_token(owner, "aa" * 32)
        task = self.jobs.reserve(owner, "a" * 64, 250, 500)
        self.jobs.claim()
        self.jobs.finish(task, self.result_for())
        provider = Mock(side_effect=TimeoutError())
        with TranscriptionServer(0, self.jobs) as server:
            with self.assertLogs(level="WARNING") as logs:
                self.assertTrue(server.process_notice(provider))
            self.assertNotIn("aa" * 32, "\n".join(logs.output))
        self.jobs.revoke_device(owner)
        with self.jobs.transaction() as db:
            self.assertEqual(db.execute("SELECT state FROM push_delivery WHERE task_id = ?", (task,)).fetchone()[0], "unknown")
            self.assertEqual(db.execute("SELECT COUNT(*) FROM push_device").fetchone()[0], 0)
        with TranscriptionServer(0, TranscriptionJobs(self.db)) as restarted:
            self.assertFalse(restarted.process_notice(provider))
        provider.assert_called_once()
        self.assertEqual(self.jobs.read(owner, task)["result"], self.result_for())

    def test_apns_invalid_token_does_not_delete_a_replacement(self):
        owner, _ = self.jobs.bind(self.jobs.issue_binding())
        self.jobs.set_push_token(owner, "aa" * 32)

        def finish(fingerprint):
            task = self.jobs.reserve(owner, fingerprint, 250, 750)
            self.jobs.claim()
            self.jobs.finish(task, self.result_for(fingerprint))

        def reject_old(notice):
            self.assertEqual(notice["token"], "aa" * 32)
            self.jobs.set_push_token(owner, "bb" * 32)
            return (410, "Unregistered")

        finish("a" * 64)
        with TranscriptionServer(0, self.jobs) as server:
            self.assertTrue(server.process_notice(reject_old))
            finish("b" * 64)
            reject_new = Mock(return_value=(400, "BadDeviceToken"))
            self.assertTrue(server.process_notice(reject_new))
            self.assertEqual(reject_new.call_args.args[0]["token"], "bb" * 32)
            finish("c" * 64)
            self.assertFalse(server.process_notice(reject_new))

    def test_notification_registration_requires_a_bound_device_and_supports_opt_out(self):
        owner, credential = self.jobs.bind(self.jobs.issue_binding())
        with TranscriptionServer(0, self.jobs) as server:
            thread = Thread(target=server.serve_forever)
            thread.start()
            try:
                def register(token=None):
                    auth = {"Authorization": "Bearer " + credential} if token is not None else {}
                    data = json.dumps({"token": token}) if token is not None else None
                    connection = http.client.HTTPConnection("127.0.0.1", server.server_port, timeout=5)
                    try:
                        connection.request("POST", "/v1/devices/notifications", data, auth)
                        result = connection.getresponse()
                        return result.status, json.loads(result.read())
                    finally:
                        connection.close()

                self.assertEqual(register()[0], 401)
                self.assertEqual(register("not-hex")[0], 400)
                self.assertEqual(register("ee" * 37), (200, {"registered": True}))
                self.assertTrue(server.notice_event.is_set())
                task = self.jobs.reserve(owner, "a" * 64, 250, 500)
                self.jobs.claim()
                self.jobs.finish(task, self.result_for())
                self.assertEqual(register(""), (200, {"registered": False}))
                self.assertIsNone(self.jobs.claim_notice())
            finally:
                server.shutdown()
                thread.join()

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
