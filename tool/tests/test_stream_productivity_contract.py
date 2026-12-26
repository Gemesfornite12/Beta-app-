import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


class StreamProductivityContractTests(unittest.TestCase):
    def test_bridge_exposes_stream_backed_drafts_search_and_reminders(self):
        source = (ROOT / "lib/chat/stream_chat_bridge.dart").read_text(encoding="utf-8")
        for api in (
            "saveDraft",
            "loadDraft",
            "searchMessages",
            "createReminder",
            "deleteReminder",
        ):
            with self.subTest(api=api):
                self.assertIn(api, source)

    def test_private_chat_uses_stream_drafts_and_remote_search(self):
        source = (ROOT / "lib/chat/private_chat_screen.dart").read_text(encoding="utf-8")
        self.assertIn("StreamChatBridge.instance", source)
        self.assertIn("searchMessages", source)
        self.assertIn("createReminder", source)
        self.assertIn("saveDraft", source)

    def test_group_chat_uses_stream_drafts_search_and_reminders(self):
        source = (ROOT / "lib/chat/group_chat_screen.dart").read_text(encoding="utf-8")
        self.assertIn("StreamChatBridge.instance", source)
        self.assertIn("searchMessages", source)
        self.assertIn("createReminder", source)
        self.assertIn("saveDraft", source)


if __name__ == "__main__":
    unittest.main()
