import copy
import unittest
from review_credits import english_audio, explicit_recorder, grant_id, recorded_by


def page(text, user='Test', rev=1):
    return {'title': 'File:En-us-book.ogg',
            'imageinfo': [{'user': user, 'timestamp': 'date'}],
            'revisions': [{'user': user, 'timestamp': 'date', 'revid': rev,
                           'slots': {'main': {'content': text}}}]}


class SourceReviewTests(unittest.TestCase):
    def setUp(self):
        self.row = dict(term='book', tagged=True, metadata=dict(author='', license='CC BY-SA 3.0'))
        self.line = 'Recorded by [[:User:Test|Test]] '
        self.first = page(self.line + '{{self|GFDL|cc-by-sa-2.5}}')
        self.current = page(self.line + '{{self|Cc-by-sa-3.0-migrated|Cc-by-sa-2.5}}', rev=3)

    def test_english_section_and_exact_accent(self):
        source = page('==English==\n{{audio|en|en-us-test_me.ogg|a=US}}\n'
                      '{{audio|en|LL-test.wav|a=GA|IPA=/x/}}\n{{audio|en|UK.ogg|a=UK}}\n'
                      '{{audio|en|bad.ogg|a=US|a=UK}}\n<!-- {{audio|en|old.ogg|a=US}} -->\n'
                      '==French==\n{{audio|en|false.ogg|a=US}}')
        self.assertEqual(english_audio(source), {'En-us-test me.ogg': 'US', 'LL-test.wav': 'GA'})
        self.assertFalse(english_audio({'missing': True}))

    def test_credit_in_both_revisions_and_grant(self):
        item, grant = explicit_recorder('En-us-book.ogg', self.row, self.current, self.first)
        self.assertEqual((item['metadata']['author'], grant), ('Test', 1))
        self.assertEqual(self.row['metadata']['author'], '')
        self.assertFalse(recorded_by(self.line + 'recorded by [[User:Other]]', 'Test'))

    def test_assumed_author_not_accepted_by_itself(self):
        template = '{{Author assumed|[[User:Test|Test]]}}'
        for line in [template, self.line + template.replace('Test', 'Other')]:
            with self.assertRaises(ValueError):
                explicit_recorder('En-us-book.ogg', self.row, page(line), self.first)

    def test_different_upload_and_different_grant_rejected(self):
        changed = copy.deepcopy(self.current)
        changed['imageinfo'][0]['timestamp'] = 'new upload'
        with self.assertRaises(ValueError):
            explicit_recorder('En-us-book.ogg', self.row, changed, self.first)
        no_license = page(self.line)
        self.assertIsNone(grant_id(no_license, page('{{cc-by-sa-3.0}}', 'Someone else'), 'CC BY-SA 3.0'))
        self.assertEqual(grant_id(no_license, self.current, 'CC BY-SA 3.0'), 3)
        with self.assertRaises(ValueError):
            explicit_recorder('En-us-book.ogg', self.row, self.current, no_license)

    def test_labels_and_duplicate_keys(self):
        from bundle_supplements import check_word
        self.assertEqual(check_word(self.row, 'En-us-book.ogg', {'book': 1}), ('book', {}))
        for name in ['lead', 'read', 'row', 'mater', 'con', 'live']:
            with self.assertRaises(ValueError):
                check_word(dict(self.row, term=name), 'En-us-' + name + '.ogg', {name: 1})
        with self.assertRaises(ValueError):
            check_word(self.row, 'En-us-look.ogg', {'book': 1})

    def test_riff_fix_never_trims_or_invents_pcm(self):
        import struct
        from bundle_supplements import fix_pcm_header
        data = b'RIFF' + (36).to_bytes(4,'little') + b'WAVEfmt ' + struct.pack(
            '<IHHIIHH',16,1,1,48000,96000,2,16) + b'data\x04\x00\x00\x00ABCD'
        fixed = fix_pcm_header(data)
        self.assertEqual(fixed[8:], data[8:])
        self.assertEqual(int.from_bytes(fixed[4:8], 'little'), len(data)-8)
        for bad in [fixed, data[:-2], data + b'AB', data.replace(b'data', b'junk')]:
            with self.assertRaises(ValueError):
                fix_pcm_header(bad)

    def test_explicit_alternates_preserve_primary(self):
        from bundle_supplements import SPECIAL
        from screen_readings import BUNDLED_PAIRS, reading_label
        for file, (key, kind, label, marker) in SPECIAL.items():
            word = key.removesuffix('@2')
            self.assertEqual(reading_label(word, kind), label)
            self.assertIn(word, marker)
            if key.endswith('@2'):
                self.assertEqual(BUNDLED_PAIRS[word][1], kind)
                self.assertTrue(file.endswith('-' + kind + '.ogg'))
            else:
                self.assertEqual((word, kind), ('read', 'present'))
