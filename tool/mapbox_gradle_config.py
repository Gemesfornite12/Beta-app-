"""Configure authenticated Mapbox Maven access in Flutter's generated root Gradle file."""

import re

MARKER = "https://api.mapbox.com/downloads/v2/releases/maven"


def configure_mapbox_maven_repository(build_text: str) -> str:
    """Add Mapbox's authenticated Maven repository to all project dependencies."""
    if MARKER in build_text:
        return build_text

    pattern = r"(?s)(allprojects\s*\{.*?\brepositories\s*\{)"
    match = re.search(pattern, build_text)
    if not match:
        raise ValueError("Generated Android build.gradle has no allprojects.repositories block")

    import_line = "import org.gradle.authentication.http.BasicAuthentication"
    if import_line not in build_text:
        build_text = import_line + "\n" + build_text
        match = re.search(pattern, build_text)

    repository = """
        maven {
            url "https://api.mapbox.com/downloads/v2/releases/maven"
            authentication { basic(BasicAuthentication) }
            credentials {
                username = "mapbox"
                password = providers.gradleProperty("MAPBOX_DOWNLOADS_TOKEN")
                    .orElse(providers.environmentVariable("MAPBOX_DOWNLOADS_TOKEN"))
                    .getOrNull()
            }
        }
"""
    return build_text[: match.end()] + repository + build_text[match.end() :]
