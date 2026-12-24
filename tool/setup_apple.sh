#!/bin/sh
# Downloads ONNX Runtime for iOS and macOS, which is too big for git, from
# Microsoft's package on nuget.org. Only needed for those two. About 140 MB.
#
# Version 1.28 on purpose: from 1.29 on it can send telemetry, which iOS gives
# an app no way to block.
set -eu
cd "$(dirname "$0")/../packages/ana_listener/darwin"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

package=${1:-$tmp/onnxruntime.nupkg} # or one downloaded earlier
[ -f "$package" ] || curl -fL --progress-bar -o "$package" \
  https://api.nuget.org/v3-flatcontainer/microsoft.ml.onnxruntime/1.28.0/microsoft.ml.onnxruntime.1.28.0.nupkg
echo "769d1d3ea8ab6cd69f737c9dd4d4462aa4ad0ccfa106eaf506efc40d7bead5db  $package" |
  shasum -a 256 -c - >/dev/null

unzip -q "$package" 'runtimes/ios/*' 'runtimes/osx-arm64/*' build/native/include/onnxruntime_c_api.h \
  'build/native/include/onnxruntime_e*.h' -d "$tmp"
rm -rf onnxruntime
mkdir -p onnxruntime/include
cp "$tmp"/build/native/include/*.h onnxruntime/include/
# Named the way it asks to be found at run time.
cp "$tmp/runtimes/osx-arm64/native/libonnxruntime.dylib" onnxruntime/libonnxruntime.1.dylib
unzip -q "$tmp/runtimes/ios/native/onnxruntime.xcframework.zip" -x '*maccatalyst*' -d onnxruntime
plutil -remove AvailableLibraries.1 onnxruntime/onnxruntime.xcframework/Info.plist
