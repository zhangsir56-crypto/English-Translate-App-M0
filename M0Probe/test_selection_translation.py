"""Offline selection translation tests. Only HTTP loopback and simulated providers."""
import hashlib
import http.client
import json
import unittest
from functools import partial
from pathlib import Path
from tempfile import TemporaryDirectory
from threading import Thread
from unittest.mock import Mock, patch, call
from urllib.parse import parse_qs

from selection_translation import TargetMissing, request_youdao_text, translate_selection
from transcription_http import TranscriptionServer
from transcription_jobs import QuotaExceeded, TranscriptionJobs, read_translation_meter
from azure_translation import request_azure_batch, TranslationError


def azure(text):
    return [{"translations": [{"to": "zh-Hans", "text": text}]}]


def aligned(text, proj):
    reply = azure(text)
    reply[0]["translations"][0]["alignment"] = {"proj": proj}
    return reply


class SelectionTests(unittest.TestCase):
    def setUp(self):
        self.fields = dict(provider="azure", before="On the river", text="bank", after="we sat.")
        self.reserve = Mock()
        self.request = Mock(return_value=aligned("我们坐在河岸边。", "7:11-4:4 13:16-5:6 18:19-0:1"))
        # Existing rejection cases must not return the surrounding sentence as a direct result.
        self.request.side_effect = lambda q, **kw: azure("") if kw.get("plain") else self.request.return_value
        self.providers = {"azure": (self.reserve, self.request)}

    def test_target_only_and_exact_reservation(self):
        result = translate_selection(self.fields, self.providers)
        self.assertEqual(result, {"provider": "azure", "translation": "岸边", "mode": "context"})
        query = "On the river bank we sat."
        self.request.assert_called_once_with(query, aligned=True)
        self.reserve.assert_called_once_with(len(query))

    def test_escaped_cross_sentence_and_single_side(self):
        self.fields.update(before="", text="A & B. <b>Go! 😀", after="End.")
        self.request.return_value = azure("<p><b>甲 &amp; 乙。走！</b>结束。</p>")
        result = translate_selection(self.fields, self.providers)
        self.assertEqual(result["translation"], "甲 & 乙。走！")
        query = "<p><b>A &amp; B. &lt;b&gt;Go! 😀</b> End.</p>"
        self.request.assert_called_once_with(query)
        self.reserve.assert_called_once_with(len(query.encode("utf-16-le")) // 2)

    def test_invalid_marker_never_uses_youdao(self):
        self.fields["text"] = "Say it aloud."
        other = Mock()
        self.providers["youdao"] = (self.reserve, other)
        for reply in ([], {}, azure("<p>不能分离</p>"), azure("<p><b> </b></p>"), azure("<p><b>全段译文</b></p>"),
                      azure("<p><b>甲</b><b>乙</b></p>"), azure("<p><b>bank</b></p>"),
                      azure("<p><b>甲</b></p>") * 2, [{"translations": [{"to": "en", "text": "x"}]}]):
            self.request.return_value = reply
            with self.assertRaises(TargetMissing):
                translate_selection(self.fields, self.providers)
        other.assert_not_called()

    def test_manual_youdao_has_no_azure_fallback(self):
        other = Mock(return_value="银行")
        self.providers["youdao"] = (self.reserve, other)
        self.fields.update(provider="youdao", before="", after="")
        self.assertEqual(translate_selection(self.fields, self.providers)["translation"], "银行")
        other.assert_called_once_with("bank")
        self.fields.update(after="of a river")
        self.assertEqual(translate_selection(self.fields, self.providers)["translation"], "银行")
        other.assert_called_with("bank")
        self.request.assert_not_called()

    def test_youdao_legacy_context_never_sent_or_reserved(self):
        for text in ("keep our costs down", "I missed my train. I had to call a taxi.", "A & B 🙂"):
            reserve, other = Mock(), Mock(return_value="测试译文")
            self.providers["youdao"] = (reserve, other)
            self.fields.update(provider="youdao", before="We need to save money. We should",
                               text=text, after="this year." * 500)
            self.assertEqual(translate_selection(self.fields, self.providers),
                             {"provider": "youdao", "translation": "测试译文"})
            other.assert_called_once_with(text)
            reserve.assert_called_once_with(len(text.encode("utf-16-le")) // 2)
        other.reset_mock()
        other.return_value = "unchanged"
        with self.assertRaises(TargetMissing):
            translate_selection(self.fields, self.providers)
        other.assert_called_once_with(text)
        self.request.assert_not_called()

    def test_bank_in_deposit_context_rejects_misaligned_output(self):
        self.fields.update(before="I had a check to deposit. I walked into the", after="before it closed.")
        self.request.return_value = aligned("我走进银行。", "44:47-3:4")
        self.assertEqual(translate_selection(self.fields, self.providers)["translation"], "银行")
        self.request.return_value = aligned("我走进了那里。", "44:47-3:5")
        with self.assertRaises(TargetMissing):
            translate_selection(self.fields, self.providers)
        self.assertEqual(self.request.call_count, 3)

    def test_repeated_word_and_phrase_use_selected_offsets(self):
        self.fields.update(before="bank and", after="today")
        self.request.return_value = aligned("银行和河岸", "0:3-0:1 9:12-3:4")
        self.assertEqual(translate_selection(self.fields, self.providers)["translation"], "河岸")
        self.fields.update(before="We", text="cut costs", after="today.")
        self.request.return_value = aligned("今天降低成本。", "7:11-4:5 3:5-2:3")
        self.assertEqual(translate_selection(self.fields, self.providers)["translation"], "降低成本")

    def test_unreliable_alignment_rejects_empty_direct_result(self):
        for proj in ("", "bad", "13:16-0:88", "12:16-0:1", "13:15-0:1",
                     "13:16-0:1 0:1-1:2", "13:16-0:0 13:16-2:2", "13:16-0:3"):
            with self.subTest(proj=proj), self.assertRaises(TargetMissing):
                self.request.return_value = aligned("河岸风景", proj)
                translate_selection(self.fields, self.providers)
        self.assertEqual(self.request.call_count, 16)
        self.assertEqual(self.reserve.call_count, 16)

    def test_shared_article_link_does_not_expand_into_other_context(self):
        self.fields.update(before="I had a check to deposit. I walked into the", after="before it closed.")
        self.request.return_value = aligned("我走进银行。", "40:47-3:4")
        self.assertEqual(translate_selection(self.fields, self.providers)["translation"], "银行")
        for value, proj in [("我走进那家银行。", "40:47-3:6"), ("我走进银行。", "35:47-1:4"),
                            ("我走进银行。", "40:47-3:4 35:38-2:3"), ("我走进了那里。", "40:47-3:5")]:
            self.request.return_value = aligned(value, proj)
            with self.assertRaises(TargetMissing):
                translate_selection(self.fields, self.providers)

    def test_phrase_can_omit_internal_possessive_but_not_negation_or_particle(self):
        self.fields.update(before="We need to save money. We should", text="keep our costs down", after="this year.")
        self.request.return_value = aligned("我们应该控制成本。", "33:36-4:5 42:46-6:7 48:51-4:5")
        self.assertEqual(translate_selection(self.fields, self.providers)["translation"], "控制成本")
        self.fields["text"] = "keep not costs down"
        with self.assertRaises(TargetMissing):
            translate_selection(self.fields, self.providers)
        self.fields["text"] = "keep our costs down"
        # Missing "down" requires evidence that the verb conveys restraint.
        for output, proj in [("我们应该保留成本。", "33:36-4:5 42:46-6:7"),
                             ("我们应该控制成本。", "33:36-4:5 42:46-6:7 48:49-4:5"),
                             ("我们应该控制成本。", "33:36-4:5")]:
            self.request.return_value = aligned(output, proj)
            with self.assertRaises(TargetMissing):
                translate_selection(self.fields, self.providers)
        self.fields["text"] = "keep our costs up"
        self.request.return_value = aligned("我们应该控制成本。", "33:36-4:5 42:46-6:7")
        with self.assertRaises(TargetMissing):
            translate_selection(self.fields, self.providers)

    def test_recorded_azure_alignment_replay(self):
        cases = [
            ("I had a check to deposit. I walked into the", "bank", "before it closed.",
             "我有一张支票要存。我在银行关门前走进了那里。",
             "0:0-0:0 2:4-1:1 6:6-2:3 8:12-4:4 8:12-5:5 14:15-6:6 17:23-7:7 17:23-8:8 "
             "26:26-9:10 28:33-16:16 35:38-17:17 44:47-11:12 44:47-18:18 44:47-19:20 "
             "49:54-14:14 49:54-15:15 59:64-13:13 65:65-21:21", "银行"),
            ("I walked into the", "bank", "before it closed.", "我在银行关门前走进了银行。",
             "0:0-0:1 2:7-7:7 9:12-8:8 18:21-2:3 18:21-9:9 18:21-10:11 "
             "23:28-5:5 23:28-6:6 33:38-4:4 39:39-12:12", "银行"),
            ("We need to save money. We should", "keep our costs down", "this year.",
             "我们需要省钱。今年我们应该控制开支。",
             "0:1-0:1 3:6-2:3 11:14-4:4 11:14-5:5 21:21-6:6 23:24-7:8 23:24-9:10 "
             "26:31-11:12 33:36-13:14 42:46-15:15 42:46-16:16 62:62-17:17", "控制开支"),
            ("We should", "keep our costs down", "this year.", "我们今年应该控制成本。",
             "0:1-0:1 3:8-2:3 3:8-4:5 10:13-6:7 19:23-8:9 39:39-10:10", "控制成本"),
        ]
        for before, text, after, output, proj, expected in cases:
            with self.subTest(before=before):
                self.request.reset_mock()
                self.reserve.reset_mock()
                self.fields.update(before=before, text=text, after=after)
                self.request.return_value = aligned(output, proj)
                self.assertEqual(translate_selection(self.fields, self.providers)["translation"], expected)
                query = " ".join((before, text, after))
                self.request.assert_called_once_with(query, aligned=True)
                self.reserve.assert_called_once_with(len(query))

    def test_split_word_rejects_conflict_and_shared_context(self):
        for output, proj in [("银行或河岸。", "13:16-0:1 13:16-3:4"),
                             ("银行到了那里。", "13:16-0:1 13:16-3:5 0:1-0:1"),
                             ("银行到了那里。", "13:16-0:1 13:16-3:5 0:1-4:4")]:
            self.request.return_value = aligned(output, proj)
            with self.assertRaises(TargetMissing):
                translate_selection(self.fields, self.providers)

    def test_fallback_plain_once_and_metered(self):
        for text in ("bank", "Say it aloud.", "A & B. 🙂"):
            self.fields["text"] = text
            self.request.reset_mock()
            self.reserve.reset_mock()
            self.request.side_effect = [azure("无法分离整句"), azure("直接译文")]
            self.assertEqual(translate_selection(self.fields, self.providers),
                             dict(provider="azure", translation="直接译文", mode="fallback"))
            self.assertEqual(self.request.call_count, 2)
            self.assertEqual(self.request.call_args, call(text, plain=True))
            self.assertEqual(self.reserve.call_count, 2)
            self.reserve.assert_called_with(len(text.encode("utf-16-le")) // 2)

    def test_never_repeat_service_errors_or_bad_envelopes(self):
        for response in (OSError(), TranslationError("busy"), [], {}, azure(""), [{"translations": []}]):
            self.request.reset_mock()
            self.request.side_effect = [response]
            with self.assertRaises((OSError, TranslationError)):
                translate_selection(self.fields, self.providers)
            self.assertEqual(self.request.call_count, 1)

    def test_direct_without_context_and_no_third_attempt(self):
        self.request.side_effect = [azure("无法对齐"), OSError()]
        with self.assertRaises(OSError):
            translate_selection(self.fields, self.providers)
        self.assertEqual(self.request.call_count, 2)
        self.request.reset_mock()
        self.fields.update(before="", after="")
        self.request.side_effect = [azure("银行")]
        self.assertEqual(translate_selection(self.fields, self.providers)["mode"], "direct")
        self.request.assert_called_once_with("bank", plain=True)

    def test_plain_rejection_stops_at_two_and_first_quota_failure_sends_nothing(self):
        self.reserve.side_effect = QuotaExceeded()
        with self.assertRaises(QuotaExceeded):
            translate_selection(self.fields, self.providers)
        self.request.assert_not_called()
        self.reserve.side_effect = None
        self.request.side_effect = [azure("无法对齐"), azure("bank")]
        with self.assertRaises(TargetMissing):
            translate_selection(self.fields, self.providers)
        self.assertEqual(self.request.call_count, 2)

    def test_alignment_route_is_selection_only(self):
        with patch("azure_translation.HTTPSConnection") as connect:
            response = connect.return_value.getresponse.return_value
            response.status = 200
            response.read.return_value = b"[]"
            response.getheader.return_value = "25"
            for flag in (True, False):
                request_azure_batch([], 1, key="mock", region=None, record_usage=self.reserve, aligned=flag)
                url = connect.return_value.request.call_args.args[1]
                self.assertIn("textType=plain&includeAlignment=true" if flag else "textType=html", url)

            request_azure_batch([], 1, key="mock", region=None, record_usage=self.reserve, plain=True)
            url = connect.return_value.request.call_args.args[1]
            self.assertIn("textType=plain", url)
            self.assertNotIn("includeAlignment", url)

    def test_quota_audit_is_read_only_and_does_not_refund(self):
        root = self.enterContext(TemporaryDirectory())
        path = Path(root) / "audit.db"
        jobs = TranscriptionJobs(path)
        jobs.reserve_translation(9986, 10000)
        jobs.record_translation_usage(4537)
        before = path.read_bytes()
        report = read_translation_meter(path, quota=10000)
        self.assertEqual(report["project_remaining"], 14)
        self.assertEqual(report["reserved_minus_metered"], 5449)
        self.assertEqual(read_translation_meter(path, quota=9000)["project_remaining"], 0)
        self.assertEqual(before, path.read_bytes())
        with self.assertRaises(QuotaExceeded):
            jobs.reserve_translation(15, 10000)

    def test_youdao_transport(self):
        query = "1234567890abcdefghij1234"
        with patch("selection_translation.HTTPSConnection") as connection:
            response = connection.return_value.getresponse.return_value
            response.status = 200
            response.read.return_value = json.dumps({"errorCode": "0", "translation": ["示例"]}).encode()
            self.assertEqual(request_youdao_text(query, app_id="sample", secret="mock"), "示例")
            form = parse_qs(connection.return_value.request.call_args.args[2])
            short = query[:10] + str(len(query)) + query[-10:]
            material = "sample" + short + form["salt"][0] + form["curtime"][0] + "mock"
            self.assertEqual(form["sign"], [hashlib.sha256(material.encode()).hexdigest()])

    def test_authenticated_route_and_limits(self):
        root = self.enterContext(TemporaryDirectory())
        jobs = TranscriptionJobs(Path(root) / "test.db")
        _, token = jobs.bind(jobs.issue_binding())
        self.providers["azure"] = (partial(jobs.reserve_translation, quota=79), self.request)
        server = self.enterContext(TranscriptionServer(0, jobs, selection_providers=self.providers))
        worker = Thread(target=server.serve_forever)
        worker.start()
        self.addCleanup(worker.join)
        self.addCleanup(server.shutdown)

        def post(auth=token, *, send_body=True, **changes):
            client = http.client.HTTPConnection("127.0.0.1", server.server_port, timeout=5)
            try:
                body = json.dumps(self.fields | changes).encode()
                client.request("POST", "/v1/selection-translations", body if send_body else None,
                               {"Content-Type": "application/json", "Authorization": "Bearer " + auth,
                                "Content-Length": str(len(body))})
                response = client.getresponse()
                return response.status, json.loads(response.read())
            finally:
                client.close()

        # The server rejects credentials before reading the body, just like media uploads.
        self.assertEqual(post(auth="invalid", send_body=False)[0], 401)
        self.assertEqual(post(text="")[0], 400)
        self.assertEqual(post(text="x" * 4096)[0], 413)
        self.assertEqual(post(provider="youdao")[0], 503)
        with server.selection_slots, server.selection_slots:
            self.assertEqual(post()[0], 429)
        self.request.assert_not_called()
        self.assertEqual(post(), (200, {"provider": "azure", "translation": "岸边", "mode": "context"}))
        self.request.side_effect = [azure("无法对齐"), azure("银行"), azure("无法对齐")]
        self.assertEqual(post(), (200, {"provider": "azure", "translation": "银行", "mode": "fallback"}))
        self.request.assert_called_with("bank", plain=True)
        # 25 + 25 + 4 + 25 leaves nothing for a second fallback.
        self.assertEqual(post()[0], 409)
        self.assertEqual(post()[0], 409)
        self.assertEqual(self.request.call_count, 4)
        jobs.reserve_translation(1, 1, youdao_text=True)
        with self.assertRaises(QuotaExceeded):
            jobs.reserve_translation(1, 1, youdao_text=True)
