"""Patch camera permissions into the official Flutter native scaffolds in CI."""
from pathlib import Path

android_manifest = Path(".ci_scaffold/android/app/src/main/AndroidManifest.xml")
manifest = android_manifest.read_text(encoding="utf-8")
permission = '    <uses-permission android:name="android.permission.CAMERA" />\n'
if "android.permission.CAMERA" not in manifest:
    manifest = manifest.replace("<application", permission + "    <application", 1)
android_manifest.write_text(manifest, encoding="utf-8")

ios_plist = Path(".ci_scaffold/ios/Runner/Info.plist")
plist = ios_plist.read_text(encoding="utf-8")
usage = "\t<key>NSCameraUsageDescription</key>\n\t<string>La cámara se usa para la prueba de filtros de OmniStudio.</string>\n"
if "NSCameraUsageDescription" not in plist:
    plist = plist.replace("<dict>", "<dict>\n" + usage, 1)
ios_plist.write_text(plist, encoding="utf-8")
