"""Gradle dependency alignment for Stream Video and Metered WebRTC."""

STREAM_WEBRTC_ANDROID_ARTIFACT = "io.getstream:stream-video-webrtc-android:156.0.7"


def configure_stream_webrtc_substitution(gradle_text: str, kotlin_dsl: bool) -> str:
    """Resolve both Flutter plugins against Stream's current Android WebRTC AAR."""
    marker = "io.github.webrtc-sdk:android"
    if marker in gradle_text and STREAM_WEBRTC_ANDROID_ARTIFACT in gradle_text:
        return gradle_text
    if kotlin_dsl:
        block = (
            "\nsubprojects {"
            "\n    configurations.configureEach {"
            "\n        resolutionStrategy.dependencySubstitution {"
            f'\n            substitute(module("{marker}")).using(module("{STREAM_WEBRTC_ANDROID_ARTIFACT}"))'
            "\n        }"
            "\n    }"
            "\n}\n"
        )
    else:
        block = (
            "\nsubprojects {"
            "\n    configurations.configureEach {"
            "\n        resolutionStrategy.dependencySubstitution {"
            f'\n            substitute module("{marker}") using module("{STREAM_WEBRTC_ANDROID_ARTIFACT}")'
            "\n        }"
            "\n    }"
            "\n}\n"
        )
    return gradle_text + block
