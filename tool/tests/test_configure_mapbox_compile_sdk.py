import tempfile
import unittest
from pathlib import Path

from configure_mapbox_compile_sdk import COMPILE_SDK, configure_plugin_compile_sdks


class ConfigurePluginCompileSdkTests(unittest.TestCase):
    def make_cache(self, root: Path, files: dict[str, str]) -> Path:
        for relative, content in files.items():
            path = root / "hosted" / "pub.dev" / relative
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(content, encoding="utf-8")
        return root

    def test_updates_mapbox_and_video_thumbnail_to_api_36(self):
        with tempfile.TemporaryDirectory() as tmp:
            cache = self.make_cache(Path(tmp), {
                "mapbox_maps_flutter-2.4.1/android/build.gradle": "android {\n    compileSdk 33\n}\n",
                "video_thumbnail-0.5.6/android/build.gradle": "android {\n    compileSdkVersion 33\n}\n",
            })
            changed = configure_plugin_compile_sdks(cache)
            self.assertEqual(len(changed), 2)
            mapbox = (cache / "hosted/pub.dev/mapbox_maps_flutter-2.4.1/android/build.gradle").read_text()
            video = (cache / "hosted/pub.dev/video_thumbnail-0.5.6/android/build.gradle").read_text()
            self.assertIn("compileSdk 36", mapbox)
            self.assertIn("compileSdkVersion 36", video)

    def test_is_idempotent(self):
        with tempfile.TemporaryDirectory() as tmp:
            cache = self.make_cache(Path(tmp), {
                "mapbox_maps_flutter-2.4.1/android/build.gradle": f"android {{\n    compileSdk {COMPILE_SDK}\n}}\n",
            })
            self.assertEqual(configure_plugin_compile_sdks(cache), [])

    def test_fails_when_no_plugin_gradle_is_found(self):
        with tempfile.TemporaryDirectory() as tmp:
            with self.assertRaisesRegex(FileNotFoundError, "Flutter plugin"):
                configure_plugin_compile_sdks(Path(tmp))

    def test_ignores_plugins_already_using_a_newer_sdk(self):
        with tempfile.TemporaryDirectory() as tmp:
            cache = self.make_cache(Path(tmp), {
                "some_plugin-1.0.0/android/build.gradle": "android {\n    compileSdk 37\n}\n",
            })
            self.assertEqual(configure_plugin_compile_sdks(cache), [])


if __name__ == "__main__":
    unittest.main()
