import unittest

from mapbox_gradle_config import configure_mapbox_maven_repository


class ConfigureMapboxMavenRepositoryTests(unittest.TestCase):
    def setUp(self):
        self.settings = """pluginManagement {
    repositories { google(); mavenCentral(); gradlePluginPortal() }
}
dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
    repositories {
        google()
        mavenCentral()
    }
}
rootProject.name = "app"
include ":app"
"""

    def test_adds_authenticated_mapbox_repository_to_dependency_repositories(self):
        result = configure_mapbox_maven_repository(self.settings)
        self.assertIn("import org.gradle.authentication.http.BasicAuthentication", result)
        self.assertIn('url = uri("https://api.mapbox.com/downloads/v2/releases/maven")', result)
        self.assertIn('username = "mapbox"', result)
        self.assertIn('providers.environmentVariable("MAPBOX_DOWNLOADS_TOKEN")', result)
        self.assertLess(result.index("dependencyResolutionManagement"), result.index("api.mapbox.com"))
        self.assertNotIn("MAPBOX_ACCESS_TOKEN", result)

    def test_is_idempotent(self):
        once = configure_mapbox_maven_repository(self.settings)
        self.assertEqual(once, configure_mapbox_maven_repository(once))

    def test_fails_if_dependency_repository_block_is_missing(self):
        with self.assertRaisesRegex(ValueError, "dependencyResolutionManagement.repositories"):
            configure_mapbox_maven_repository("pluginManagement { repositories { google() } }")


if __name__ == "__main__":
    unittest.main()
