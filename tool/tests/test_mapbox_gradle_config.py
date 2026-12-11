import unittest

from mapbox_gradle_config import configure_mapbox_maven_repository


class ConfigureMapboxMavenRepositoryTests(unittest.TestCase):
    def setUp(self):
        self.build_file = """allprojects {
    repositories {
        google()
        mavenCentral()
    }
}
"""

    def test_adds_authenticated_mapbox_repository_to_all_project_dependencies(self):
        result = configure_mapbox_maven_repository(self.build_file)
        self.assertIn("import org.gradle.authentication.http.BasicAuthentication", result)
        self.assertIn('url "https://api.mapbox.com/downloads/v2/releases/maven"', result)
        self.assertIn('username = "mapbox"', result)
        self.assertIn('providers.environmentVariable("MAPBOX_DOWNLOADS_TOKEN")', result)
        self.assertLess(result.index("allprojects"), result.index("api.mapbox.com"))
        self.assertNotIn("MAPBOX_ACCESS_TOKEN", result)

    def test_is_idempotent(self):
        once = configure_mapbox_maven_repository(self.build_file)
        self.assertEqual(once, configure_mapbox_maven_repository(once))

    def test_fails_if_project_repository_block_is_missing(self):
        with self.assertRaisesRegex(ValueError, "allprojects.repositories"):
            configure_mapbox_maven_repository("plugins { id 'com.android.application' }")


if __name__ == "__main__":
    unittest.main()
