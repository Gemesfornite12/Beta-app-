require 'fileutils'
require 'xcodeproj'

APP_GROUP = 'group.com.omnistudio.omnistudioFlutterPrototype'
EXTENSION_NAME = 'BroadcastUploadExtension'
APP_BUNDLE_ID = 'com.omnistudio.omnistudioFlutterPrototype'
EXTENSION_BUNDLE_ID = "#{APP_BUNDLE_ID}.#{EXTENSION_NAME}"

project_path = 'ios/Runner.xcodeproj'
project = Xcodeproj::Project.open(project_path)
runner = project.targets.find { |target| target.name == 'Runner' }
abort 'Runner target is missing' unless runner

extension = project.targets.find { |target| target.name == EXTENSION_NAME }
unless extension
  extension = project.new_target(:app_extension, EXTENSION_NAME, :ios, '14.0')
  runner.add_dependency(extension)
  embed = runner.new_copy_files_build_phase('Embed App Extensions')
  embed.dst_subfolder_spec = '13'
  embedded = embed.add_file_reference(extension.product_reference, true)
  embedded.settings = { 'ATTRIBUTES' => ['CodeSignOnCopy', 'RemoveHeadersOnCopy'] }
end

extension_dir = File.join('ios', 'Runner', EXTENSION_NAME)
FileUtils.mkdir_p(extension_dir)
File.write(
  File.join(extension_dir, 'SampleHandler.swift'),
  "import ReplayKit\nimport stream_video_screen_sharing\n\nfinal class SampleHandler: BroadcastSampleHandler {}\n"
)

extension_info = {
  'CFBundleDevelopmentRegion' => '$(DEVELOPMENT_LANGUAGE)',
  'CFBundleExecutable' => '$(EXECUTABLE_NAME)',
  'CFBundleIdentifier' => '$(PRODUCT_BUNDLE_IDENTIFIER)',
  'CFBundleInfoDictionaryVersion' => '6.0',
  'CFBundleName' => '$(PRODUCT_NAME)',
  'CFBundlePackageType' => 'XPC!',
  'CFBundleShortVersionString' => '1.0',
  'CFBundleVersion' => '1',
  'RTCAppGroupIdentifier' => APP_GROUP,
  'RTCScreenSharingExtension' => EXTENSION_BUNDLE_ID,
  'NSExtension' => {
    'NSExtensionAttributes' => {
      'RPBroadcastProcessMode' => 'RPBroadcastProcessModeSampleBuffer'
    },
    'NSExtensionPointIdentifier' => 'com.apple.broadcast-services-upload',
    'NSExtensionPrincipalClass' => '$(PRODUCT_MODULE_NAME).SampleHandler'
  }
}
Xcodeproj::Plist.write_to_path(extension_info, File.join(extension_dir, 'Info.plist'))

entitlements = { 'com.apple.security.application-groups' => [APP_GROUP] }
runner_entitlements = File.join('ios', 'Runner', 'Runner.entitlements')
Xcodeproj::Plist.write_to_path(entitlements, runner_entitlements)
Xcodeproj::Plist.write_to_path(entitlements, File.join(extension_dir, "#{EXTENSION_NAME}.entitlements"))

runner_group = project.main_group.find_subpath('Runner', true)
runner_group.set_source_tree('<group>')
extension_group = runner_group.find_subpath(EXTENSION_NAME, true)
extension_group.set_source_tree('<group>')
source_ref = extension_group.files.find { |file| file.path == 'SampleHandler.swift' } ||
             extension_group.new_file('SampleHandler.swift')
extension.add_file_references([source_ref]) unless extension.source_build_phase.files_references.include?(source_ref)
runner_group.new_file('Runner.entitlements') unless runner_group.files.any? { |file| file.path == 'Runner.entitlements' }

extension.build_configurations.each do |config|
  settings = config.build_settings
  settings['APPLICATION_EXTENSION_API_ONLY'] = 'YES'
  settings['CODE_SIGN_ENTITLEMENTS'] = "Runner/#{EXTENSION_NAME}/#{EXTENSION_NAME}.entitlements"
  settings['GENERATE_INFOPLIST_FILE'] = 'NO'
  settings['INFOPLIST_FILE'] = "Runner/#{EXTENSION_NAME}/Info.plist"
  settings['IPHONEOS_DEPLOYMENT_TARGET'] = '14.0'
  settings['PRODUCT_BUNDLE_IDENTIFIER'] = EXTENSION_BUNDLE_ID
  settings['PRODUCT_NAME'] = '$(TARGET_NAME)'
  settings['SKIP_INSTALL'] = 'YES'
  settings['SWIFT_VERSION'] = '5.0'
  settings['TARGETED_DEVICE_FAMILY'] = '1,2'
end

runner.build_configurations.each do |config|
  config.build_settings['CODE_SIGN_ENTITLEMENTS'] = 'Runner/Runner.entitlements'
end

project.save

info_path = File.join('ios', 'Runner', 'Info.plist')
app_info = Xcodeproj::Plist.read_from_path(info_path)
app_info['RTCAppGroupIdentifier'] = APP_GROUP
app_info['RTCScreenSharingExtension'] = EXTENSION_BUNDLE_ID
Xcodeproj::Plist.write_to_path(app_info, info_path)

podfile_path = File.join('ios', 'Podfile')
podfile = File.read(podfile_path)
target_block = <<~POD
  target '#{EXTENSION_NAME}' do
    # Keep this as a static-library target. The Runner Podfile uses static
    # framework linkage; forcing frameworks here makes CocoaPods wrap the
    # extension in a framework whose transitive Flutter-static dependency is
    # rejected by CocoaPods' target validator.
    pod 'stream_video_screen_sharing', :path => File.join('.symlinks', 'plugins', 'stream_video_screen_sharing', 'ios')
  end

POD
unless podfile.include?("target '#{EXTENSION_NAME}' do")
  marker = 'post_install do |installer|'
  abort 'Podfile has no post_install hook' unless podfile.include?(marker)
  podfile.sub!(marker, target_block + marker)
  File.write(podfile_path, podfile)
end

puts 'ReplayKit Broadcast Upload Extension configured for Staging.'
