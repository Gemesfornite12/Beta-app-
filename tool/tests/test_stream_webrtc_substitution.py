import unittest

from stream_webrtc_gradle import (
    STREAM_WEBRTC_ANDROID_ARTIFACT,
    configure_stream_webrtc_substitution,
)


class StreamWebRtcSubstitutionTests(unittest.TestCase):
    def test_groovy_uses_stream_video_sdk_artifact(self):
        result = configure_stream_webrtc_substitution("allprojects { }", kotlin_dsl=False)
        self.assertIn('substitute module("io.github.webrtc-sdk:android")', result)
        self.assertIn(STREAM_WEBRTC_ANDROID_ARTIFACT, result)

    def test_kotlin_dsl_uses_stream_video_sdk_artifact(self):
        result = configure_stream_webrtc_substitution("allprojects { }", kotlin_dsl=True)
        self.assertIn('substitute(module("io.github.webrtc-sdk:android"))', result)
        self.assertIn(STREAM_WEBRTC_ANDROID_ARTIFACT, result)

    def test_is_idempotent(self):
        once = configure_stream_webrtc_substitution("allprojects { }", kotlin_dsl=False)
        twice = configure_stream_webrtc_substitution(once, kotlin_dsl=False)
        self.assertEqual(once, twice)

    def test_uses_stream_video_156_artifact(self):
        self.assertEqual(
            STREAM_WEBRTC_ANDROID_ARTIFACT,
            "io.getstream:stream-video-webrtc-android:156.0.7",
        )


if __name__ == "__main__":
    unittest.main()
