"""Configure authenticated Mapbox Maven access in Flutter's generated root Gradle file."""

import os
import re

MARKER = "https://api.mapbox.com/downloads/v2/releases/maven"


def report_mapbox_downloads_token_status() -> str:
    """Report only whether the download token exists; never expose its value."""
    status = "PRESENTE" if os.environ.get("MAPBOX_DOWNLOADS_TOKEN") else "AUSENTE"
    print(f"MAPBOX_DOWNLOADS_TOKEN: {status}")
    return status


def configure_mapbox_maven_repository(build_text: str, kotlin_dsl: bool | None = None) -> str:
    """Add Mapbox's authenticated Maven repository to all project dependencies."""
    report_mapbox_downloads_token_status()
    if MARKER in build_text:
        return build_text

    if kotlin_dsl is None:
        # Flutter's generated Kotlin root build uses typed task registration;
        # Groovy's generated equivalent uses the two-argument register form.
        kotlin_dsl = bool(re.search(r"tasks\\.register\\s*<", build_text))

    pattern = r"(?s)(allprojects\\s*\\{.*?\\brepositories\\s*\\{)"
    match = re.search(pattern, build_text)
    if not match:
        raise ValueError("Generated Android root Gradle file has no allprojects.repositories block")

    import_line = "import org.gradle.authentication.http.BasicAuthentication"
    if import_line not in build_text:
        build_text = import_line + "\\n" + build_text
        match = re.search(pattern, build_text)

    if kotlin_dsl:
        repository = \` 
        maven {
            url = uri("https://api.mapbox.com/downloads/v2/releases/maven")
            credentials {
                username = "mapbox"
                password = providers.gradleProperty("MAPBOX_DOWNLOADS_TOKEN")
                    .orElse(providers.environmentVariable("MAPBOX_DOWNLOADS_TOKEN"))
                    .getOrNull()
            }
            authentication {
                create<BasicAuthentication>("basic")
            }
        }
\`
    else:
        repository = \`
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
\`
    return build_text[: match.end()] + repository + build_text[match.end() :]
