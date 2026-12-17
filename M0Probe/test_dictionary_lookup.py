"""Offline Azure dictionary contract, accounting and authenticated loopback tests."""
import http.client
import json
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory
from threading import Thread
from unittest.mock import Mock, patch

from azure_translation import DictionaryLimited, TranslationError, request_azure_batch
from dictionary_lookup import dictionary
from selection_translation import SelectionTooLong
from transcription_http import TranscriptionServer
from transcription_jobs import QuotaExceeded, TranscriptionJobs


class DictionaryTests(unittest.TestCase):
    def setUp(self):
        self.reserve, self.batch = Mock(), Mock()
        self.providers = {"dictionary": (self.reserve, self.batch)}
        self.fields = {"text": "Complimentary"}
        self.batch.return_value = [{"normalizedSource": "complimentary", "translations": [
            {"displayTarget": "免费的", "normalizedTarget": "免费", "posTag": "ADJ",
             "backTranslations": [{"normalizedText": "complimentary", "numExamples": 1}]},
            {"displayTarget": "赞美的", "normalizedTarget": "赞美",
             "backTranslations": [{"normalizedText": "praise", "numExamples": 3}]}
        ]}]

    def test_lookup_has_no_implicit_example(self):
        result = dictionary(self.fields, self.providers)
        self.reserve.assert_called_once_with(13)
        self.batch.assert_called_once_with([{"Text": "Complimentary"}], 15, dictionary="lookup")
        self.assertEqual(result["source"], "complimentary")
        self.assertEqual(result["senses"], [
            dict(meaning="免费的", pos="ADJ", target="免费"),
            dict(meaning="赞美的", pos=None, target=None)])

    def test_explicit_example(self):
        item = dict(sourcePrefix="It's ", sourceTerm="complimentary", sourceSuffix=".",
                    targetPrefix="它是", targetTerm="免费", targetSuffix="的。")
        self.batch.return_value = [{"examples": [item]}]
        result = dictionary(dict(text="complimentary", translation="免费"), self.providers)
        self.reserve.assert_called_once_with(15)
        self.batch.assert_called_once_with([{"Text": "complimentary", "Translation": "免费"}],
                                           15, dictionary="examples")
        self.assertEqual(result["examples"], [dict(source="It's complimentary.", target="它是免费的。")])

    def test_empty_and_malformed_are_distinct(self):
        self.batch.return_value = [{"normalizedSource": "x", "translations": []}]
        self.assertEqual(dictionary(self.fields, self.providers)["senses"], [])
        for bad in [None, [], [{}], [{"normalizedSource": "x", "translations": [None]}]]:
            self.batch.return_value = bad
            with self.assertRaises(TranslationError):
                dictionary(self.fields, self.providers)

    def test_validation_before_reserving(self):
        for fields in [{"text": ""}, {"text": "a", "before": "private"}, {"text": 7}, {},
                       {"text": "test", "translation": ""}]:
            with self.assertRaises(ValueError):
                dictionary(fields, self.providers)
        for fields in [{"text": "x"*101}, {"text": "a", "translation": "词"*101}]:
            with self.assertRaises(SelectionTooLong):
                dictionary(fields, self.providers)
        self.reserve.assert_not_called()
        self.batch.assert_not_called()

    def test_transport(self):
        with patch("azure_translation.HTTPSConnection") as conn:
            instance = conn.return_value
            response = instance.getresponse.return_value
            response.getheader.return_value = "13"
            response.status = 200
            response.read.return_value = b"[]"
            meter = Mock()
            for op in ("lookup", "examples"):
                request_azure_batch([], 15, key="fake", region=None, record_usage=meter, dictionary=op)
                self.assertEqual(instance.request.call_args.args[1],
                                 f"/dictionary/{op}?api-version=3.0&from=en&to=zh-Hans")
            self.assertEqual(meter.call_count, 2)
            meter.assert_called_with(13)
            response.status = 429
            response.getheader.return_value = None
            with self.assertRaises(DictionaryLimited):
                request_azure_batch([], 15, key="fake", region=None, record_usage=meter, dictionary="lookup")
            self.assertEqual(instance.request.call_count, 3)

    def test_route(self):
        root = self.enterContext(TemporaryDirectory())
        jobs = TranscriptionJobs(Path(root) / "test.db")
        _, token = jobs.bind(jobs.issue_binding())
        server = self.enterContext(TranscriptionServer(0, jobs, selection_providers=self.providers))
        worker = Thread(target=server.serve_forever)
        worker.start()
        self.addCleanup(worker.join)
        self.addCleanup(server.shutdown)

        def post(auth=token):
            client = http.client.HTTPConnection("127.0.0.1", server.server_port, timeout=5)
            try:
                client.request("POST", "/v1/dictionary", json.dumps(self.fields) if auth else None,
                               {"Authorization": "Bearer " + auth, "Content-Type": "application/json"})
                return client.getresponse().status
            finally:
                client.close()

        self.assertEqual(post(""), 401)
        self.assertEqual(post(), 200)
        self.batch.side_effect = DictionaryLimited()
        self.assertEqual(post(), 429)
        self.reserve.side_effect = QuotaExceeded()
        self.assertEqual(post(), 409)
        self.assertEqual(self.batch.call_count, 2)
        self.providers.clear()
        self.assertEqual(post(), 503)
