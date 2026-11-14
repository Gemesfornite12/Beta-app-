"""Prepare canonical Flutter Android/iOS scaffolds for this private prototype."""
from pathlib import Path
import json
import os
import plistlib
import re
import shutil

ANDROID_APPLICATION_ID = "com.omnistudio.omnistudioFlutterPrototype"
IOS_BUNDLE_ID = "com.omnistudio.omnistudioFlutterPrototype"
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


def write_android_firebase_options() -> None:
    """Generate explicit Android FirebaseOptions from the registered client config."""
    config = json.loads(ANDROID_CONFIG.read_text(encoding="utf-8"))
    if config.get("project_info", {}).get("project_id") != "omnistudio-caaf5":
        raise RuntimeError("The provided Android Firebase config does not match the registered project")
    client = next(
        (
            item for item in config.get("client", [])
            if item.get("client_info", {}).get("android_client_info", {}).get("package_name")
            == ANDROID_APPLICATION_ID
        ),
        None,
    )
    if client is None:
        raise RuntimeError("The provided Android Firebase config does not match the registered application ID")
    project = config["project_info"]
    client_info = client["client_info"]
    api_keys = client.get("api_key", [])
    api_key = next((item.get("current_key") for item in api_keys if item.get("current_key")), None)
    required = {
        "apiKey": api_key,
        "appId": client_info.get("mobilesdk_app_id"),
        "messagingSenderId": project.get("project_number"),
        "projectId": project.get("project_id"),
    }
    if not all(required.values()):
        raise RuntimeError("The Android Firebase client config is missing required FirebaseOptions")
    storage_bucket = project.get("storage_bucket")
    options = ",\n".join(
        f"      {key}: {json.dumps(value, ensure_ascii=False)}" for key, value in required.items()
    )
    if storage_bucket:
        options += f",\n      storageBucket: {json.dumps(storage_bucket, ensure_ascii=False)}"
    output = (
        "// Generated from config/firebase/google-services.json by tool/prepare_platforms.py.\n"
        "// Contains public client configuration only; never place server credentials here.\n"
        "import 'package:firebase_core/firebase_core.dart';\n\n"
        "class AndroidFirebaseOptions {\n"
        "  static const current = FirebaseOptions(\n"
        f"{options},\n"
        "  );\n"
        "}\n"
    )
    Path("lib/firebase_options.dart").write_text(output, encoding="utf-8")


def add_stable_test_debug_signing(text: str, kotlin_dsl: bool) -> str:
    """Override debug signing with the private CI test key when supplied."""
    if not os.environ.get("FLUTTER_TEST_KEYSTORE_PATH"):
        return text
    if re.search(r"(?m)^\s*signingConfigs\s*\{", text):
        raise RuntimeError("Unexpected generated signingConfigs block; refusing duplicate signing setup")
    match = re.search(r"(?m)^([ \t]*)buildTypes\s*\{", text)
    if not match:
        raise RuntimeError("Could not find Android buildTypes for test signing")
    indent = match.group(1)
    inner = indent + "    "
    if kotlin_dsl:
        block = (
            f"{indent}signingConfigs {{\n"
            f"{inner}getByName(\"debug\") {{\n"
            f"{inner}    storeFile = file(System.getenv(\"FLUTTER_TEST_KEYSTORE_PATH\"))\n"
            f"{inner}    storePassword = System.getenv(\"FLUTTER_TEST_KEYSTORE_PASSWORD\")\n"
            f"{inner}    keyAlias = System.getenv(\"FLUTTER_TEST_KEY_ALIAS\")\n"
            f"{inner}    keyPassword = System.getenv(\"FLUTTER_TEST_KEYSTORE_PASSWORD\")\n"
            f"{inner}    storeType = \"PKCS12\"\n"
            f"{inner}}}\n"
            f"{indent}}}\n\n"
        )
    else:
        block = (
            f"{indent}signingConfigs {{\n"
            f"{inner}debug {{\n"
            f"{inner}    storeFile file(System.getenv(\"FLUTTER_TEST_KEYSTORE_PATH\"))\n"
            f"{inner}    storePassword System.getenv(\"FLUTTER_TEST_KEYSTORE_PASSWORD\")\n"
            f"{inner}    keyAlias System.getenv(\"FLUTTER_TEST_KEY_ALIAS\")\n"
            f"{inner}    keyPassword System.getenv(\"FLUTTER_TEST_KEYSTORE_PASSWORD\")\n"
            f"{inner}    storeType \"PKCS12\"\n"
            f"{inner}}}\n"
            f"{indent}}}\n\n"
        )
    return text[:match.start()] + block + text[match.start():]


def ensure_ios_firebase_resource(project: str) -> str:
    """Add GoogleService-Info.plist to Runner's Xcode resources phase."""
    build_file_id = "A11CE0000000000000000001"
    file_ref_id = "A11CE0000000000000000002"
    if "GoogleService-Info.plist" in project:
        if file_ref_id in project and build_file_id in project:
            return project
        if "GoogleService-Info.plist in Resources" in project:
            return project
        raise RuntimeError("GoogleService-Info.plist exists in the Xcode project but is not explicitly in Runner resources")

    project = project.replace(
        "/* Begin PBXBuildFile section */",
        "/* Begin PBXBuildFile section */\n\t\t" + build_file_id + " /* GoogleService-Info.plist in Resources */ = {isa = PBXBuildFile; fileRef = " + file_ref_id + " /* GoogleService-Info.plist */; };",
        1,
    )
    project = project.replace(
        "/* Begin PBXFileReference section */",
        "/* Begin PBXFileReference section */\n\t\t" + file_ref_id + ' /* GoogleService-Info.plist */ = {isa = PBXFileReference; lastKnownFileType = text.plist.xml; path = "GoogleService-Info.plist"; sourceTree = "<group>"; };',
        1,
    )
    runner_group = re.compile(r"(/\* Runner \*/ = \{\s*isa = PBXGroup;\s*children = \()(.*?)(\);)", re.S)
    project, group_count = runner_group.subn(
        lambda m: m.group(1) + m.group(2) + "\n\t\t\t\t" + file_ref_id + " /* GoogleService-Info.plist */," + m.group(3),
        project, count=1,
    )
    if group_count != 1:
        raise RuntimeError("Could not add GoogleService-Info.plist to the Runner Xcode group")
    resources_phase = re.compile(r"(/\* Resources \*/ = \{\s*isa = PBXResourcesBuildPhase;\s*buildActionMask = [^;]+;\s*files = \()(.*?)(\);)", re.S)
    project, phase_count = resources_phase.subn(
        lambda m: m.group(1) + m.group(2) + "\n\t\t\t\t" + build_file_id + " /* GoogleService-Info.plist in Resources */," + m.group(3),
        project, count=1,
    )
    if phase_count != 1:
        raise RuntimeError("Could not add GoogleService-Info.plist to Runner's resources build phase")
    return project


def ensure_modular_headers(podfile: str) -> str:
    """Enable CocoaPods modular headers without enabling dynamic frameworks."""
    podfile = re.sub(r"(?m)^[ \t]*use_modular_headers!.*(?:\n|$)", "", podfile)
    platform_line = re.search(r"(?m)^platform :ios,.*$", podfile)
    if platform_line:
        return podfile[:platform_line.end()] + "\nuse_modular_headers!" + podfile[platform_line.end():]
    return "use_modular_headers!\n" + podfile


# FlutterFire uses these explicit Android options to initialize even when the
# generated Google Services resource lookup is unavailable at runtime. The
# Google Services plugin remains configured for native Google Sign-In resources.
if ANDROID_CONFIG.exists():
    validate_android_config()
    write_android_firebase_options()

# Keep the camera permission and MediaPipe asset requirements on regenerated Android scaffolds.
android_manifest = Path(".ci_scaffold/android/app/src/main/AndroidManifest.xml")
manifest = android_manifest.read_text(encoding="utf-8")
permission = '    <uses-permission android:name="android.permission.CAMERA" />\n'
if "android.permission.CAMERA" not in manifest:
    manifest = manifest.replace("<application", permission + "    <application", 1)
notification_permission = '    <uses-permission android:name="android.permission.POST_NOTIFICATIONS" />\n'
if "android.permission.POST_NOTIFICATIONS" not in manifest:
    manifest = manifest.replace(permission, permission + notification_permission, 1)
background_location_permission = '    <uses-permission android:name="android.permission.ACCESS_BACKGROUND_LOCATION" />\n'
foreground_service_permission = '    <uses-permission android:name="android.permission.FOREGROUND_SERVICE" />\n'
foreground_location_permission = '    <uses-permission android:name="android.permission.FOREGROUND_SERVICE_LOCATION" />\n'
for extra_permission in (background_location_permission, foreground_service_permission, foreground_location_permission):
    if extra_permission.strip() not in manifest:
        manifest = manifest.replace("<application", extra_permission + "    <application", 1)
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
            r'(?m)^(\s*namespace\s*(?:=\s*)?)["\']?[^"\'\s]+["\']?',
            rf'\g<1>"{ANDROID_APPLICATION_ID}"', text, count=1,
        )
        text = re.sub(
            r'(?m)^(\s*applicationId\s*(?:=\s*)?)["\']?[^"\'\s]+["\']?',
            rf'\g<1>"{ANDROID_APPLICATION_ID}"', text, count=1,
        )
        if "noCompress 'task'" not in text:
            text = text.replace("android {", "android {\n    androidResources { noCompress 'task' }", 1)
    if min_count != 1:
        raise RuntimeError("Could not set API 24 in generated Android Gradle file")

    # Firebase/MediaPipe plugins require Android NDK 26.1.10909125.
    gradle_lines = text.splitlines()
    ndk_line = next((i for i, line in enumerate(gradle_lines) if line.strip().startswith("ndkVersion")), None)
    ndk_value = 'ndkVersion = "26.1.10909125"' if gradle_path.suffix == ".kts" else 'ndkVersion "26.1.10909125"'
    if ndk_line is None:
        android_line = next((i for i, line in enumerate(gradle_lines) if line.strip() == "android {"), None)
        if android_line is None:
            raise RuntimeError("Could not find Android block to set NDK version")
        gradle_lines.insert(android_line + 1, "    " + ndk_value)
    else:
        indent = gradle_lines[ndk_line][:len(gradle_lines[ndk_line]) - len(gradle_lines[ndk_line].lstrip())]
        gradle_lines[ndk_line] = indent + ndk_value
    text = chr(10).join(gradle_lines) + chr(10)

    # flutter_local_notifications requires core library desugaring and its dependency.
    if gradle_path.suffix == ".kts":
        enabled_line = "        isCoreLibraryDesugaringEnabled = true"
        dependency_line = '    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.0.4")'
    else:
        enabled_line = "        coreLibraryDesugaringEnabled true"
        dependency_line = "    coreLibraryDesugaring 'com.android.tools:desugar_jdk_libs:2.0.4'"

    if "isCoreLibraryDesugaringEnabled" not in text and "coreLibraryDesugaringEnabled true" not in text:
        if "compileOptions {" not in text:
            raise RuntimeError("Could not find Android compileOptions block for desugaring")
        text = text.replace("compileOptions {", "compileOptions {" + chr(10) + enabled_line, 1)

    if "desugar_jdk_libs" not in text:
        if "dependencies {" in text:
            text = text.replace("dependencies {", "dependencies {" + chr(10) + dependency_line, 1)
        else:
            text += chr(10) + "dependencies {" + chr(10) + dependency_line + chr(10) + "}" + chr(10)

    if ANDROID_CONFIG.exists():
        validate_android_config()
        shutil.copy2(ANDROID_CONFIG, ".ci_scaffold/android/app/google-services.json")
        if gradle_path.suffix == ".kts":
            text = add_to_gradle_plugin_block(text, 'id("com.google.gms.google-services")')
        else:
            text = add_to_gradle_plugin_block(text, "id 'com.google.gms.google-services'")
    text = add_stable_test_debug_signing(text, kotlin_dsl=gradle_path.suffix == ".kts")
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

        # Align generated Android Gradle Plugin/Kotlin versions with Gradle 8.7 and SDK 35.
        settings_text = re.sub(
            r"(com[.]android[.]application['\"]?[ ]+version[ ]+['\"])[^'\"]+",
            lambda match: match.group(1) + "8.6.1",
            settings_text,
        )
        settings_text = re.sub(
            r"(org[.]jetbrains[.]kotlin[.]android['\"]?[ ]+version[ ]+['\"])[^'\"]+",
            lambda match: match.group(1) + "1.9.24",
            settings_text,
        )
        settings.write_text(settings_text, encoding="utf-8")

    wrapper = Path(".ci_scaffold/android/gradle/wrapper/gradle-wrapper.properties")
    if wrapper.exists():
        wrapper_text = wrapper.read_text(encoding="utf-8")
        wrapper_text, wrapper_count = re.subn(
            r"^(distributionUrl=.*gradle-)[0-9.]+(-(all|bin)[.]zip)$",
            lambda match: match.group(1) + "8.7" + match.group(2),
            wrapper_text,
            flags=re.MULTILINE,
        )
        if wrapper_count != 1:
            raise RuntimeError("Could not set the Android Gradle wrapper to 8.7")
        wrapper.write_text(wrapper_text, encoding="utf-8")

    app_gradle = Path(".ci_scaffold/android/app/build.gradle")
    app_gradle_kts = Path(".ci_scaffold/android/app/build.gradle.kts")
    target_gradle = app_gradle_kts if app_gradle_kts.exists() else app_gradle
    if target_gradle.exists():
        app_text = target_gradle.read_text(encoding="utf-8")
        app_text, sdk_count = re.subn(
            r"^([ ]*compileSdk(Version)?[ ]*(=[ ]*)?)flutter[.]compileSdkVersion$",
            lambda match: match.group(1) + "35",
            app_text,
            count=1,
            flags=re.MULTILINE,
        )
        if sdk_count != 1:
            raise RuntimeError("Could not set Android compileSdk to 35")
        target_gradle.write_text(app_text, encoding="utf-8")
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
    plist_values = plistlib.loads(plist_text.encode("utf-8"))
    plist_values["NSLocationWhenInUseUsageDescription"] = "OmniStudio usa tu ubicación para mostrar dónde estás y calcular las rutas que solicites."
    plist_values["NSLocationAlwaysAndWhenInUseUsageDescription"] = "Durante una navegación que actives, OmniStudio usa tu ubicación en segundo plano para avisarte de las próximas maniobras, incluso con la pantalla apagada."
    background_modes = set(plist_values.get("UIBackgroundModes", []))
    background_modes.add("location")
    background_modes.add("remote-notification")
    plist_values["UIBackgroundModes"] = sorted(background_modes)
    url_types = plist_values.setdefault("CFBundleURLTypes", [])
    if not any(reversed_client_id in entry.get("CFBundleURLSchemes", []) for entry in url_types):
        url_types.append({"CFBundleTypeRole": "Editor", "CFBundleURLSchemes": [reversed_client_id]})
    plist_text = plistlib.dumps(plist_values, fmt=plistlib.FMT_XML, sort_keys=False).decode("utf-8")
ios_info.write_text(plist_text, encoding="utf-8")

# Make the registered iOS identifier survive Flutter's default generated Runner project.
pbxproj = Path(".ci_scaffold/ios/Runner.xcodeproj/project.pbxproj")
if pbxproj.exists():
    project = pbxproj.read_text(encoding="utf-8")
    if IOS_CONFIG.exists():
        project = ensure_ios_firebase_resource(project)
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
    if ['gRPC-Core', 'gRPC-C++'].include?(target.name)
      target.build_configurations.each do |config|
        config.build_settings['DEFINES_MODULE'] = 'NO'
        config.build_settings['CLANG_ALLOW_NON_MODULAR_INCLUDES_IN_FRAMEWORK_MODULES'] = 'YES'
      end
    end
  end
end
"""
else:
    podfile = ios_podfile.read_text(encoding="utf-8")
    podfile = re.sub(r"(?m)^[ \t]*use_frameworks!.*(?:\n|$)", "", podfile)
    podfile, platform_count = re.subn(
        r"(?m)^\s*#\s*platform\s*:ios,.*$", "platform :ios, '13.0'", podfile, count=1
    )
    if platform_count == 0 and "platform :ios" not in podfile:
        podfile = podfile.replace("target 'Runner' do", "platform :ios, '13.0'\n\ntarget 'Runner' do", 1)
    elif "platform :ios, '13.0'" not in podfile:
        podfile = re.sub(r"(?m)^platform :ios,.*$", "platform :ios, '13.0'", podfile, count=1)
# Flutter 3.24.0's Firebase FlutterFire plugins allow Firebase iOS SDK 11.x.
# Pin the Firebase facade and its transitive core pod to the 11.2.0 generation;
# CocoaPods otherwise floats FirebaseCoreInternal to 11.15.0, whose `sending`
# and access-level imports are rejected by the macos-14 Xcode 16.2 compiler.
runner_target = "target 'Runner' do"
if runner_target not in podfile:
    raise RuntimeError("Generated Podfile has no Runner target for Firebase SDK pins")
missing_firebase_pins = []
for pod_name in ("Firebase/CoreOnly", "Firebase/Auth", "FirebaseCoreInternal"):
    declaration = f"  pod '{pod_name}', '11.2.0'"
    if declaration not in podfile:
        missing_firebase_pins.append(declaration)
if missing_firebase_pins:
    podfile = podfile.replace(
        runner_target,
        runner_target + "\n" + "\n".join(missing_firebase_pins),
        1,
    )
# Keep explicit modular gRPC pods so CocoaPods emits their module maps; the
# post_install hook copies them to the private-header location expected by Xcode.
grpc_pod_declarations = [
    "  pod 'gRPC-Core', :modular_headers => true",
    "  pod 'gRPC-C++', :modular_headers => true",
]
missing_grpc_declarations = [line for line in grpc_pod_declarations if line not in podfile]
if missing_grpc_declarations:
    podfile = podfile.replace(
        runner_target,
        runner_target + "\n" + "\n".join(missing_grpc_declarations),
        1,
    )
# CocoaPods may omit the private gRPC module-map aliases required by Xcode even
# though it generated the maps under Target Support Files. Copy both maps after
# pod installation, and keep framework linkage static for Firebase/MediaPipe.
post_install_marker = "    flutter_additional_ios_build_settings(target)"
grpc_post_install = """    if ['gRPC-Core', 'gRPC-C++'].include?(target.name)
      module_map = target.name == 'gRPC-Core' ? 'gRPC-Core.modulemap' : 'gRPC-C++.modulemap'
      module_map_source = File.join(installer.sandbox.root, 'Target Support Files', target.name, module_map)
      module_map_destination = File.join(installer.sandbox.root, 'Headers', 'Private', 'grpc', module_map)
      raise \"Missing generated gRPC module map: #{module_map_source}\" unless File.file?(module_map_source)
      FileUtils.mkdir_p(File.dirname(module_map_destination))
      FileUtils.cp(module_map_source, module_map_destination)
    end"""
if post_install_marker in podfile and grpc_post_install not in podfile:
    podfile = podfile.replace(post_install_marker, post_install_marker + "\n" + grpc_post_install, 1)
if "require 'fileutils'" not in podfile:
    podfile = "require 'fileutils'\n" + podfile
podfile = ensure_modular_headers(podfile)
# use_frameworks! is required here with STATIC linkage so Firebase's Firestore
# internal pod is available at link time without embedding dynamic frameworks.
static_frameworks = "use_frameworks! :linkage => :static"
podfile = re.sub(r"(?m)^[ \t]*use_frameworks!.*(?:\n|$)", "", podfile)
platform_line = re.search(r"(?m)^platform :ios,.*$", podfile)
if platform_line:
    podfile = podfile[:platform_line.end()] + "\n" + static_frameworks + podfile[platform_line.end():]
else:
    podfile = static_frameworks + "\n" + podfile
ios_podfile.write_text(podfile, encoding="utf-8")
,
            r'\\1ndkVersion = "26.1.10909125"',
            text,
            count=1,
        )
        if ndk_count == 0:
            text = text.replace("android {", 'android {\\n    ndkVersion = "26.1.10909125"', 1)
    else:
        text, ndk_count = re.subn(
            r'(?m)^(\\s*)ndkVersion(?:\\s*=\\s*|\\s+).*
    if ANDROID_CONFIG.exists():
        validate_android_config()
        shutil.copy2(ANDROID_CONFIG, ".ci_scaffold/android/app/google-services.json")
        if gradle_path.suffix == ".kts":
            text = add_to_gradle_plugin_block(text, 'id("com.google.gms.google-services")')
        else:
            text = add_to_gradle_plugin_block(text, "id 'com.google.gms.google-services'")
    text = add_stable_test_debug_signing(text, kotlin_dsl=gradle_path.suffix == ".kts")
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

        # Align generated Android Gradle Plugin/Kotlin versions with Gradle 8.7 and SDK 35.
        settings_text = re.sub(
            r"(com[.]android[.]application['\"]?[ ]+version[ ]+['\"])[^'\"]+",
            lambda match: match.group(1) + "8.6.1",
            settings_text,
        )
        settings_text = re.sub(
            r"(org[.]jetbrains[.]kotlin[.]android['\"]?[ ]+version[ ]+['\"])[^'\"]+",
            lambda match: match.group(1) + "1.9.24",
            settings_text,
        )
        settings.write_text(settings_text, encoding="utf-8")

    wrapper = Path(".ci_scaffold/android/gradle/wrapper/gradle-wrapper.properties")
    if wrapper.exists():
        wrapper_text = wrapper.read_text(encoding="utf-8")
        wrapper_text, wrapper_count = re.subn(
            r"^(distributionUrl=.*gradle-)[0-9.]+(-(all|bin)[.]zip)$",
            lambda match: match.group(1) + "8.7" + match.group(2),
            wrapper_text,
            flags=re.MULTILINE,
        )
        if wrapper_count != 1:
            raise RuntimeError("Could not set the Android Gradle wrapper to 8.7")
        wrapper.write_text(wrapper_text, encoding="utf-8")

    app_gradle = Path(".ci_scaffold/android/app/build.gradle")
    app_gradle_kts = Path(".ci_scaffold/android/app/build.gradle.kts")
    target_gradle = app_gradle_kts if app_gradle_kts.exists() else app_gradle
    if target_gradle.exists():
        app_text = target_gradle.read_text(encoding="utf-8")
        app_text, sdk_count = re.subn(
            r"^([ ]*compileSdk(Version)?[ ]*(=[ ]*)?)flutter[.]compileSdkVersion$",
            lambda match: match.group(1) + "35",
            app_text,
            count=1,
            flags=re.MULTILINE,
        )
        if sdk_count != 1:
            raise RuntimeError("Could not set Android compileSdk to 35")
        target_gradle.write_text(app_text, encoding="utf-8")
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
    plist_values = plistlib.loads(plist_text.encode("utf-8"))
    plist_values["NSLocationWhenInUseUsageDescription"] = "OmniStudio usa tu ubicación para mostrar dónde estás y calcular las rutas que solicites."
    plist_values["NSLocationAlwaysAndWhenInUseUsageDescription"] = "Durante una navegación que actives, OmniStudio usa tu ubicación en segundo plano para avisarte de las próximas maniobras, incluso con la pantalla apagada."
    background_modes = set(plist_values.get("UIBackgroundModes", []))
    background_modes.add("location")
    background_modes.add("remote-notification")
    plist_values["UIBackgroundModes"] = sorted(background_modes)
    url_types = plist_values.setdefault("CFBundleURLTypes", [])
    if not any(reversed_client_id in entry.get("CFBundleURLSchemes", []) for entry in url_types):
        url_types.append({"CFBundleTypeRole": "Editor", "CFBundleURLSchemes": [reversed_client_id]})
    plist_text = plistlib.dumps(plist_values, fmt=plistlib.FMT_XML, sort_keys=False).decode("utf-8")
ios_info.write_text(plist_text, encoding="utf-8")

# Make the registered iOS identifier survive Flutter's default generated Runner project.
pbxproj = Path(".ci_scaffold/ios/Runner.xcodeproj/project.pbxproj")
if pbxproj.exists():
    project = pbxproj.read_text(encoding="utf-8")
    if IOS_CONFIG.exists():
        project = ensure_ios_firebase_resource(project)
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
    if ['gRPC-Core', 'gRPC-C++'].include?(target.name)
      target.build_configurations.each do |config|
        config.build_settings['DEFINES_MODULE'] = 'NO'
        config.build_settings['CLANG_ALLOW_NON_MODULAR_INCLUDES_IN_FRAMEWORK_MODULES'] = 'YES'
      end
    end
  end
end
"""
else:
    podfile = ios_podfile.read_text(encoding="utf-8")
    podfile = re.sub(r"(?m)^[ \t]*use_frameworks!.*(?:\n|$)", "", podfile)
    podfile, platform_count = re.subn(
        r"(?m)^\s*#\s*platform\s*:ios,.*$", "platform :ios, '13.0'", podfile, count=1
    )
    if platform_count == 0 and "platform :ios" not in podfile:
        podfile = podfile.replace("target 'Runner' do", "platform :ios, '13.0'\n\ntarget 'Runner' do", 1)
    elif "platform :ios, '13.0'" not in podfile:
        podfile = re.sub(r"(?m)^platform :ios,.*$", "platform :ios, '13.0'", podfile, count=1)
# Flutter 3.24.0's Firebase FlutterFire plugins allow Firebase iOS SDK 11.x.
# Pin the Firebase facade and its transitive core pod to the 11.2.0 generation;
# CocoaPods otherwise floats FirebaseCoreInternal to 11.15.0, whose `sending`
# and access-level imports are rejected by the macos-14 Xcode 16.2 compiler.
runner_target = "target 'Runner' do"
if runner_target not in podfile:
    raise RuntimeError("Generated Podfile has no Runner target for Firebase SDK pins")
missing_firebase_pins = []
for pod_name in ("Firebase/CoreOnly", "Firebase/Auth", "FirebaseCoreInternal"):
    declaration = f"  pod '{pod_name}', '11.2.0'"
    if declaration not in podfile:
        missing_firebase_pins.append(declaration)
if missing_firebase_pins:
    podfile = podfile.replace(
        runner_target,
        runner_target + "\n" + "\n".join(missing_firebase_pins),
        1,
    )
# Keep explicit modular gRPC pods so CocoaPods emits their module maps; the
# post_install hook copies them to the private-header location expected by Xcode.
grpc_pod_declarations = [
    "  pod 'gRPC-Core', :modular_headers => true",
    "  pod 'gRPC-C++', :modular_headers => true",
]
missing_grpc_declarations = [line for line in grpc_pod_declarations if line not in podfile]
if missing_grpc_declarations:
    podfile = podfile.replace(
        runner_target,
        runner_target + "\n" + "\n".join(missing_grpc_declarations),
        1,
    )
# CocoaPods may omit the private gRPC module-map aliases required by Xcode even
# though it generated the maps under Target Support Files. Copy both maps after
# pod installation, and keep framework linkage static for Firebase/MediaPipe.
post_install_marker = "    flutter_additional_ios_build_settings(target)"
grpc_post_install = """    if ['gRPC-Core', 'gRPC-C++'].include?(target.name)
      module_map = target.name == 'gRPC-Core' ? 'gRPC-Core.modulemap' : 'gRPC-C++.modulemap'
      module_map_source = File.join(installer.sandbox.root, 'Target Support Files', target.name, module_map)
      module_map_destination = File.join(installer.sandbox.root, 'Headers', 'Private', 'grpc', module_map)
      raise \"Missing generated gRPC module map: #{module_map_source}\" unless File.file?(module_map_source)
      FileUtils.mkdir_p(File.dirname(module_map_destination))
      FileUtils.cp(module_map_source, module_map_destination)
    end"""
if post_install_marker in podfile and grpc_post_install not in podfile:
    podfile = podfile.replace(post_install_marker, post_install_marker + "\n" + grpc_post_install, 1)
if "require 'fileutils'" not in podfile:
    podfile = "require 'fileutils'\n" + podfile
podfile = ensure_modular_headers(podfile)
# use_frameworks! is required here with STATIC linkage so Firebase's Firestore
# internal pod is available at link time without embedding dynamic frameworks.
static_frameworks = "use_frameworks! :linkage => :static"
podfile = re.sub(r"(?m)^[ \t]*use_frameworks!.*(?:\n|$)", "", podfile)
platform_line = re.search(r"(?m)^platform :ios,.*$", podfile)
if platform_line:
    podfile = podfile[:platform_line.end()] + "\n" + static_frameworks + podfile[platform_line.end():]
else:
    podfile = static_frameworks + "\n" + podfile
ios_podfile.write_text(podfile, encoding="utf-8")
,
            r'\\1ndkVersion "26.1.10909125"',
            text,
            count=1,
        )
        if ndk_count == 0:
            text = text.replace("android {", 'android {\\n    ndkVersion "26.1.10909125"', 1)

    # flutter_local_notifications requires core library desugaring and its dependency.
    if gradle_path.suffix == ".kts":
        if "isCoreLibraryDesugaringEnabled" not in text:
            if "compileOptions {" not in text:
                raise RuntimeError("Could not find Android compileOptions block for desugaring")
            text = text.replace("compileOptions {", "compileOptions {\\n        isCoreLibraryDesugaringEnabled = true", 1)
        dependency = '    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.0.4")'
        if "coreLibraryDesugaring(" not in text:
            if "dependencies {" in text:
                text = text.replace("dependencies {", "dependencies {\\n" + dependency, 1)
            else:
                text += "\\n\\ndependencies {\\n" + dependency + "\\n}\\n"
    else:
        if "coreLibraryDesugaringEnabled true" not in text:
            if "compileOptions {" not in text:
                raise RuntimeError("Could not find Android compileOptions block for desugaring")
            text = text.replace("compileOptions {", "compileOptions {\\n        coreLibraryDesugaringEnabled true", 1)
        dependency = "    coreLibraryDesugaring 'com.android.tools:desugar_jdk_libs:2.0.4'"
        if "coreLibraryDesugaring " not in text:
            if "dependencies {" in text:
                text = text.replace("dependencies {", "dependencies {\\n" + dependency, 1)
            else:
                text += "\\n\\ndependencies {\\n" + dependency + "\\n}\\n"

    if ANDROID_CONFIG.exists():
        validate_android_config()
        shutil.copy2(ANDROID_CONFIG, ".ci_scaffold/android/app/google-services.json")
        if gradle_path.suffix == ".kts":
            text = add_to_gradle_plugin_block(text, 'id("com.google.gms.google-services")')
        else:
            text = add_to_gradle_plugin_block(text, "id 'com.google.gms.google-services'")
    text = add_stable_test_debug_signing(text, kotlin_dsl=gradle_path.suffix == ".kts")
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

        # Align generated Android Gradle Plugin/Kotlin versions with Gradle 8.7 and SDK 35.
        settings_text = re.sub(
            r"(com[.]android[.]application['\"]?[ ]+version[ ]+['\"])[^'\"]+",
            lambda match: match.group(1) + "8.6.1",
            settings_text,
        )
        settings_text = re.sub(
            r"(org[.]jetbrains[.]kotlin[.]android['\"]?[ ]+version[ ]+['\"])[^'\"]+",
            lambda match: match.group(1) + "1.9.24",
            settings_text,
        )
        settings.write_text(settings_text, encoding="utf-8")

    wrapper = Path(".ci_scaffold/android/gradle/wrapper/gradle-wrapper.properties")
    if wrapper.exists():
        wrapper_text = wrapper.read_text(encoding="utf-8")
        wrapper_text, wrapper_count = re.subn(
            r"^(distributionUrl=.*gradle-)[0-9.]+(-(all|bin)[.]zip)$",
            lambda match: match.group(1) + "8.7" + match.group(2),
            wrapper_text,
            flags=re.MULTILINE,
        )
        if wrapper_count != 1:
            raise RuntimeError("Could not set the Android Gradle wrapper to 8.7")
        wrapper.write_text(wrapper_text, encoding="utf-8")

    app_gradle = Path(".ci_scaffold/android/app/build.gradle")
    app_gradle_kts = Path(".ci_scaffold/android/app/build.gradle.kts")
    target_gradle = app_gradle_kts if app_gradle_kts.exists() else app_gradle
    if target_gradle.exists():
        app_text = target_gradle.read_text(encoding="utf-8")
        app_text, sdk_count = re.subn(
            r"^([ ]*compileSdk(Version)?[ ]*(=[ ]*)?)flutter[.]compileSdkVersion$",
            lambda match: match.group(1) + "35",
            app_text,
            count=1,
            flags=re.MULTILINE,
        )
        if sdk_count != 1:
            raise RuntimeError("Could not set Android compileSdk to 35")
        target_gradle.write_text(app_text, encoding="utf-8")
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
    plist_values = plistlib.loads(plist_text.encode("utf-8"))
    plist_values["NSLocationWhenInUseUsageDescription"] = "OmniStudio usa tu ubicación para mostrar dónde estás y calcular las rutas que solicites."
    plist_values["NSLocationAlwaysAndWhenInUseUsageDescription"] = "Durante una navegación que actives, OmniStudio usa tu ubicación en segundo plano para avisarte de las próximas maniobras, incluso con la pantalla apagada."
    background_modes = set(plist_values.get("UIBackgroundModes", []))
    background_modes.add("location")
    background_modes.add("remote-notification")
    plist_values["UIBackgroundModes"] = sorted(background_modes)
    url_types = plist_values.setdefault("CFBundleURLTypes", [])
    if not any(reversed_client_id in entry.get("CFBundleURLSchemes", []) for entry in url_types):
        url_types.append({"CFBundleTypeRole": "Editor", "CFBundleURLSchemes": [reversed_client_id]})
    plist_text = plistlib.dumps(plist_values, fmt=plistlib.FMT_XML, sort_keys=False).decode("utf-8")
ios_info.write_text(plist_text, encoding="utf-8")

# Make the registered iOS identifier survive Flutter's default generated Runner project.
pbxproj = Path(".ci_scaffold/ios/Runner.xcodeproj/project.pbxproj")
if pbxproj.exists():
    project = pbxproj.read_text(encoding="utf-8")
    if IOS_CONFIG.exists():
        project = ensure_ios_firebase_resource(project)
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
    if ['gRPC-Core', 'gRPC-C++'].include?(target.name)
      target.build_configurations.each do |config|
        config.build_settings['DEFINES_MODULE'] = 'NO'
        config.build_settings['CLANG_ALLOW_NON_MODULAR_INCLUDES_IN_FRAMEWORK_MODULES'] = 'YES'
      end
    end
  end
end
"""
else:
    podfile = ios_podfile.read_text(encoding="utf-8")
    podfile = re.sub(r"(?m)^[ \t]*use_frameworks!.*(?:\n|$)", "", podfile)
    podfile, platform_count = re.subn(
        r"(?m)^\s*#\s*platform\s*:ios,.*$", "platform :ios, '13.0'", podfile, count=1
    )
    if platform_count == 0 and "platform :ios" not in podfile:
        podfile = podfile.replace("target 'Runner' do", "platform :ios, '13.0'\n\ntarget 'Runner' do", 1)
    elif "platform :ios, '13.0'" not in podfile:
        podfile = re.sub(r"(?m)^platform :ios,.*$", "platform :ios, '13.0'", podfile, count=1)
# Flutter 3.24.0's Firebase FlutterFire plugins allow Firebase iOS SDK 11.x.
# Pin the Firebase facade and its transitive core pod to the 11.2.0 generation;
# CocoaPods otherwise floats FirebaseCoreInternal to 11.15.0, whose `sending`
# and access-level imports are rejected by the macos-14 Xcode 16.2 compiler.
runner_target = "target 'Runner' do"
if runner_target not in podfile:
    raise RuntimeError("Generated Podfile has no Runner target for Firebase SDK pins")
missing_firebase_pins = []
for pod_name in ("Firebase/CoreOnly", "Firebase/Auth", "FirebaseCoreInternal"):
    declaration = f"  pod '{pod_name}', '11.2.0'"
    if declaration not in podfile:
        missing_firebase_pins.append(declaration)
if missing_firebase_pins:
    podfile = podfile.replace(
        runner_target,
        runner_target + "\n" + "\n".join(missing_firebase_pins),
        1,
    )
# Keep explicit modular gRPC pods so CocoaPods emits their module maps; the
# post_install hook copies them to the private-header location expected by Xcode.
grpc_pod_declarations = [
    "  pod 'gRPC-Core', :modular_headers => true",
    "  pod 'gRPC-C++', :modular_headers => true",
]
missing_grpc_declarations = [line for line in grpc_pod_declarations if line not in podfile]
if missing_grpc_declarations:
    podfile = podfile.replace(
        runner_target,
        runner_target + "\n" + "\n".join(missing_grpc_declarations),
        1,
    )
# CocoaPods may omit the private gRPC module-map aliases required by Xcode even
# though it generated the maps under Target Support Files. Copy both maps after
# pod installation, and keep framework linkage static for Firebase/MediaPipe.
post_install_marker = "    flutter_additional_ios_build_settings(target)"
grpc_post_install = """    if ['gRPC-Core', 'gRPC-C++'].include?(target.name)
      module_map = target.name == 'gRPC-Core' ? 'gRPC-Core.modulemap' : 'gRPC-C++.modulemap'
      module_map_source = File.join(installer.sandbox.root, 'Target Support Files', target.name, module_map)
      module_map_destination = File.join(installer.sandbox.root, 'Headers', 'Private', 'grpc', module_map)
      raise \"Missing generated gRPC module map: #{module_map_source}\" unless File.file?(module_map_source)
      FileUtils.mkdir_p(File.dirname(module_map_destination))
      FileUtils.cp(module_map_source, module_map_destination)
    end"""
if post_install_marker in podfile and grpc_post_install not in podfile:
    podfile = podfile.replace(post_install_marker, post_install_marker + "\n" + grpc_post_install, 1)
if "require 'fileutils'" not in podfile:
    podfile = "require 'fileutils'\n" + podfile
podfile = ensure_modular_headers(podfile)
# use_frameworks! is required here with STATIC linkage so Firebase's Firestore
# internal pod is available at link time without embedding dynamic frameworks.
static_frameworks = "use_frameworks! :linkage => :static"
podfile = re.sub(r"(?m)^[ \t]*use_frameworks!.*(?:\n|$)", "", podfile)
platform_line = re.search(r"(?m)^platform :ios,.*$", podfile)
if platform_line:
    podfile = podfile[:platform_line.end()] + "\n" + static_frameworks + podfile[platform_line.end():]
else:
    podfile = static_frameworks + "\n" + podfile
ios_podfile.write_text(podfile, encoding="utf-8")
