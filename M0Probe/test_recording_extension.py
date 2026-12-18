"""Extension tooling tests use ephemeral keys. Existing server tests need no pack dependencies."""
import importlib.util
import unittest
import hashlib
from pathlib import Path


class BuiltInTests(unittest.TestCase):
    def test_first_five_thousand_include_original_wav(self):
        from promote_recordings import use_bundle
        self.assertTrue(use_bundle(0))
        self.assertTrue(use_bundle(4998))
        self.assertFalse(use_bundle(4999))
        self.assertFalse(use_bundle(5000))

    def test_prior_extension_is_bundled(self):
        import json
        base = Path(__file__).parent / 'App/USRecordings'
        catalog = json.loads((base/'index.json').read_bytes())
        self.assertTrue({'apple','home','water','book','brilliant','adhd'} <= catalog.keys())
        self.assertFalse({'lead','island','potassium','shriek','chocolate'} & catalog.keys())


@unittest.skipUnless(importlib.util.find_spec('cryptography'), "pack tools not installed")
class PackTests(unittest.TestCase):
    def test_signatures_and_payload(self):
        from cryptography.exceptions import InvalidSignature
        from recording_signature import Ed25519PrivateKey, sign, check
        key = Ed25519PrivateKey.generate()
        public = key.public_key().public_bytes_raw()
        folder = Path(__file__).parent / 'App/USRecordings'
        blob = (folder/'work.m4a').read_bytes()
        index = {'work':dict(sha256=hashlib.sha256(blob).hexdigest())}
        pack = sign(key, 1, index, folder)
        self.assertEqual(check(pack,public)['version'],1)
        for invalid in (pack[:-1],pack+b'!',bytes(64)+pack[64:]):
            with self.assertRaises(InvalidSignature):
                check(invalid,public)
        with self.assertRaises(InvalidSignature):
            check(pack, Ed25519PrivateKey.generate().public_key().public_bytes_raw())
        with self.assertRaises(ValueError):
            sign(key,0,index,folder)
        index['work']['sha256']='bad'
        with self.assertRaises(ValueError):
            sign(key,1,index,folder)

    def test_licensing(self):
        from expand_recordings import rights
        m = dict(author='Tester',license='CC BY-SA 3.0',restrictions='',sha1='abc',
                 source='https://commons.wikimedia.org/wiki/File:En-us-book.ogg')
        row = dict(term='book',metadata=m)
        page = dict(title='File:En-us-book.ogg',imageinfo=[dict(sha1='abc')],
                    revisions=[dict(revid=1,slots=dict(main=dict(content='Tester {{Cc-by-sa-3.0}}')))])
        self.assertEqual(rights(row,page,b'')['author'],'Tester')
        with self.assertRaises(ValueError):
            rights(row,page,b'LICENSE=other')
        m['author']='Different'
        with self.assertRaises(ValueError):
            rights(row,page,b'')
