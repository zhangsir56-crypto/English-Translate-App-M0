import json
import unittest
from unittest.mock import patch
from transcript_result import add_chinese_translations, encode_azure_transcript, validate_saved_transcript
from youdao_recognition import encode_youdao_transcript

SHA = "a"*64


def azure(text="Go, go now.", spoken=("go", "go", "now"), starts=(0, 350, 700)):
    words = [dict(Word=w, Offset=t*10000, Duration=2000000) for w,t in zip(spoken,starts)]
    return encode_azure_transcript([dict(text=text, detail=dict(Display=text, Words=words))], SHA, 1000)


class WordTimeTests(unittest.TestCase):
    def test_both_providers_and_supplement(self):
        other = encode_youdao_transcript([dict(sentence="Go, go now.", partial=False, words=["Go,", "go", "now."],
            word_timestamps=[0,350,700], word_timestamps_eds=[200,550,900])], SHA, 1000)
        for payload in (azure(),other):
            validate_saved_transcript(payload,SHA,1000)
            result = add_chinese_translations(payload, ["走吧"])
            self.assertEqual(json.loads(result)["captions"][0]["wordTimes"], [[0,200],[350,550],[700,900]])

    def test_no_fabricated_boundaries(self):
        for payload in (azure(starts=(0,100,700)), azure("I'll go now.", ("ill","go","now")),
                        azure("Pay $20.", ("pay","twenty","dollars"))):
            self.assertNotIn("wordTimes",json.loads(payload)["captions"][0])

    def test_unambiguous_display_forms(self):
        data = azure("Mr. Brown 2.", ("mister","brown","two"))
        self.assertEqual(len(json.loads(data)["captions"][0]["wordTimes"]), 3)
        for text in ["Mr. Brown 3.", "Mr. Brown A2."]:
            result = azure(text, ("mister","brown","two"))
            self.assertNotIn("wordTimes", json.loads(result)["captions"][0])

    def test_merge_only_fully_explained_spoken_tokens(self):
        for display, spoken in [("MP3 now.", ("mp","three","now")),
                                ("Employee’s pay.", ("employee","'s","pay")),
                                ("A2 now.", ("a","two","now"))]:
            self.assertEqual(json.loads(azure(display, spoken))["captions"][0]["wordTimes"],
                             [[0,550],[700,900]])
        for data in (azure("MP3 now.", ("mp","four","now")),
                     azure("MP3 now.", ("mp","three","now"), (0,100,700)),
                     azure("take away now.", ("takeaway","now"), (0,350))):
            self.assertNotIn("wordTimes", json.loads(data)["captions"][0])

    def test_sentences_keep_absolute_times(self):
        cues = json.loads(azure("Go. Go now."))["captions"]
        self.assertEqual([c["wordTimes"] for c in cues], [[[0,200]],[[350,550],[700,900]]])

    def test_size_fallback_preserves_cues(self):
        payload = azure()
        with patch("transcript_result.MAXIMUM_BYTES",len(payload)-1):
            self.assertNotIn("wordTimes",json.loads(azure())["captions"][0])
            self.assertEqual(json.loads(add_chinese_translations(payload,["走"]))["captions"][0]["translation"],"走")
