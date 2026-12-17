"""No network beyond loopback. Speech responses are synthesized test fixtures."""
import http.client
import json
import unittest
import wave
from io import BytesIO
from pathlib import Path
from tempfile import TemporaryDirectory
from threading import Thread
from unittest.mock import Mock, patch

from pronunciation import reserve, synthesize
from transcription_http import TranscriptionServer
from transcription_jobs import QuotaExceeded, TranscriptionJobs


class SpeechTests(unittest.TestCase):
    def setUp(self):
        self.jobs = TranscriptionJobs(Path(self.enterContext(TemporaryDirectory())) / "test.db")
        stream = BytesIO()
        with wave.open(stream, "wb") as wav:
            wav.setparams((1, 2, 24000, 0, "NONE", ""))
            wav.writeframes(bytes(4800))
        self.audio = stream.getvalue()
        self.connection = self.enterContext(patch("pronunciation.http.client.HTTPSConnection")).return_value
        self.reply = self.connection.getresponse.return_value
        self.reply.status = 200
        self.reply.read.return_value = self.audio

    def speak(self, text, limit=100):
        return synthesize(text, jobs=self.jobs, limit=limit, region="eastasia", key="fixture")

    def test_voice_escape_and_independent_quota(self):
        self.assertEqual(self.speak("A & B", 5), self.audio)
        body = self.connection.request.call_args.args[2]
        self.assertIn(b'en-US-JennyNeural', body)
        self.assertIn(b'A &amp; B', body)
        self.jobs.reserve_translation(5, quota=5)
        with self.assertRaises(QuotaExceeded):
            self.speak("a", 5)
        self.connection.request.assert_called_once()

    def test_china_month_boundary(self):
        reserve(self.jobs, 3, 3, now=0)
        with self.assertRaises(QuotaExceeded):
            reserve(self.jobs, 1, 3, now=31 * 86400 - 28801)
        reserve(self.jobs, 3, 3, now=31 * 86400 - 28800)

    def test_invalid_input_does_not_reserve(self):
        for value in ["a" * 101, "<voice>", "123", " ", ""]:
            with self.assertRaises(ValueError):
                self.speak(value)
        self.connection.request.assert_not_called()
        self.speak("a", 1)

    def test_reject_truncated_audio_without_retry(self):
        self.reply.read.return_value = self.audio[:-2]
        with self.assertRaises(OSError):
            self.speak("bank", 4)
        with self.assertRaises(QuotaExceeded):
            self.speak("bank", 4)
        self.connection.request.assert_called_once()
        self.connection.close.assert_called_once()

    def test_no_retry_on_upstream_throttle(self):
        self.reply.status = 429
        with self.assertRaises(OSError):
            self.speak("bank")
        self.connection.request.assert_called_once()
        self.reply.read.assert_not_called()

    def test_authenticated_wav(self):
        _, token = self.jobs.bind(self.jobs.issue_binding())
        provider = Mock(return_value=self.audio)
        server = self.enterContext(TranscriptionServer(0, self.jobs, selection_providers={"tts": provider}))
        worker = Thread(target=server.serve_forever)
        worker.start()
        self.addCleanup(worker.join)
        self.addCleanup(server.shutdown)

        def post(text="bank", auth=token):
            client = http.client.HTTPConnection("127.0.0.1", server.server_port, timeout=5)
            try:
                client.request("POST", "/v1/pronunciation", json.dumps({"text": text}),
                               {"Authorization": "Bearer " + auth, "Content-Type": "application/json"})
                response = client.getresponse()
                if response.status == 200:
                    self.assertEqual(response.getheader("Cache-Control"), "no-store")
                    self.assertEqual(response.getheader("Content-Type"), "audio/wav")
                    self.assertEqual(response.read(), self.audio)
                return response.status
            finally:
                client.close()

        self.assertEqual(post(auth=""), 401)
        self.assertEqual(post("<bad>"), 400)
        with server.speech_slot:
            self.assertEqual(post(), 429)
        self.assertEqual(post(), 200)
        provider.assert_called_once_with("bank")
        provider.side_effect = QuotaExceeded()
        self.assertEqual(post(), 409)
        provider.side_effect = OSError()
        self.assertEqual(post(), 502)
        server.selection_providers.clear()
        self.assertEqual(post(), 503)
