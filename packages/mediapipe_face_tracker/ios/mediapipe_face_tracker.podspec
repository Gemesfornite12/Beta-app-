Pod::Spec.new do |s|
  s.name             = 'mediapipe_face_tracker'
  s.version          = '0.1.0'
  s.summary          = 'Local MediaPipe face tracking for OmniStudio Flutter.'
  s.description      = 'Native AVFoundation camera and MediaPipe Tasks Vision bridge; only normalized face landmarks cross to Flutter.'
  s.homepage         = 'https://github.com/Gemesfornite12/OmniStudio-Flutter-Prototype'
  s.license          = { :type => 'Proprietary', :text => 'Private prototype.' }
  s.author           = { 'OmniStudio' => 'omnistudio19@outlook.com' }
  s.source           = { :path => '.' }
  s.source_files     = 'Classes/**/*'
  s.resource_bundles = { 'MediaPipeFaceTrackerAssets' => ['Resources/face_landmarker.task'] }
  s.public_header_files = 'Classes/**/*.h'
  s.dependency 'Flutter'
  s.dependency 'MediaPipeTasksVision', '0.10.14'
  s.platform = :ios, '12.0'
  s.swift_version = '5.0'
end
