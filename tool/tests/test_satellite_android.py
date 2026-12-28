import tempfile
import unittest
from pathlib import Path

from tool.satellite_android import configure_satellite_android


class SatelliteAndroidConfigTests(unittest.TestCase):
    def test_installs_network_permissions_metadata_and_automatic_activity(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            scaffold = root / "scaffold"
            main = scaffold / "app/src/main"
            kotlin = main / "kotlin/com/generated/app"
            kotlin.mkdir(parents=True)
            (main / "AndroidManifest.xml").write_text(
                '<manifest xmlns:android="http://schemas.android.com/apk/res/android">\\n'
                '    <application android:label="test" />\\n</manifest>',
                encoding="utf-8",
            )
            (kotlin / "MainActivity.kt").write_text(
                "package com.generated.app\\nclass MainActivity",
                encoding="utf-8",
            )

            repository_root = Path(__file__).resolve().parents[2]
            configure_satellite_android(scaffold, repository_root, "com.generated.app")

            manifest = (main / "AndroidManifest.xml").read_text(encoding="utf-8")
            for permission in (
                "android.permission.INTERNET",
                "android.permission.ACCESS_NETWORK_STATE",
                "android.permission.CHANGE_NETWORK_STATE",
            ):
                self.assertIn(permission, manifest)
            self.assertIn(
                'android:name="android.telephony.PROPERTY_SATELLITE_DATA_OPTIMIZED" '
                'android:value="com.generated.app"',
                manifest,
            )
            activity = (kotlin / "MainActivity.kt").read_text(encoding="utf-8")
            self.assertIn("package com.generated.app", activity)
            self.assertIn("TRANSPORT_SATELLITE", activity)
            self.assertIn("startSatelliteMonitoring()", activity)
            self.assertIn("EventChannel", activity)
            self.assertIn("linkDownstreamBandwidthKbps", activity)
            self.assertIn("linkUpstreamBandwidthKbps", activity)
            self.assertIn("MAX_CONSTRAINED_DOWNSTREAM_KBPS", activity)
            self.assertIn("MAX_CONSTRAINED_UPSTREAM_KBPS", activity)
            self.assertIn("NET_CAPABILITY_NOT_BANDWIDTH_CONSTRAINED", activity)
            self.assertIn("registerBestMatchingNetworkCallback", activity)
            self.assertIn("HandlerThread", activity)
            self.assertNotIn("registerNetworkCallback(builder.build(), callback)", activity)
            self.assertNotIn("bindProcessToNetwork", activity)
            self.assertNotIn("SEND_SMS", activity)

            configure_satellite_android(scaffold, repository_root, "com.generated.app")
            manifest = (main / "AndroidManifest.xml").read_text(encoding="utf-8")
            self.assertEqual(manifest.count("PROPERTY_SATELLITE_DATA_OPTIMIZED"), 1)

    def test_flutter_event_sink_updates_are_posted_to_main_thread(self):
        repository_root = Path(__file__).resolve().parents[2]
        template = (repository_root / "tool/templates/android/MainActivity.kt").read_text(encoding="utf-8")
        publisher = template.split("private fun publishSatelliteState()", 1)[1].split("private fun stopSatelliteMonitoring()", 1)[0]
        self.assertIn("Handler(Looper.getMainLooper())", template)
        self.assertIn("mainHandler.post {", publisher)
        self.assertIn("eventSink?.success(connected)", publisher)
        self.assertIn("synchronized(satelliteNetworks)", template)
        self.assertNotIn("eventSink?.success(isSatelliteConnected())", publisher)

    def test_rejects_invalid_package_name(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            with self.assertRaisesRegex(RuntimeError, "package name"):
                configure_satellite_android(root, root, "not a package")

    def test_fails_if_generated_main_activity_is_missing(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            main = root / "scaffold/app/src/main"
            main.mkdir(parents=True)
            (main / "AndroidManifest.xml").write_text(
                '<manifest xmlns:android="http://schemas.android.com/apk/res/android">'
                '<application /></manifest>',
                encoding="utf-8",
            )
            (root / "android").mkdir()
            (root / "android/MainActivity.kt").write_text("package x", encoding="utf-8")
            with self.assertRaisesRegex(RuntimeError, "MainActivity.kt"):
                configure_satellite_android(root / "scaffold", root, "com.generated.app")


if __name__ == "__main__":
    unittest.main()
