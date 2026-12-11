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

  # If your plugin requires a privacy manifest, for example if it collects user
  # data, update the PrivacyInfo.xcprivacy file to describe your plugin's
  # privacy impact, and then uncomment this line. For more information,
  # see https://developer.apple.com/documentation/bundleresources/privacy_manifest_files
  s.resource_bundles = {'quoit_privacy' => ['quoit/Sources/quoit/PrivacyInfo.xcprivacy']}

  s.dependency 'FlutterMacOS'

  s.platform = :osx, '10.15'
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES' }
  s.swift_version = '5.0'
end
