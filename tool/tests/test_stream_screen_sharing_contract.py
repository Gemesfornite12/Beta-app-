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

    def test_viewer_prefers_webrtc_player_with_screen_share_and_keeps_hls_fallback(self):
        source = (ROOT / "lib/social/stream_livestream_chat.dart").read_text(encoding="utf-8")
        self.assertIn("stream_video.LivestreamPlayer(", source)
        self.assertIn("LivestreamScreenShareMode.spotlight", source)
        self.assertIn("ChatVideoPlayer(", source)


if __name__ == "__main__":
    unittest.main()
