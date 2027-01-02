import unittest
from pathlib import Path

ROOT = Path(__file__).parents[2]
CI = (ROOT / ".gitlab-ci.yml").read_text(encoding="utf-8")
PUBLISH = (ROOT / "tool" / "publish_codemagic_logs.sh").read_text(encoding="utf-8")


class CodemagicGitLabLogConsoleTests(unittest.TestCase):
    def test_receiver_accepts_api_and_trigger_on_the_dedicated_branch(self):
        self.assertIn("codemagic_logs_console:", CI)
        self.assertIn('CI_PIPELINE_SOURCE == "trigger"', CI)
        self.assertIn('CI_PIPELINE_SOURCE == "api"', CI)
        self.assertIn('ci/codemagic-logs-console-api-staging-20270101', CI)
        self.assertIn('JOB-TOKEN: ${CI_JOB_TOKEN}', CI)

    def test_publisher_triggers_the_same_dedicated_receiver_branch(self):
        upload_success = PUBLISH.index('Codemagic logs uploaded to GitLab Generic Package Registry')
        trigger = PUBLISH.index('GITLAB_LOG_PIPELINE_TRIGGER_TOKEN')
        upload_failure = PUBLISH.index('GitLab log upload failed')
        self.assertLess(upload_success, trigger)
        self.assertLess(trigger, upload_failure)
        self.assertIn('ref=ci/codemagic-logs-console-api-staging-20270101', PUBLISH)
        self.assertIn('variables[CODEMAGIC_LOG_BUILD_ID]', PUBLISH)


if __name__ == "__main__":
    unittest.main()
