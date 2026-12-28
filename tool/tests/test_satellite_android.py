import tempfile
import unittest
from pathlib import Path

from tool.satellite_android import configure_satellite_android


class SatelliteAndroidConfigTests(unittest.TestCase):
    def test_installs_network_permissions_and_satellite_activity(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            scaffold = root / "scaffold"
            main = scaffold / "app/src/main"
            kotlin = main / "kotlin/com/generated/app"
            kotlin.mkdir(parents=True)
            (main / "AndroidManifest.xml").write_text(
                '<manifest xmlns:android="http://schemas.android.com/apk/res/android">\n'
                '    <application android:label="test" />\n</manifest>',
                encoding="utf-8",
            )
            (kotlin / "MainActivity.kt").write_text(
                "package com.generated.app\nclass MainActivity",
                encoding="utf-8",
            )
            (root / "android").mkdir()
            (root / "android/MainActivity.kt").write_text(
                "package com.omnistudio.placeholder\n"
                'import android.net.NetworkCapabilities\n'
                "class MainActivity { /* bindSatelliteNetwork */ }",
                encoding="utf-8",
            )

            configure_satellite_android(scaffold, root)

            manifest = (main / "AndroidManifest.xml").read_text(encoding="utf-8")
            for permission in (
                "android.permission.INTERNET",
                "android.permission.ACCESS_NETWORK_STATE",
                "android.permission.CHANGE_NETWORK_STATE",
            ):
                self.assertIn(permission, manifest)
            activity = (kotlin / "MainActivity.kt").read_text(encoding="utf-8")
            self.assertIn("package com.generated.app", activity)
            self.assertIn("TRANSPORT_SATELLITE", activity)
            self.assertIn(
                "removeCapability(NetworkCapabilities.NET_CAPABILITY_NOT_BANDWIDTH_CONSTRAINED)",
                activity,
            )
            self.assertNotIn("SEND_SMS", activity)

    def test_fails_if_generated_main_activity_is_missing(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            (root / "scaffold/app/src/main").mkdir(parents=True)
            (root / "scaffold/app/src/main/AndroidManifest.xml").write_text(
                '<manifest><application /></manifest>', encoding="utf-8"
            )
            (root / "android").mkdir()
            (root / "android/MainActivity.kt").write_text("package x", encoding="utf-8")
            with self.assertRaisesRegex(RuntimeError, "MainActivity.kt"):
                configure_satellite_android(root / "scaffold", root)


if __name__ == "__main__":
    unittest.main()
