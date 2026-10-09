"""Prepare canonical Flutter Android/iOS scaffolds for this private prototype."""
from pathlib import Path
import re

android_manifest = Path(".ci_scaffold/android/app/src/main/AndroidManifest.xml")
manifest = android_manifest.read_text(encoding="utf-8")
permission = '    <uses-permission android:name="android.permission.CAMERA" />\n'
if "android.permission.CAMERA" not in manifest:
    manifest = manifest.replace("<application", permission + "    <application", 1)
android_manifest.write_text(manifest, encoding="utf-8")

# MediaPipe Tasks requires API 24, matching the existing Kotlin Beta app.
# Flutter's generated DSL syntax varies slightly by template version, so replace
# the declared minSdk setting rather than relying on one exact spelling.
gradle_kts = Path(".ci_scaffold/android/app/build.gradle.kts")
if gradle_kts.exists():
    text = gradle_kts.read_text(encoding="utf-8")
    text, count = re.subn(
        r"(?m)^([ \t]*)(?:minSdk|minSdkVersion)\s*=\s*.+$",
        r"\1minSdk = 24",
        text,
        count=1,
    )
    if count != 1:
        raise RuntimeError("Could not set API 24 in generated Kotlin Gradle file")
    if 'noCompress += "task"' not in text:
        text = text.replace("android {", 'android {\n    androidResources { noCompress += "task" }', 1)
    gradle_kts.write_text(text, encoding="utf-8")

gradle_groovy = Path(".ci_scaffold/android/app/build.gradle")
if gradle_groovy.exists():
    text = gradle_groovy.read_text(encoding="utf-8")
    text, count = re.subn(
        r"(?m)^([ \t]*)(?:minSdkVersion|minSdk)(?:\s*=\s*|\s+).+$",
        r"\1minSdkVersion 24",
        text,
        count=1,
    )
    if count != 1:
        raise RuntimeError("Could not set API 24 in generated Groovy Gradle file")
    if "noCompress 'task'" not in text:
        text = text.replace("android {", "android {\n    androidResources { noCompress 'task' }", 1)
    gradle_groovy.write_text(text, encoding="utf-8")

gradle_settings = Path(".ci_scaffold/android/settings.gradle")
if gradle_settings.exists():
    settings = gradle_settings.read_text(encoding="utf-8")
    settings = settings.replace('version "1.7.10"', 'version "1.9.24"')
    gradle_settings.write_text(settings, encoding="utf-8")

ios_plist = Path(".ci_scaffold/ios/Runner/Info.plist")
plist = ios_plist.read_text(encoding="utf-8")
usage = "\t<key>NSCameraUsageDescription</key>\n\t<string>La cámara se usa localmente para la vista previa, captura de fotos y seguimiento facial de los filtros de OmniStudio.</string>\n"
if "NSCameraUsageDescription" not in plist:
    plist = plist.replace("<dict>", "<dict>\n" + usage, 1)
ios_plist.write_text(plist, encoding="utf-8")

# MediaPipeTasksVision is distributed by Google as a static XCFramework. Keep
# CocoaPods' framework linkage static too, avoiding an invalid dynamic-to-static
# dependency graph in the generated Runner target.
ios_podfile = Path(".ci_scaffold/ios/Podfile")
if ios_podfile.exists():
    podfile = ios_podfile.read_text(encoding="utf-8")
    podfile = re.sub(r"(?m)^\s*use_frameworks!\s*$", "  use_frameworks! :linkage => :static", podfile)
    podfile = re.sub(r"(?m)^# platform :ios, '12\.0'$", "platform :ios, '12.0'", podfile)
    ios_podfile.write_text(podfile, encoding="utf-8")
