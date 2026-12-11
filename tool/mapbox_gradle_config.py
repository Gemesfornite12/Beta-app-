"""Configure the authenticated Mapbox Maven repository in generated Android settings."""

import re

MARKER = "https://api.mapbox.com/downloads/v2/releases/maven"


def configure_mapbox_maven_repository(settings_text: str) -> str:
    """Add Mapbox's authenticated Maven repository to dependency resolution."""
    if MARKER in settings_text:
        return settings_text

    pattern = r"(?s)(dependencyResolutionManagement\s*\{.*?\brepositories\s*\{)"
    match = re.search(pattern, settings_text)
    if not match:
        raise ValueError(
            "Generated Android settings.gradle has no "
            "dependencyResolutionManagement.repositories block"
        )

    import_line = "import org.gradle.authentication.http.BasicAuthentication"
    if import_line not in settings_text:
        settings_text = import_line + "\n" + settings_text
        match = re.search(pattern, settings_text)

    repository = """
        maven {
            url = uri("https://api.mapbox.com/downloads/v2/releases/maven")
            authentication { basic(BasicAuthentication) }
            credentials {
                username = "mapbox"
                password = providers.gradleProperty("MAPBOX_DOWNLOADS_TOKEN")
                    .orElse(providers.environmentVariable("MAPBOX_DOWNLOADS_TOKEN"))
                    .getOrNull()
            }
        }
"""
    return settings_text[: match.end()] + repository + settings_text[match.end() :]
