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
        self.kotlin_build_file = '''tasks.register<Delete>("clean") {
    delete(rootProject.buildDir)
}

allprojects {
    repositories {
        google()
        mavenCentral()
    }
}
'''

    def test_adds_authenticated_mapbox_repository_to_groovy_project_dependencies(self):
        result = configure_mapbox_maven_repository(self.build_file, kotlin_dsl=False)
        self.assertIn("import org.gradle.authentication.http.BasicAuthentication", result)
        self.assertIn('url "https://api.mapbox.com/downloads/v2/releases/maven"', result)
        self.assertIn('username = "mapbox"', result)
        self.assertIn('providers.environmentVariable("MAPBOX_DOWNLOADS_TOKEN")', result)
        self.assertIn('basic(BasicAuthentication)', result)
        self.assertNotIn("MAPBOX_ACCESS_TOKEN", result)

    def test_adds_valid_kotlin_dsl_repository_and_credentials(self):
        result = configure_mapbox_maven_repository(self.kotlin_build_file, kotlin_dsl=True)
        self.assertIn('url = uri("https://api.mapbox.com/downloads/v2/releases/maven")', result)
        self.assertIn('create<BasicAuthentication>("basic")', result)
        self.assertIn('username = "mapbox"', result)
        self.assertIn('providers.environmentVariable("MAPBOX_DOWNLOADS_TOKEN")', result)
        self.assertNotIn('url "https://api.mapbox.com', result)
        self.assertNotIn('basic(BasicAuthentication)', result)

    def test_detects_kotlin_dsl_from_generated_root_file(self):
        result = configure_mapbox_maven_repository(self.kotlin_build_file)
        self.assertIn('create<BasicAuthentication>("basic")', result)

    def test_is_idempotent_for_both_dsl_formats(self):
        for source, kotlin in ((self.build_file, False), (self.kotlin_build_file, True)):
            once = configure_mapbox_maven_repository(source, kotlin_dsl=kotlin)
            self.assertEqual(once, configure_mapbox_maven_repository(once, kotlin_dsl=kotlin))

    def test_fails_if_project_repository_block_is_missing(self):
        with self.assertRaisesRegex(ValueError, "allprojects.repositories"):
            configure_mapbox_maven_repository("plugins { id 'com.android.application' }")


if __name__ == "__main__":
    unittest.main()
