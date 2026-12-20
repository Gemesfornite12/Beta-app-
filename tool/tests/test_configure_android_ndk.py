import tempfile
import unittest
from pathlib import Path

from configure_android_ndk import NDK_VERSION, configure_jni_ndk


class ConfigureJniNdkTests(unittest.TestCase):
    def make_cache(self, root: Path, content: str) -> Path:
        gradle = root / "hosted" / "pub.dev" / "jni-1.3.0" / "android" / "build.gradle"
        gradle.parent.mkdir(parents=True)
        gradle.write_text(content, encoding="utf-8")
        return root

    def test_replaces_flutter_default_with_project_ndk(self):
        with tempfile.TemporaryDirectory() as tmp:
            cache = self.make_cache(Path(tmp), "android {\\n    ndkVersion = flutter.ndkVersion\\n}\\n")
            changed = configure_jni_ndk(cache)
            actual = next((cache / "hosted" / "pub.dev").glob("jni-*/android/build.gradle")).read_text()
            self.assertEqual(len(changed), 1)
            self.assertIn(f'ndkVersion = "{NDK_VERSION}"', actual)
            self.assertNotIn("flutter.ndkVersion", actual)

    def test_is_idempotent(self):
        with tempfile.TemporaryDirectory() as tmp:
            cache = self.make_cache(Path(tmp), f'android {{\\n    ndkVersion = "{NDK_VERSION}"\\n}}\\n')
            self.assertEqual(configure_jni_ndk(cache), [])

    def test_fails_when_jni_is_missing(self):
        with tempfile.TemporaryDirectory() as tmp:
            with self.assertRaisesRegex(FileNotFoundError, "package:jni"):
                configure_jni_ndk(Path(tmp))

    def test_fails_on_unrecognized_ndk_declaration(self):
        with tempfile.TemporaryDirectory() as tmp:
            cache = self.make_cache(Path(tmp), 'android {\\n    ndkVersion = "28.2.13676358"\\n}\\n')
            with self.assertRaisesRegex(RuntimeError, "Unexpected package:jni"):
                configure_jni_ndk(cache)


if __name__ == "__main__":
    unittest.main()
