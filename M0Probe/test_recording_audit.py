import unittest
from review_recordings import classify, filename


class RecordingAudit(unittest.TestCase):
    def setUp(self):
        self.info = dict(author="Example", license="Public domain", restrictions="",
                         description="Pronunciation of the term in US English",
                         size=14000, mime="application/ogg", duration=0.7, sha1="a"*40,
                         url="https://upload.wikimedia.org/wikipedia/commons/0/00/En-us-book.ogg")
        self.row = {"term": "book", "file": "en-us-book.ogg"}

    def test_whole_phrase_candidate(self):
        from screen_phrases import eligible
        from promote_recordings import valid_key
        for term in ("ice cream", "don't", "part-time", "a world of"):
            self.assertTrue(valid_key(term))
            item=dict(term=term, file='En-us-'+term+'.ogg', tagged=False, metadata=self.info)
            self.assertTrue(eligible(item))
            self.assertFalse(eligible(dict(item,file='En-us-book.ogg')))
            self.assertFalse(eligible(dict(item,file='LL-Q1860 (eng)-X-'+term+'.wav')))
        for word in ('../apple','a/b','a  b','a-','a.b','-apple','ice cream ', 'a '*32+'b'):
            self.assertFalse(valid_key(word))

    def test_reading_requires_source_label(self):
        from screen_readings import classify as reading
        def check(word, file, variants=2):
            row = dict(term=word, file=file, tagged=False)
            return reading(row, {word:list(range(variants))}, 'missing or multiple US readings')
        self.assertEqual(check('live', 'En-us-live-verb.ogg'), 'verb')
        self.assertEqual(check('live', 'En-us-live.ogg'), 'unresolved sense')
        self.assertEqual(check('lead', 'En-us-lead.ogg'), 'unresolved sense')
        self.assertEqual(check('close', 'En-us-close-adj.ogg'), 'adj')
        self.assertEqual(check('wind', 'En-us-wind-air.ogg'), 'air')
        self.assertEqual(check('wind', 'En-us-wind-turn.ogg'), 'turn')
        self.assertEqual(check('coffee', 'En-us-coffee.ogg'), 'sample')
        self.assertEqual(check('coffee', 'En-us-coffee.ogg', 0), 'no multiple readings')
        self.assertEqual(check('coffee', 'En-us-cough.ogg'), 'title review')

    def test_pair_requires_distinct_complete_recordings(self):
        from screen_readings import complete_pair
        a = ('wind', {'sha256':'one'}, b'')
        b = ('wind@2', {'sha256':'two'}, b'')
        self.assertTrue(complete_pair('wind', [b,a]))
        for entries in ([a], [a,a], [a,('wind@2',a[1],b'')], [a,b,b], [a,('close@2',b[1],b'')]):
            self.assertFalse(complete_pair('wind', entries))

    def test_every_pair_has_two_distinct_cues(self):
        from screen_readings import PAIRS, SINGLES, reading_label
        for head, kinds in PAIRS.items():
            self.assertEqual(len({reading_label(head,k) for k in kinds}), 2)
        for head, kind in SINGLES.items():
            self.assertTrue(reading_label(head,kind))
        self.assertEqual(reading_label('coffee','sample'), '多读音示例')

    def test_pronounced_word_is_not_the_speaker(self):
        from audit_and_bundle import voice_evidence
        tag = '[[Category:U.S. English pronunciation|robot]]'
        self.assertTrue(voice_evidence(tag, 'robot'))
        self.assertFalse(voice_evidence('robot voice '+tag, 'robot'))
        self.assertFalse(voice_evidence('TTS '+tag, 'robot'))
        self.assertFalse(voice_evidence(tag, 'other'))

    def test_only_distinct_speakers_can_share_a_word(self):
        from screen_speakers import valid_pair
        a = dict(author='A', speaker='A', source='One', originalSHA1='123', sha256='a')
        b = dict(author='B', speaker='B', source='one', originalSHA1='456', sha256='b')
        self.assertTrue(valid_pair('happy', a, b))
        self.assertFalse(valid_pair('wind', a, b))
        for change in (dict(speaker='a', author='a'), dict(sha256='a'), dict(source='One'),
                       dict(originalSHA1='123'), dict(reading='noun'), dict(articleMatch=True)):
            self.assertFalse(valid_pair('happy', a, dict(b, **change)))

    def test_regional_speaker_requires_explicit_evidence(self):
        from screen_speakers import rank
        name = 'En-us-ne-dog.ogg'
        meta = dict(self.info, author='Tharthan', url=self.info['url'].replace('En-us-book.ogg',name))
        row = dict(term='dog', file=name, tagged=False, metadata=meta)
        self.assertIsNone(rank(row))
        meta['description'] = 'Pronounced in New England.'
        self.assertEqual(rank(row), 3)
        row['term'] = 'dogs'
        self.assertIsNone(rank(row))

    def test_title(self):
        self.assertEqual(filename("en-us-a_book.ogg"), "En-us-a book.ogg")
        self.assertNotEqual(filename("En-US-book.ogg"), filename("En-us-book.ogg"))

    def test_permitted_metadata_is_listening_only(self):
        for lic in ("CC0", "Public domain"):
            self.assertEqual(classify(self.row, dict(self.info, license=lic), 1, True), "listen")

    def test_ambiguous_or_special_case(self):
        for count, unique in [(0, True), (2, True), (1, False)]:
            self.assertNotEqual(classify(self.row, self.info, count, unique), "listen")
        self.assertNotEqual(classify(dict(term="lead", file="En-us-lead-metal.oga"),
                                     self.info, 1, True), "listen")

    def test_incomplete_or_conflicting(self):
        for changes in (dict(author=""), dict(license="CC BY-SA 3.0"), dict(restrictions="other"),
                        dict(description="US English generated by TTS"),
                        dict(description='US English pronunciation of "bag"'),
                        dict(description="UK English"), dict(duration=0), dict(sha1=""),
                        dict(url="https://example.org/file")):
            with self.subTest(changes=changes):
                self.assertNotEqual(classify(self.row, dict(self.info, **changes), 1, True), "listen")
        self.assertEqual(classify(self.row, None, 1, True), "missing")


class RecordingRightsTests(unittest.TestCase):
    def setUp(self):
        from build_recording_pack import attribution
        self.check = attribution
        self.row = dict(term="book", status="listen", metadata=dict(
            sha1="1"*40, author="Tester", license="Public domain", restrictions="",
            source="https://commons.wikimedia.org/wiki/File:En-us-book.ogg"))
        self.page = dict(title="File:En-us-book.ogg", imageinfo=[dict(sha1="1"*40, user="Tester")],
                         revisions=[dict(revid=1, slots=dict(main=dict(content="Tester {{PD-self}}")))])
        self.header = b"\x03vorbis" + bytes(4)

    def test_metadata_and_hash_must_match(self):
        self.assertEqual(self.check(self.row, self.page, self.header+bytes(4))["author"], "Tester")
        self.row["metadata"]["sha1"] = "2"*40
        with self.assertRaises(ValueError):
            self.check(self.row, self.page, self.header+bytes(4))

    def test_conflicting_tag_and_assumed_author_fail_closed(self):
        note = b"LICENSE=Creative Commons BY-CA"
        data = self.header + (1).to_bytes(4, "little") + len(note).to_bytes(4, "little") + note
        with self.assertRaises(ValueError):
            self.check(self.row, self.page, data)
        self.row["metadata"]["author"] = "Tester assumed"
        with self.assertRaises(ValueError):
            self.check(self.row, self.page, self.header+bytes(4))

    def test_excluded_recording(self):
        self.row["term"] = "potassium"
        with self.assertRaises(ValueError):
            self.check(self.row, self.page, self.header+bytes(4))
