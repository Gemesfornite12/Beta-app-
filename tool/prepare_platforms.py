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
    text, app_id_count = re.subn(
        r"(?m)^([ \t]*applicationId\s*=\s*)[\"'][^\"']+[\"']",
        lambda match: match.group(1) + \"\" + 'com.omnistudio.omnistudioFlutterPrototype' + \"\",
        text,
        count=1,
    )
    if app_id_count != 1:
        raise RuntimeError("Could not set registered Flutter application ID in Kotlin Gradle file")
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
    text, app_id_count = re.subn(
        r"(?m)^([ \t]*applicationId\s+)[\"'][^\"']+[\"']",
        lambda match: match.group(1) + \"\" + 'com.omnistudio.omnistudioFlutterPrototype' + \"\",
        text,
        count=1,
    )
    if app_id_count != 1:
        raise RuntimeError("Could not set registered Flutter application ID in generated Groovy Gradle file")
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

# Use the Firebase iOS app identifier provided by Cristopher. Patch only the
# Runner app target; keep the generated RunnerTests bundle identifier separate.
ios_project = Path(".ci_scaffold/ios/Runner.xcodeproj/project.pbxproj")
project = ios_project.read_text(encoding="utf-8")
template_bundle = "PRODUCT_BUNDLE_IDENTIFIER = com.omnistudio.omnistudioFlutterPrototype;"
final_bundle = "PRODUCT_BUNDLE_IDENTIFIER = com.omnistudio.omnistudioF;"
if template_bundle not in project:
    raise RuntimeError("Expected generated Runner bundle identifier was not found")
project = project.replace(template_bundle, final_bundle)
ios_project.write_text(project, encoding="utf-8")

# MediaPipeTasksVision ships a statically linked XCFramework. Avoid making the
# generated Runner Pods target a dynamic framework target, which CocoaPods
# rejects when that static binary is in its transitive dependency graph.
ios_podfile = Path(".ci_scaffold/ios/Podfile")
if not ios_podfile.exists():
    # Flutter may omit this file from the temporary scaffold on some runners;
    # provide its standard podhelper-based setup so build-time generation does
    # not reintroduce dynamic linkage for MediaPipe's static XCFramework.
    podfile = """platform :ios, '12.0'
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
    podfile = re.sub(r"(?m)^[ \t]*use_frameworks!.*(?:\n|$)", "", podfile)
    podfile, platform_count = re.subn(
        r"(?m)^\s*#\s*platform\s*:ios,.*$", "platform :ios, '12.0'", podfile, count=1
    )
    if platform_count == 0 and "platform :ios" not in podfile:
        podfile = podfile.replace("target 'Runner' do", "platform :ios, '12.0'\n\ntarget 'Runner' do", 1)

ios_podfile.write_text(podfile, encoding="utf-8")
