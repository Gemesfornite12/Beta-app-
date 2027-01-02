import importlib.util
import tempfile
import unittest
from pathlib import Path

MODULE = Path(__file__).parents[1] / "codemagic_log_sanitizer.py"
spec = importlib.util.spec_from_file_location("codemagic_log_sanitizer", MODULE)
sanitizer = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sanitizer)


class CodemagicLogSanitizerTests(unittest.TestCase):
    def test_redacts_environment_secret_from_xcode_log(self):
        with tempfile.TemporaryDirectory() as tmp:
            log = Path(tmp) / "xcodebuild.log"
            log.write_text("request header: Bearer env-secret-value\\n", encoding="utf-8")
            sanitizer.redact_file(log, ["env-secret-value"])
            self.assertNotIn("env-secret-value", log.read_text(encoding="utf-8"))
            self.assertIn("[REDACTED]", log.read_text(encoding="utf-8"))

    def test_redacts_authorization_and_assignment_patterns(self):
        with tempfile.TemporaryDirectory() as tmp:
            log = Path(tmp) / "build.log"
            log.write_text("Authorization: Bearer abc.def\\nAPI_TOKEN=topsecret\\n", encoding="utf-8")
            sanitizer.redact_file(log, [])
            content = log.read_text(encoding="utf-8")
            self.assertNotIn("abc.def", content)
            self.assertNotIn("topsecret", content)


if __name__ == "__main__":
    unittest.main()
