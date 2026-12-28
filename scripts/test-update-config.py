#!/usr/bin/env python3
"""Validate release configuration without network access or signing keys."""
import base64
import importlib.util
import tempfile
import unittest
import xml.etree.ElementTree as ET
from pathlib import Path



def load(name, file):
    spec = importlib.util.spec_from_file_location(name, Path(__file__).with_name(file))
    loaded = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(loaded)
    return loaded


module = load('update_config', 'configure-updates.py')
appcast = load('merge_appcast', 'merge-appcast.py')
root = Path(__file__).resolve().parent.parent


class UpdateConfigurationTests(unittest.TestCase):
    def setUp(self):
        self.env = {'DYNOMITE_FEED_URL': 'https://example.com/appcast.xml',
                    'DYNOMITE_UPDATE_PUBLIC_KEY': base64.b64encode(bytes(32)).decode()}

    def test_unconfigured_build_has_no_feed(self):
        self.assertEqual(module.configure({'CFBundleVersion': '1'}, {}), {'CFBundleVersion': '1'})

    def test_valid_release_preserves_identifier_and_sets_trust(self):
        self.env.update(DYNOMITE_VERSION='1.2.3', DYNOMITE_BUILD_NUMBER='42')
        info = module.configure({'CFBundleIdentifier': 'com.example.App'}, self.env)
        self.assertEqual(info['CFBundleIdentifier'], 'com.example.App')
        self.assertEqual(info['CFBundleVersion'], '42')
        self.assertTrue(info['SUVerifyUpdateBeforeExtraction'])
        self.assertTrue(info['SURequireSignedFeed'])
        self.assertFalse(info['SUSendProfileInfo'])
        self.assertFalse(info['SUEnableAutomaticChecks'])

    def test_partial_configuration_is_rejected(self):
        for key in self.env:
            with self.subTest(key=key), self.assertRaises(ValueError):
                module.configure({}, {key: self.env[key]})

    def test_unsafe_feeds_are_rejected(self):
        for feed in ['http://example.com/feed', 'https:///feed', 'https://user:password@example.com/feed',
                     'file:///tmp/feed', 'https://example.com/feed#fragment']:
            with self.subTest(feed=feed), self.assertRaises(ValueError):
                module.configure({}, {**self.env, 'DYNOMITE_FEED_URL': feed})

    def test_invalid_key_is_rejected(self):
        for key in ['bad key', base64.b64encode(bytes(31)).decode()]:
            with self.subTest(key=key), self.assertRaises(ValueError):
                module.configure({}, {**self.env, 'DYNOMITE_UPDATE_PUBLIC_KEY': key})

    def test_invalid_build_is_rejected(self):
        for build in ['', '../2', '1..2', 'next']:
            with self.subTest(build=build), self.assertRaises(ValueError):
                module.configure({}, {**self.env, 'DYNOMITE_BUILD_NUMBER': build})

    def test_build_older_than_the_feed_is_rejected(self):
        newest = module.newest(root / 'appcast.xml')
        self.assertGreaterEqual(newest, 21)
        module.check_build({'CFBundleVersion': str(newest)}, newest)
        for build in [str(newest - 1), '1', '']:
            with self.subTest(build=build), self.assertRaises(ValueError):
                module.check_build({'CFBundleVersion': build}, newest)

    def test_feed_has_the_notes_in_both_languages(self):
        s = appcast.SPARKLE
        with tempfile.TemporaryDirectory() as folder:
            prepared = Path(folder) / 'appcast.xml'
            prepared.write_text(f'''<rss xmlns:sparkle="{s}"><channel><item><sparkle:version>9999</sparkle:version>
                <sparkle:shortVersionString>9.9.9</sparkle:shortVersionString><description>old</description>
                <enclosure url="https://example.com/a.zip" sparkle:edSignature="x"/></item></channel></rss>''')
            appcast.merge(root / 'appcast.xml', prepared, '9.9.9', '9999', 'https://example.com/a.zip', root / 'release-notes/1.1.0.md')
            item = ET.parse(prepared).find('./channel/item')
            texts = {d.get(appcast.LANGUAGE): d.text for d in item.findall('description')}
            self.assertEqual(set(texts), {'en', 'de'})
            self.assertIn('<h3>Better</h3>', texts['en'])
            self.assertIn('<h3>Besser</h3>', texts['de'])
            self.assertIn('xml:lang="de"', prepared.read_text())


if __name__ == '__main__':
    unittest.main()
