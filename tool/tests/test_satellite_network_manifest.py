import unittest
from satellite_network_manifest import add_satellite_optimization_metadata, META_DATA_NAME

PACKAGE = "com.omnistudio.omnistudioFlutterPrototype"
MANIFEST = '''<manifest xmlns:android="http://schemas.android.com/apk/res/android">
    <application android:label="OmniStudio">
    </application>
</manifest>'''

class SatelliteManifestTests(unittest.TestCase):
    def test_adds_official_metadata_to_application(self):
        result = add_satellite_optimization_metadata(MANIFEST, PACKAGE)
        self.assertIn(f'android:name="{META_DATA_NAME}"', result)
        self.assertIn(f'android:value="{PACKAGE}"', result)
        self.assertLess(result.index('<application'), result.index(META_DATA_NAME))
        self.assertLess(result.index(META_DATA_NAME), result.index('</application>'))

    def test_is_idempotent(self):
        once = add_satellite_optimization_metadata(MANIFEST, PACKAGE)
        self.assertEqual(once, add_satellite_optimization_metadata(once, PACKAGE))

    def test_rejects_wrong_package_if_already_declared(self):
        with self.assertRaisesRegex(ValueError, "different application ID"):
            add_satellite_optimization_metadata(
                add_satellite_optimization_metadata(MANIFEST, PACKAGE), "com.other.app")

    def test_rejects_invalid_package(self):
        with self.assertRaises(ValueError):
            add_satellite_optimization_metadata(MANIFEST, "not-valid")

if __name__ == '__main__':
    unittest.main()
