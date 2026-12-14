import importlib.util
import plistlib
import tempfile
import unittest
from pathlib import Path
from xml.dom import minidom

SCRIPT = Path(__file__).resolve().parents[1] / "update-appcast-requirements.py"
SPEC = importlib.util.spec_from_file_location("appcast_requirements", SCRIPT)
MODULE = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(MODULE)


class AppcastRequirementsTests(unittest.TestCase):
    def test_preserves_signed_enclosure_and_older_release(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            info = root / "Info.plist"
            info.write_bytes(plistlib.dumps({
                "CFBundleVersion": "55",
                "LSMinimumSystemVersion": "11.0",
                "PinboardShotMinimumSystemVersion": "14.0",
            }))
            feed = root / "appcast.xml"
            feed.write_text('''<?xml version="1.0"?>
<rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle"><channel>
<item><sparkle:version>55</sparkle:version><sparkle:minimumSystemVersion>11.0</sparkle:minimumSystemVersion>
<enclosure url="https://example.test/app.zip" length="123" sparkle:edSignature="test-signature"/>
<description><![CDATA[<p>中文 and English notes</p>]]></description></item>
<item><sparkle:version>54</sparkle:version><sparkle:minimumSystemVersion>13.0</sparkle:minimumSystemVersion></item>
</channel></rss>''')
            before = minidom.parse(str(feed))
            enclosure = before.getElementsByTagName("enclosure")[0].toxml()
            previous = before.getElementsByTagName("item")[1].toxml()
            description = before.getElementsByTagName("description")[0].toxml()
            MODULE.update_requirements(feed, info)
            after = minidom.parse(str(feed))
            self.assertEqual(after.getElementsByTagName("sparkle:minimumSystemVersion")[0].firstChild.data, "14.0")
            self.assertEqual(after.getElementsByTagName("enclosure")[0].toxml(), enclosure)
            self.assertEqual(after.getElementsByTagName("item")[1].toxml(), previous)
            self.assertEqual(after.getElementsByTagName("description")[0].toxml(), description)

    def test_wrong_build_leaves_feed_untouched(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            info = root / "Info.plist"
            info.write_bytes(plistlib.dumps({"CFBundleVersion": "55", "PinboardShotMinimumSystemVersion": "14.0"}))
            feed = root / "appcast.xml"
            original = b'<rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle"><channel><item><sparkle:version>54</sparkle:version></item></channel></rss>'
            feed.write_bytes(original)
            with self.assertRaises(ValueError):
                MODULE.update_requirements(feed, info)
            self.assertEqual(feed.read_bytes(), original)


if __name__ == "__main__":
    unittest.main()
