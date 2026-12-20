import tempfile
import unittest
from pathlib import Path

from configure_mapbox_compile_sdk import COMPILE_SDK, configure_mapbox_compile_sdk


class ConfigureMapboxCompileSdkTests(unittest.TestCase):
    def make_cache(self, root: Path, content: str) -> Path:
        gradle = root / "hosted" / "pub.dev" / "mapbox_maps_flutter-2.4.1" / "android" / "build.gradle"
        gradle.parent.mkdir(parents=True)
        gradle.write_text(content, encoding="utf-8")
        return root

    def test_replaces_mapbox_android_33_with_36(self):
        with tempfile.TemporaryDirectory() as tmp:
            cache = self.make_cache(Path(tmp), "android {\n    compileSdk 33\n}\n")
            changed = configure_mapbox_compile_sdk(cache)
            actual = next((cache / "hosted" / "pub.dev").glob("mapbox_maps_flutter-*/android/build.gradle")).read_text()
            self.assertEqual(len(changed), 1)
            self.assertIn(f"compileSdk {COMPILE_SDK}", actual)
            self.assertNotIn("compileSdk 33", actual)

    def test_is_idempotent(self):
        with tempfile.TemporaryDirectory() as tmp:
            cache = self.make_cache(Path(tmp), f"android {{\n    compileSdk {COMPILE_SDK}\n}}\n")
            self.assertEqual(configure_mapbox_compile_sdk(cache), [])

    def test_fails_when_mapbox_is_missing(self):
        with tempfile.TemporaryDirectory() as tmp:
            with self.assertRaisesRegex(FileNotFoundError, "mapbox_maps_flutter"):
                configure_mapbox_compile_sdk(Path(tmp))

    def test_fails_on_unrecognized_compile_sdk(self):
        with tempfile.TemporaryDirectory() as tmp:
            cache = self.make_cache(Path(tmp), "android {\n    compileSdk 34\n}\n")
            with self.assertRaisesRegex(RuntimeError, "Unexpected Mapbox compileSdk"):
                configure_mapbox_compile_sdk(cache)


if __name__ == "__main__":
    unittest.main()
