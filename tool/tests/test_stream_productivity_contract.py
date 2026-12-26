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

    def test_bridge_serializes_concurrent_stream_connections(self):
        source = (ROOT / "lib/chat/stream_chat_bridge.dart").read_text(encoding="utf-8")
        self.assertIn("Completer<void>? _connectLock", source)
        self.assertIn("await activeLock.future", source)

    def test_private_chat_wires_stream_drafts_search_and_reminder_actions(self):
        source = (ROOT / "lib/chat/private_chat_screen.dart").read_text(encoding="utf-8")
        self.assertIn("StreamChatBridge.instance", source)
        self.assertIn("showStreamChatMessageSearch", source)
        self.assertIn("StreamChatMessageActions", source)
        self.assertIn("_queueDraftSave", source)

    def test_group_chat_wires_stream_drafts_search_and_reminder_actions(self):
        source = (ROOT / "lib/chat/group_chat_screen.dart").read_text(encoding="utf-8")
        self.assertIn("StreamChatBridge.instance", source)
        self.assertIn("showStreamChatMessageSearch", source)
        self.assertIn("StreamChatMessageActions", source)
        self.assertIn("_queueGroupDraftSave", source)

    def test_productivity_widgets_call_stream_search_and_reminder_apis(self):
        source = (ROOT / "lib/chat/stream_chat_productivity_widgets.dart").read_text(encoding="utf-8")
        self.assertIn("searchMessages(", source)
        self.assertIn("createReminder(", source)
        self.assertIn("deleteReminder(", source)
        self.assertIn("Duration(milliseconds: 350)", source)


    def test_bridge_exposes_stream_moderation_actions(self):
        source = (ROOT / "lib/chat/stream_chat_bridge.dart").read_text(encoding="utf-8")
        for api in ("flagMessage", "flagUser", "muteUser"):
            with self.subTest(api=api):
                self.assertIn(api, source)

    def test_message_actions_offer_report_and_mute(self):
        source = (ROOT / "lib/chat/stream_chat_productivity_widgets.dart").read_text(encoding="utf-8")
        self.assertIn("Reportar mensaje", source)
        self.assertIn("Silenciar usuario", source)
        self.assertIn("senderUserId", source)

    def test_stream_push_registers_current_and_refreshed_fcm_tokens(self):
        push_source = (ROOT / "lib/notifications/omni_push_notifications.dart").read_text(encoding="utf-8")
        bridge_source = (ROOT / "lib/chat/stream_chat_bridge.dart").read_text(encoding="utf-8")
        self.assertIn("attachStreamClient", bridge_source)
        self.assertIn("client.addDevice(token, PushProvider.firebase)", push_source)
        self.assertIn("messaging.onTokenRefresh.listen", push_source)
        self.assertIn("_registerStreamToken(user.uid, newToken)", push_source)
        self.assertIn("client.state.currentUser?.id != uid", push_source)


if __name__ == "__main__":
    unittest.main()
