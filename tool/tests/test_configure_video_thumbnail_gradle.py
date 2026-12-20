import tempfile
import unittest
from pathlib import Path

from configure_video_thumbnail_gradle import configure_video_thumbnail


class ConfigureVideoThumbnailGradleTests(unittest.TestCase):
    def make_cache(self, root: Path, content: str) -> Path:
        gradle = root / "hosted" / "pub.dev" / "video_thumbnail-0.5.6" / "android" / "build.gradle"
        gradle.parent.mkdir(parents=True)
        gradle.write_text(content, encoding="utf-8")
        return root

    def test_replaces_jcenter_with_maven_central(self):
        with tempfile.TemporaryDirectory() as tmp:
            cache = self.make_cache(Path(tmp), "repositories {\\n    jcenter()\\n}\\n")
            changed = configure_video_thumbnail(cache)
            gradle = next((cache / "hosted" / "pub.dev").glob("video_thumbnail-*/android/build.gradle"))
            self.assertEqual(changed, gradle)
            self.assertIn("mavenCentral()", gradle.read_text(encoding="utf-8"))
            self.assertNotIn("jcenter()", gradle.read_text(encoding="utf-8"))

    def test_is_idempotent(self):
        with tempfile.TemporaryDirectory() as tmp:
            cache = self.make_cache(Path(tmp), "repositories {\\n    mavenCentral()\\n}\\n")
            self.assertIsNone(configure_video_thumbnail(cache))

    def test_fails_when_expected_package_is_missing(self):
        with tempfile.TemporaryDirectory() as tmp:
            with self.assertRaisesRegex(FileNotFoundError, "video_thumbnail 0.5.6"):
                configure_video_thumbnail(Path(tmp))

    def test_fails_on_unrecognized_repository_configuration(self):
        with tempfile.TemporaryDirectory() as tmp:
            cache = self.make_cache(Path(tmp), "repositories {\\n    jcenter() // legacy\\n}\\n")
            with self.assertRaisesRegex(RuntimeError, "Unexpected video_thumbnail repository"):
                configure_video_thumbnail(cache)


if __name__ == "__main__":
    unittest.main()
