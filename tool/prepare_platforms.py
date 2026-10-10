"""Prepare canonical Flutter Android/iOS scaffolds for this private prototype."""
from pathlib import Path
import json
import plistlib
import re
import shutil

ANDROID_APPLICATION_ID = "com.omnistudio.omnistudioFlutterPrototype"
IOS_BUNDLE_ID = "com.omnistudio.omnistudioF"
ANDROID_CONFIG = Path("config/firebase/google-services.json")
IOS_CONFIG = Path("config/firebase/GoogleService-Info.plist")


def add_to_gradle_plugin_block(text: str, line: str) -> str:
    if line in text:
        return text
    match = re.search(r"(?m)^plugins\s*\{", text)
    if not match:
        raise RuntimeError("Generated Gradle scaffold has no plugins block")
    return text[: match.end()] + "\n    " + line + text[match.end() :]


def validate_android_config() -> None:
    config = json.loads(ANDROID_CONFIG.read_text(encoding="utf-8"))
    if config.get("project_info", {}).get("project_id") != "omnistudio-caaf5":
        raise RuntimeError("The provided Android Firebase config does not match the registered project")
    matching_clients = [
        client for client in config.get("client", [])
        if client.get("client_info", {}).get("android_client_info", {}).get("package_name")
        == ANDROID_APPLICATION_ID
    ]
    if not matching_clients:
        raise RuntimeError("The provided Android Firebase config does not match the registered application ID")


# Keep the camera permission and MediaPipe asset requirements on regenerated Android scaffolds.
android_manifest = Path(".ci_scaffold/android/app/src/main/AndroidManifest.xml")
manifest = android_manifest.read_text(encoding="utf-8")
permission = '    <uses-permission android:name="android.permission.CAMERA" />\n'
if "android.permission.CAMERA" not in manifest:
    manifest = manifest.replace("<application", permission + "    <application", 1)
android_manifest.write_text(manifest, encoding="utf-8")

# MediaPipe Tasks requires API 24. Pin the actual app identifiers to the already registered apps.
for gradle_path in (
    Path(".ci_scaffold/android/app/build.gradle.kts"),
    Path(".ci_scaffold/android/app/build.gradle"),
):
    if not gradle_path.exists():
        continue
    text = gradle_path.read_text(encoding="utf-8")
    if gradle_path.suffix == ".kts":
        text, min_count = re.subn(
            r"(?m)^([ \t]*)(?:minSdk|minSdkVersion)\s*=\s*.+$",
            r"\1minSdk = 24",
            text,
            count=1,
        )
        text = re.sub(
            r'(?m)^(\s*namespace\s*=\s*)"[^"]+"',
            rf'\1"{ANDROID_APPLICATION_ID}"', text, count=1,
        )
        text = re.sub(
            r'(?m)^(\s*applicationId\s*=\s*)"[^"]+"',
            rf'\1"{ANDROID_APPLICATION_ID}"', text, count=1,
        )
        if 'noCompress += "task"' not in text:
            text = text.replace("android {", 'android {\n    androidResources { noCompress += "task" }', 1)
    else:
        text, min_count = re.subn(
            r"(?m)^([ \t]*)(?:minSdkVersion|minSdk)(?:\s*=\s*|\s+).+$",
            r"\1minSdkVersion 24",
            text,
            count=1,
        )
        text = re.sub(
            r'(?m)^(\s*namespace\s*(?:=\s*)?["\']?)[^"\'\s]+(["\']?)',
            rf'\g<1>{ANDROID_APPLICATION_ID}\2', text, count=1,
        )
        text = re.sub(
            r'(?m)^(\s*applicationId\s*(?:=\s*)?["\']?)[^"\'\s]+(["\']?)',
            rf'\g<1>{ANDROID_APPLICATION_ID}\2', text, count=1,
        )
        if "noCompress 'task'" not in text:
            text = text.replace("android {", "android {\n    androidResources { noCompress 'task' }", 1)
    if min_count != 1:
        raise RuntimeError("Could not set API 24 in generated Android Gradle file")

    if ANDROID_CONFIG.exists():
        validate_android_config()
        shutil.copy2(ANDROID_CONFIG, ".ci_scaffold/android/app/google-services.json")
        if gradle_path.suffix == ".kts":
            text = add_to_gradle_plugin_block(text, 'id("com.google.gms.google-services")')
        else:
            text = add_to_gradle_plugin_block(text, "id 'com.google.gms.google-services'")
    gradle_path.write_text(text, encoding="utf-8")

# Declare the Google Services plugin only when the user's registered Android client config is present.
if ANDROID_CONFIG.exists():
    settings = Path(".ci_scaffold/android/settings.gradle")
    if not settings.exists():
        settings = Path(".ci_scaffold/android/settings.gradle.kts")
    if settings.exists():
        settings_text = settings.read_text(encoding="utf-8")
        settings_text = settings_text.replace('version "1.7.10"', 'version "1.9.24"')
        google_services_plugin = (
            'id("com.google.gms.google-services") version "4.4.2" apply false'
            if settings.suffix == ".kts"
            else 'id "com.google.gms.google-services" version "4.4.2" apply false'
        )
        settings_text = add_to_gradle_plugin_block(settings_text, google_services_plugin)
        settings.write_text(settings_text, encoding="utf-8")

# Keep the local MainActivity package aligned with Android's registered application ID.
main_sources = Path(".ci_scaffold/android/app/src/main")
if main_sources.exists():
    for source in main_sources.rglob("*.kt"):
        text = source.read_text(encoding="utf-8")
        text = re.sub(r"(?m)^package\s+[^\s]+", f"package {ANDROID_APPLICATION_ID}", text, count=1)
        source.write_text(text, encoding="utf-8")
    for source in main_sources.rglob("*.java"):
        text = source.read_text(encoding="utf-8")
        text = re.sub(r"(?m)^package\s+[^\s;]+", f"package {ANDROID_APPLICATION_ID}", text, count=1)
        source.write_text(text, encoding="utf-8")

# Firebase Auth's current Apple SDK baseline is iOS 13; keep generated Runner/Pods aligned.
ios_info = Path(".ci_scaffold/ios/Runner/Info.plist")
plist_text = ios_info.read_text(encoding="utf-8")
usage = (
    "\t<key>NSCameraUsageDescription</key>\n"
    "\t<string>La cámara se usa localmente para la vista previa, captura de fotos y seguimiento facial de los filtros de OmniStudio.</string>\n"
)
photo_usage = (
    "\t<key>NSPhotoLibraryUsageDescription</key>\n"
    "\t<string>La galería se usa cuando eliges una imagen o video para adjuntarlo manualmente a un chat.</string>\n"
)
if "NSCameraUsageDescription" not in plist_text:
    plist_text = plist_text.replace("<dict>", "<dict>\n" + usage, 1)
if "NSPhotoLibraryUsageDescription" not in plist_text:
    plist_text = plist_text.replace("<dict>", "<dict>\n" + photo_usage, 1)

if IOS_CONFIG.exists():
    plist_data = plistlib.loads(IOS_CONFIG.read_bytes())
    if plist_data.get("BUNDLE_ID") != IOS_BUNDLE_ID:
        raise RuntimeError("The provided iOS Firebase config does not match the registered bundle ID")
    if plist_data.get("PROJECT_ID") != "omnistudio-caaf5":
        raise RuntimeError("The provided iOS Firebase config does not match the registered project")
    reversed_client_id = plist_data.get("REVERSED_CLIENT_ID")
    if not reversed_client_id:
        raise RuntimeError("The provided iOS Firebase config has no reversed OAuth client ID")
    shutil.copy2(IOS_CONFIG, ".ci_scaffold/ios/Runner/GoogleService-Info.plist")
    if "<key>CFBundleURLTypes</key>" not in plist_text:
        url_types = (
            "\t<key>CFBundleURLTypes</key>\n"
            "\t<array>\n\t\t<dict>\n"
            "\t\t\t<key>CFBundleTypeRole</key>\n\t\t\t<string>Editor</string>\n"
            "\t\t\t<key>CFBundleURLSchemes</key>\n\t\t\t<array>\n"
            f"\t\t\t\t<string>{reversed_client_id}</string>\n"
            "\t\t\t</array>\n\t\t</dict>\n\t</array>\n"
        )
        plist_text = plist_text.replace("<dict>", "<dict>\n" + url_types, 1)
ios_info.write_text(plist_text, encoding="utf-8")

# Make the registered iOS identifier survive Flutter's default generated Runner project.
pbxproj = Path(".ci_scaffold/ios/Runner.xcodeproj/project.pbxproj")
if pbxproj.exists():
    project = pbxproj.read_text(encoding="utf-8")
    project, bundle_count = re.subn(
        r"(?m)(PRODUCT_BUNDLE_IDENTIFIER\s*=\s*)([^;]+)(;)",
        lambda match: match.group(1)
        + IOS_BUNDLE_ID
        + (".RunnerTests" if match.group(2).strip().endswith("RunnerTests") else "")
        + match.group(3),
        project,
    )
    if bundle_count == 0:
        raise RuntimeError("Could not set the registered iOS bundle ID in the generated Xcode project")
    project = re.sub(
        r"(?m)(IPHONEOS_DEPLOYMENT_TARGET\s*=\s*)12\.0(\s*;)", r"\g<1>13.0\2", project
    )
    pbxproj.write_text(project, encoding="utf-8")

# CocoaPods must use static linkage for MediaPipe's static Tasks Vision XCFramework.
ios_podfile = Path(".ci_scaffold/ios/Podfile")
if not ios_podfile.exists():
    podfile = """platform :ios, '13.0'
use_frameworks! :linkage => :static
ENV['COCOAPODS_DISABLE_STATS'] = 'true'

project 'Runner', {
  'Debug' => :debug,
  'Profile' => :release,
  'Release' => :release,
}

def flutter_root
  generated_xcode_build_settings_path = File.expand_path(File.join('..', 'Flutter', 'Generated.xcconfig'), __FILE__)
  unless File.exist?(generated_xcode_build_settings_path)
    raise "#{generated_xcode_build_settings_path} must exist. Run flutter pub get first."
  end
  File.foreach(generated_xcode_build_settings_path) do |line|
    matches = line.match(/FLUTTER_ROOT\\=(.*)/)
    return matches[1].strip if matches
  end
  raise "FLUTTER_ROOT not found in #{generated_xcode_build_settings_path}."
end

require File.expand_path(File.join('packages', 'flutter_tools', 'bin', 'podhelper'), flutter_root)
flutter_ios_podfile_setup

target 'Runner' do
  flutter_install_all_ios_pods File.dirname(File.realpath(__FILE__))
  target 'RunnerTests' do
    inherit! :search_paths
  end
end

post_install do |installer|
  installer.pods_project.targets.each do |target|
    flutter_additional_ios_build_settings(target)
  end
end
"""
else:
    podfile = ios_podfile.read_text(encoding="utf-8")
    # Keep Firebase and MediaPipe as static frameworks. Static framework linkage
    # gives the Firebase Swift pods module maps without globally modularizing
    # headers, which conflicts with gRPC-Core's podspec/module map.
    podfile = re.sub(r"(?m)^[ \t]*use_frameworks!.*(?:\n|$)", "", podfile)
    podfile, platform_count = re.subn(
        r"(?m)^\s*#\s*platform\s*:ios,.*$", "platform :ios, '13.0'", podfile, count=1
    )
    if platform_count == 0 and "platform :ios" not in podfile:
        podfile = podfile.replace("target 'Runner' do", "platform :ios, '13.0'\n\ntarget 'Runner' do", 1)
    elif "platform :ios, '13.0'" not in podfile:
        podfile = re.sub(r"(?m)^platform :ios,.*$", "platform :ios, '13.0'", podfile, count=1)
    podfile = podfile.replace(
        "platform :ios, '13.0'",
        "platform :ios, '13.0'\nuse_frameworks! :linkage => :static",
        1,
    )
ios_podfile.write_text(podfile, encoding="utf-8")
