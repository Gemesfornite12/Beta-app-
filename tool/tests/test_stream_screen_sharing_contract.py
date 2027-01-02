from pathlib import Path
import re
import unittest


ROOT = Path(__file__).resolve().parents[2]


class StreamScreenSharingContractTests(unittest.TestCase):
    def test_host_source_has_no_literal_backslash_newline(self):
        source = (ROOT / "lib/social/stream_camera_livestream_screen.dart").read_text(encoding="utf-8")
        self.assertNotIn(r"\n", source)

    def test_host_keeps_stream_connection_alive_in_background(self):
        source = (ROOT / "lib/social/stream_camera_livestream_screen.dart").read_text(encoding="utf-8")
        self.assertIn("keepConnectionsAliveWhenInBackground: true", source)
        self.assertIn("StreamBackgroundService.init(client)", source)

    def test_android_manifest_declares_media_projection_foreground_service_permission(self):
        source = (ROOT / "tool/prepare_platforms.py").read_text(encoding="utf-8")
        self.assertIn("FOREGROUND_SERVICE_MEDIA_PROJECTION", source)
        self.assertIn("foreground_media_projection_permission", source)

    def test_viewer_supports_screen_share_and_keeps_hls_fallback(self):
        source = (ROOT / "lib/social/stream_livestream_chat.dart").read_text(encoding="utf-8")
        self.assertIn("stream_video.LivestreamPlayer(", source)
        self.assertIn("stream_video.Call? _call", source)
        self.assertIn("stream_video.StreamVideo? pendingClient", source)
        self.assertIn("LivestreamScreenShareMode.spotlight", source)
        self.assertIn("ChatVideoPlayer(", source)

    def test_codemagic_uses_dart_312_compatible_flutter_and_replaykit_target_script(self):
        workflow = (ROOT / "codemagic.yaml").read_text(encoding="utf-8")
        self.assertIn("flutter: 3.44.0", workflow)
        self.assertIn("ruby tool/configure_ios_broadcast_extension.rb", workflow)

    def test_ios_background_modes_keep_stream_call_alive_when_app_is_backgrounded(self):
        source = (ROOT / "tool/prepare_platforms.py").read_text(encoding="utf-8")
        self.assertIn('"audio"', source)
        self.assertNotIn('"processing"', source)
        self.assertNotIn('"BGTaskSchedulerPermittedIdentifiers"', source)

    def test_replaykit_extension_uses_stream_broadcast_handler_and_app_group(self):
        source = (ROOT / "tool/configure_ios_broadcast_extension.rb").read_text(encoding="utf-8")
        self.assertIn("BroadcastSampleHandler", source)
        self.assertIn("RTCAppGroupIdentifier", source)
        self.assertIn("RTCScreenSharingExtension", source)
        self.assertIn("stream_video_screen_sharing", source)


    def test_broadcast_extension_does_not_wrap_static_flutter_pod_in_dynamic_framework(self):
        source = (ROOT / "tool/configure_ios_broadcast_extension.rb").read_text(encoding="utf-8")
        match = re.search(
            r"target '#{EXTENSION_NAME}' do(.*?)^  end$",
            source,
            re.MULTILINE | re.DOTALL,
        )
        self.assertIsNotNone(match)
        self.assertNotIn("use_frameworks!", match.group(1))
        self.assertIn("pod 'stream_video_screen_sharing'", match.group(1))


if __name__ == "__main__":
    unittest.main()
