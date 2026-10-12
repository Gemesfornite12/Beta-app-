#!/usr/bin/env python3
"""Apply App Store signing only to the generated Runner app target."""
from __future__ import annotations

import os
import re
from pathlib import Path


def matching_brace(text: str, opening: int) -> int:
    depth = 0
    quoted = False
    escaped = False
    i = opening
    while i < len(text):
        if quoted:
            char = text[i]
            if escaped:
                escaped = False
            elif char == "\\":
                escaped = True
            elif char == '"':
                quoted = False
            i += 1
            continue
        if text.startswith("/*", i):
            end = text.find("*/", i + 2)
            if end < 0:
                raise ValueError("Unterminated block comment in Xcode project")
            i = end + 2
            continue
        if text.startswith("//", i):
            end = text.find("\n", i + 2)
            i = len(text) if end < 0 else end + 1
            continue
        char = text[i]
        if char == '"':
            quoted = True
        elif char == "{":
            depth += 1
        elif char == "}":
            depth -= 1
            if depth == 0:
                return i
        i += 1
    raise ValueError("Unbalanced braces in Xcode project")


def object_span(text: str, object_id: str) -> tuple[int, int, str]:
    header = re.compile(
        r"(?m)^[ \t]*" + re.escape(object_id) + r"[ \t]+/\*.*?\*/[ \t]*=[ \t]*\{"
    )
    match = header.search(text)
    if match is None:
        raise ValueError(f"Xcode object {object_id} was not found")
    opening = match.end() - 1
    closing = matching_brace(text, opening)
    return opening, closing, text[opening + 1 : closing]


def set_build_setting(settings: str, key: str, value: str, indent: str) -> str:
    setting = re.compile(r"(?m)^([ \t]*)" + re.escape(key) + r"[ \t]*=[ \t]*[^;]*;")
    replacement = lambda match: match.group(1) + key + " = " + value + ";"
    if setting.search(settings):
        return setting.sub(replacement, settings, count=1)
    trailing = settings[len(settings.rstrip()) :]
    body = settings.rstrip() + "\n" + indent + key + " = " + value + ";"
    return body + trailing


def configure(project_path: Path, bundle_id: str, team_id: str, profile_name: str) -> list[str]:
    project = project_path.read_text(encoding="utf-8")

    runner_target_id = None
    target_header = re.compile(r"(?m)^[ \t]*([A-F0-9]+)[ \t]+/\*[ \t]*Runner[ \t]*\*/[ \t]*=[ \t]*\{")
    for match in target_header.finditer(project):
        opening = match.end() - 1
        closing = matching_brace(project, opening)
        body = project[opening + 1 : closing]
        if re.search(r"(?m)^\s*isa\s*=\s*PBXNativeTarget\s*;", body):
            list_match = re.search(r"\bbuildConfigurationList\s*=\s*([A-F0-9]+)", body)
            if list_match:
                runner_target_id = list_match.group(1)
                break
    if runner_target_id is None:
        raise ValueError("Runner PBXNativeTarget or its build configuration list was not found")

    _, _, config_list = object_span(project, runner_target_id)
    if not re.search(r"\bisa\s*=\s*XCConfigurationList\s*;", config_list):
        raise ValueError("Runner target configuration list has an unexpected object type")
    configurations_match = re.search(r"(?s)\bbuildConfigurations\s*=\s*\((.*?)\);", config_list)
    if configurations_match is None:
        raise ValueError("Runner target configuration IDs were not found")
    configurations = re.findall(
        r"([A-F0-9]+)\s*/\*\s*(Release|Profile)\s*\*/",
        configurations_match.group(1),
    )
    names = {name for _, name in configurations}
    if names != {"Release", "Profile"}:
        raise ValueError("Expected Runner Release and Profile configurations")

    escaped_profile = profile_name.replace("\\", "\\\\").replace('"', '\\"')
    values = {
        "CODE_SIGN_STYLE": "Manual",
        "CODE_SIGN_IDENTITY": '"Apple Distribution"',
        "DEVELOPMENT_TEAM": team_id,
        "PROVISIONING_PROFILE_SPECIFIER": f'"{escaped_profile}"',
    }
    updated_names: list[str] = []
    for config_id, config_name in configurations:
        opening, closing, config_body = object_span(project, config_id)
        if not re.search(r"\bisa\s*=\s*XCBuildConfiguration\s*;", config_body):
            raise ValueError(f"Runner {config_name} has an unexpected Xcode object type")
        settings_match = re.search(r"\bbuildSettings\s*=\s*\{", config_body)
        if settings_match is None:
            raise ValueError(f"Runner {config_name} has no build settings")
        settings_open = opening + 1 + settings_match.end() - 1
        settings_close = matching_brace(project, settings_open)
        settings = project[settings_open + 1 : settings_close]
        bundle_match = re.search(
            r'(?m)^[ \t]*PRODUCT_BUNDLE_IDENTIFIER[ \t]*=[ \t]*"?([^";]+)"?[ \t]*;',
            settings,
        )
        if bundle_match is None or bundle_match.group(1).strip() != bundle_id:
            raise ValueError(f"Runner {config_name} bundle ID does not match {bundle_id}")
        indent_match = re.search(r"(?m)^([ \t]*)PRODUCT_BUNDLE_IDENTIFIER", settings)
        indent = indent_match.group(1) if indent_match else "\t\t\t\t"
        updated_settings = settings
        for key, value in values.items():
            updated_settings = set_build_setting(updated_settings, key, value, indent)
        project = project[: settings_open + 1] + updated_settings + project[settings_close:]
        updated_names.append(config_name)

    project_path.write_text(project, encoding="utf-8")
    return updated_names


def main() -> None:
    project_path = Path(os.environ.get("IOS_PROJECT_PBXPROJ", "ios/Runner.xcodeproj/project.pbxproj"))
    updated = configure(
        project_path=project_path,
        bundle_id=os.environ["APP_BUNDLE_ID"],
        team_id=os.environ["APPLE_TEAM_ID"],
        profile_name=os.environ["PROVISIONING_PROFILE_NAME"],
    )
    print(
        "Configured manual App Store signing only in Runner "
        + " and ".join(updated)
        + " configurations."
    )


if __name__ == "__main__":
    main()
