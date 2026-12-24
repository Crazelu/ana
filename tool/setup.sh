#!/bin/sh
# Downloads the dictionary and speech models, which are too big for git, and
# builds Ana's database. Needs curl, tar and python3. About 120 MB.
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

fetch() { # url sha256 file
  curl -fL --progress-bar -o "$3" "$1"
  echo "$2  $3" | shasum -a 256 -c - >/dev/null
}

dictionary=https://github.com/CloudBytes-Academy/English-Dictionary-Open-Source/releases/download/v2.1.1
models=https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models
speech=sherpa-onnx-nemo-parakeet_tdt_ctc_110m-en-36000-int8

fetch "$dictionary/dictionary.jsonl.gz" 688939ede847d453bdfa3579f77f359923723b6b76f18af4bb6ddafbe7759554 "$tmp/dictionary.jsonl.gz"
fetch "$models/silero_vad.onnx" 9e2449e1087496d8d4caba907f23e0bd3f78d91fa552479bb9c23ac09cbb1fd6 "$tmp/vad.onnx"
curl -fL --progress-bar "$models/$speech.tar.bz2" | tar xj -C "$tmp"
model=$(find "$tmp" -name model.int8.onnx)
echo "9177a9146cf32ee0cc8152276ef95116f312018d316be37ccf57f7efea81fc1a  $model" | shasum -a 256 -c - >/dev/null

mkdir -p assets/speech
cp "$tmp/vad.onnx" assets/speech/vad.onnx
cp "$model" assets/speech/speech.onnx
cp "$(dirname "$model")/tokens.txt" assets/speech/tokens.txt
python3 tool/build_dictionary.py "$tmp/dictionary.jsonl.gz"
