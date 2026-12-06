"""Align the generated staging-only iOS project with Xcode's iOS 15 minimum."""
from pathlib import Path
import re

root = Path('ios')
project_path = root / 'Runner.xcodeproj' / 'project.pbxproj'
podfile_path = root / 'Podfile'
project = project_path.read_text(encoding='utf-8')
pattern = r'(?m)(IPHONEOS_DEPLOYMENT_TARGET\s*=\s*)(\d+(?:\.\d+)*)(\s*;)'

def at_least_15(match):
    version = tuple(map(int, match.group(2).split('.')))
    return match.group(1) + ('15.0' if version < (15, 0) else match.group(2)) + match.group(3)

project, found = re.subn(pattern, at_least_15, project)
if not found:
    raise RuntimeError('No iOS deployment target found in generated Runner project')

podfile = podfile_path.read_text(encoding='utf-8')
podfile, found = re.subn(r"(?m)^platform\s+:ios\s*,\s*['\"]\d+(?:\.\d+)*['\"]", "platform :ios, '15.0'", podfile, count=1)
if found != 1:
    raise RuntimeError('No iOS platform found in generated Podfile')
marker = '    flutter_additional_ios_build_settings(target)'
block = '''    # Xcode staging: keep any higher requirement while raising old Pods to iOS 15.
    target.build_configurations.each do |config|
      current = config.build_settings['IPHONEOS_DEPLOYMENT_TARGET']
      if current.nil? || (current.match?(/\\A\\d+(\\.\\d+)*\\z/) && Gem::Version.new(current) < Gem::Version.new('15.0'))
        config.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = '15.0'
      end
    end'''
if podfile.count(marker) != 1:
    raise RuntimeError('Expected one Flutter post_install hook in generated Podfile')
if block not in podfile:
    podfile = podfile.replace(marker, marker + '\n' + block, 1)
project_path.write_text(project, encoding='utf-8')
podfile_path.write_text(podfile, encoding='utf-8')
print('iOS staging: Runner and CocoaPods configured for iOS 15.0 or higher')
