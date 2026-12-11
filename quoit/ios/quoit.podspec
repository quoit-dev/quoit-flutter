#
# To learn more about a Podspec see http://guides.cocoapods.org/syntax/podspec.html.
# Run `pod lib lint quoit.podspec` to validate before publishing.
#
Pod::Spec.new do |s|
  s.name             = 'quoit'
  s.version          = '0.0.1'
  s.summary          = 'Quoit native layer (shake, app and device info, installer source).'
  s.description      = <<-DESC
A new Flutter plugin project.
                       DESC
  s.homepage         = 'https://quoit.dev'
  s.license          = { :file => '../LICENSE' }
  s.author           = { 'Aethelon Labs' => 'admin@aethelonlabs.net' }
  s.source           = { :path => '.' }
  s.source_files = 'quoit/Sources/quoit/**/*'
  s.dependency 'Flutter'
  s.platform = :ios, '13.0'

  # Flutter.framework does not contain a i386 slice.
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES', 'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'i386' }
  s.swift_version = '5.0'

  # If your plugin requires a privacy manifest, for example if it uses any
  # required reason APIs, update the PrivacyInfo.xcprivacy file to describe your
  # plugin's privacy impact, and then uncomment this line. For more information,
  # see https://developer.apple.com/documentation/bundleresources/privacy_manifest_files
  s.resource_bundles = {'quoit_privacy' => ['quoit/Sources/quoit/PrivacyInfo.xcprivacy']}
end
