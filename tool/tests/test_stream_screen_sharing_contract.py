from pathlib import Path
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

    def test_replaykit_cocoapods_target_uses_static_framework_linkage(self):
        source = (ROOT / "tool/configure_ios_broadcast_extension.rb").read_text(encoding="utf-8")
        self.assertIn("use_frameworks! :linkage => :static", source)
        self.assertNotIn("    use_frameworks!\n", source)

    def test_replaykit_extension_matches_staging_ios_minimum_and_team(self):
        source = (ROOT / "tool/configure_ios_broadcast_extension.rb").read_text(encoding="utf-8")
        self.assertIn("project.new_target(:app_extension, EXTENSION_NAME, :ios, '15.0')", source)
        self.assertIn("settings['IPHONEOS_DEPLOYMENT_TARGET'] = '15.0'", source)
        self.assertIn("settings['DEVELOPMENT_TEAM'] = '779469WFTW'", source)


if __name__ == "__main__":
    unittest.main()


