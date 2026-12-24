Pod::Spec.new do |s|
  s.name             = 'ana_listener'
  s.version          = '1.0.0'
  s.summary          = "Ana's microphone and speech models on iOS and macOS."
  s.homepage         = 'https://example.com/ana'
  s.license          = { :type => 'MIT', :file => '../LICENSE' }
  s.author           = 'Lucky Ebere'
  s.source           = { :path => '.' }
  s.source_files     = 'Classes/**/*.{h,m,swift}'
  s.frameworks       = 'Accelerate', 'AVFoundation'
  s.library          = 'c++'
  s.weak_framework   = 'CoreML'

  # ONNX Runtime, fetched by tool/setup_apple.sh.
  s.ios.vendored_frameworks = 'onnxruntime/onnxruntime.xcframework'
  s.osx.vendored_libraries  = 'onnxruntime/libonnxruntime.1.dylib'
  s.preserve_paths          = 'onnxruntime/include'
  s.pod_target_xcconfig     = {
    'HEADER_SEARCH_PATHS' => '"${PODS_TARGET_SRCROOT}/onnxruntime/include"',
    'CLANG_WARN_DOCUMENTATION_COMMENTS' => 'NO',
  }

  # Microsoft no longer builds it for Intel Macs.
  s.osx.pod_target_xcconfig  = { 'EXCLUDED_ARCHS' => 'x86_64' }
  s.osx.user_target_xcconfig = { 'EXCLUDED_ARCHS' => 'x86_64' }

  s.ios.dependency 'Flutter'
  s.osx.dependency 'FlutterMacOS'

  s.ios.deployment_target = '15.1'
  s.osx.deployment_target = '14.0'
  s.swift_version = '5.9'
  s.static_framework = true
end
