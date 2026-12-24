# ana_listener

Listens for as long as it runs, also with the screen off, and turns each
utterance into token probabilities. Everything happens on the device. For
Android 8, iOS 15.1 and macOS 14, or later.

```dart
import 'package:ana_listener/ana_listener.dart';

final ears = DeviceEars();
ears.events.listen((event) {
  if (event case SpeechEnded(:final logProbs?)) {
    // Frames x tokens, flattened. Decode it with tokens.txt.
  }
});
if (await ears.requestMicrophone()) await ears.start();
```

It gives probabilities rather than text, so that an app can look for just the
words it expects. Ana does that in `lib/speech/ctc_decoder.dart`.

## What an app needs

- The models as assets, `assets/speech/speech.onnx` and `assets/speech/vad.onnx`.
  `tool/setup.sh` downloads them, along with `tokens.txt`.
- **Android**, in `android/app/build.gradle.kts`, because the models are read
  straight from the APK:

  ```kotlin
  android {
      defaultConfig { minSdk = 26 }
      androidResources { noCompress += "onnx" }
  }
  ```

  The notification shown while listening comes from the strings
  `ana_listener_title`, `ana_listener_text` and `ana_listener_stop`, and the
  drawable `ana_listener_icon`. An app with resources of the same names replaces
  them.

  ONNX Runtime asks for network access. An app that never goes online can take
  that away in its manifest, as Ana's does.
- **iOS and macOS**: ONNX Runtime, fetched by `tool/setup_apple.sh`, and
  `NSMicrophoneUsageDescription` in Info.plist. To go on listening with the
  screen off, iOS also needs `audio` under `UIBackgroundModes`. A sandboxed Mac
  app needs the `com.apple.security.device.audio-input` entitlement.

## Tests

From an app that uses the package:

```sh
(cd android && ./gradlew :ana_listener:testDebugUnitTest)
(cd packages/ana_listener/darwin && swift test)
```

## License

[MIT](LICENSE). The speech models and ONNX Runtime have their own terms, see
`assets/licenses/speech.md` in Ana. An app that ships them must include those.
