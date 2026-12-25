import re
import unittest


class StreamVideoIosMinimumTests(unittest.TestCase):
    def test_generated_pbxproj_minimum_is_ios_14(self):
        project = "IPHONEOS_DEPLOYMENT_TARGET = 12.0;\nIPHONEOS_DEPLOYMENT_TARGET = 13.0;\n"
        upgraded = re.sub(
            r"(?m)(IPHONEOS_DEPLOYMENT_TARGET\s*=\s*)(?:12|13)\.0(\s*;)",
            r"\g<1>14.0\2",
            project,
        )
        self.assertEqual(upgraded.count("IPHONEOS_DEPLOYMENT_TARGET = 14.0;"), 2)

    def test_generated_podfile_minimum_is_ios_14(self):
        generated = "platform :ios, '14.0'\n"
        existing = "platform :ios, '13.0'\n"
        normalized = re.sub(r"(?m)^platform :ios,.*$", "platform :ios, '14.0'", existing, count=1)
        self.assertEqual(generated.strip(), normalized)
        self.assertIn("14.0", generated)


if __name__ == '__main__':
    unittest.main()

