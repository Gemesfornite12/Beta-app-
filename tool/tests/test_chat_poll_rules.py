import json
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


class ChatPollRulesTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.rules = json.loads((ROOT / "Readme.firebace.rules").read_text(encoding="utf-8"))["rules"]

    def test_private_poll_access_is_limited_to_chat_members(self):
        polls = self.rules["privateChats"]["$chatId"]["polls"]
        self.assertIn("privateChats", polls[".read"])
        self.assertIn("meta", polls[".read"])
        self.assertIn("!data.exists()", polls["$pollId"][".write"])
        self.assertIn("createdBy", polls["$pollId"][".write"])

    def test_group_poll_access_is_limited_to_group_members(self):
        polls = self.rules["groupChats"]["$groupId"]["polls"]
        self.assertIn("groupChats", polls[".read"])
        self.assertIn("meta", polls[".read"])
        self.assertIn("!data.exists()", polls["$pollId"][".write"])

    def test_votes_are_scoped_to_the_authenticated_voter_and_existing_option(self):
        for parent in [self.rules["privateChats"]["$chatId"]["polls"],
                       self.rules["groupChats"]["$groupId"]["polls"]]:
            vote = parent["$pollId"]["votes"]["$uid"]
            self.assertIn("auth.uid == $uid", vote[".write"])
            self.assertIn("options", vote[".write"])
            self.assertIn("optionId", vote[".validate"])
            self.assertIn("votedAt", vote[".validate"])

    def test_group_messages_allow_member_attachments_without_weakening_unknown_field_checks(self):
        private_message = self.rules["privateChats"]["$chatId"]["messages"]["$messageId"]
        group_message = self.rules["groupChats"]["$groupId"]["messages"]["$messageId"]
        self.assertIs(private_message["$other"][".validate"], False)
        self.assertIs(group_message["$other"][".validate"], False)
        self.assertIn("newData.child('text').val().length > 0", private_message[".validate"])
        self.assertIn("newData.child('mediaType').isString()", group_message[".validate"])
        self.assertIn("newData.child('mediaUrl').isString()", group_message[".validate"])
        self.assertIn("newData.child('senderUid').val() == auth.uid", group_message[".validate"])
        self.assertIn("newData.parent().child('mediaUrl').isString()", group_message['text']['.validate'])
        self.assertIn('document', group_message['mediaType']['.validate'])
        self.assertIn('audio', group_message['mediaType']['.validate'])
        self.assertIs(group_message['$other']['.validate'], False)


    def test_poll_rules_use_supported_rtdb_rule_methods(self):
        serialized = json.dumps(self.rules)
        self.assertNotIn("numChildren()", serialized)
        for parent in [self.rules["privateChats"]["$chatId"]["polls"],
                       self.rules["groupChats"]["$groupId"]["polls"]]:
            self.assertIn("newData.child('options').exists()", parent["$pollId"][".validate"])

    def test_emulator_poll_rules_match_staging_rules(self):
        emulator = json.loads(
            (ROOT / "tool/social-chat-rules-emulator/database.rules.json")
            .read_text(encoding="utf-8")
        )["rules"]
        self.assertEqual(
            emulator["privateChats"]["$chatId"]["polls"],
            self.rules["privateChats"]["$chatId"]["polls"],
        )
        self.assertEqual(
            emulator["groupChats"]["$groupId"]["polls"],
            self.rules["groupChats"]["$groupId"]["polls"],
        )
        self.assertEqual(
            emulator['groupChats']['$groupId']['messages'],
            self.rules['groupChats']['$groupId']['messages'],
        )
        self.assertTrue(
            (ROOT / "tool/social-chat-rules-emulator/test/polls.rules.test.mjs").is_file()
        )


if __name__ == "__main__":
    unittest.main()
