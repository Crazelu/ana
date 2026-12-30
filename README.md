# Ana

A hands-free dictionary for people reading physical books, for Android, iOS and
macOS. Open Ana, put the phone down, and say a word when you meet one you don't
know. She answers out loud and goes back to listening.

Everything runs on the device. On Android and macOS the app has no network
permission at all. iOS has no such permission to leave out, but nothing in the
app uses the network.

## Things to say

| Say | Ana |
| --- | --- |
| "incredulous", "incredulous meaning", "what does incredulous mean?" | reads the definition |
| "synonym" | gives words that mean the same |
| "synonyms for happy" | the same, for another word |
| "use it in a sentence" | reads an example |
| "another meaning" | reads the next sense |
| "say that again", "spell it" | repeats or spells it |
| "E, N, T, H, R, A, double L, E, D", "let me spell it" | looks up a word you spell, with or without pauses |
| "hey Ana", "hi Ana", "hello Ana", or just "Ana" | answers "Yes?", "Hello!" or the like |
| "no" | tries the next word that sounded like it, and fixes the history |

The full list is in `lib/speech/grammar.dart`. A command that is also a word can
be looked up by asking in full: "define stop".

"Ana" on its own is so short that she misses it often; "hey Ana" is safer. There
is no need for either, though: she listens all the time.

While she is speaking, Ana only listens for "stop"; tapping her works too. How
well she hears it depends on how well the device cancels its own echo.

When you'd rather not talk, tap the magnifying glass (⌘F on a Mac) and type.
Typed words are shown without being read out; the speaker icon reads them.

The button with the talking head lists the device's voices to choose from. Ana
uses the most natural one unless told otherwise.

## Setup

The dictionary and speech models are too big for git. Fetch them once:

```sh
tool/setup.sh
```

**Android**: `flutter build apk --release --split-per-abi`, then install `build/app/outputs/flutter-apk/app-arm64-v8a-release.apk` on any recent
phone. Needs Android 8 or later and an offline English text-to-speech voice
(Settings > Text-to-speech), which most phones have.

**iOS and macOS** also need ONNX Runtime, fetched once with
`tool/setup_apple.sh`, and CocoaPods.

- `flutter run --release -d <your iPhone>`. Needs iOS 15.1 or later. Choose your
  own team and bundle identifier under Signing & Capabilities in
  `ios/Runner.xcworkspace` first.
- `flutter build macos --release` makes `build/macos/Build/Products/Release/Ana.app`.
  Needs an Apple silicon Mac with macOS 14 or later.

Ana sounds better with a downloaded voice: Settings > Accessibility > Read &
Speak (or Spoken Content) > Voices > English, and pick a Premium or Enhanced one.

## How it works

The parts that hear are native, in `packages/ana_listener`: once for Android and
once for iOS and macOS, with the same steps and names. Everything else is Dart
and shared. Another app can use the package too, see its README.

1. `ListeningService.kt` / `Listener.swift` keeps the microphone open, also with
   the screen off. Silero VAD cuts the audio into utterances.
2. `SpeechModel` turns an utterance into letter-piece probabilities with
   NVIDIA's Parakeet 110M CTC model.
3. `ctc_decoder.dart` searches those for the best sentence that fits Ana's
   grammar *and* uses real dictionary words. Plain transcription spells rare
   words wrong ("very similitude"); this can't. It also measures how badly the
   sound fits, which is how Ana ignores conversation.
   Spelled words go the same way, one letter name at a time. When a spelling
   has pauses in it, the pieces are transcribed again together, because the
   model can't tell a lone "C" from "see".
4. While Ana talks, the microphone switches to the system's echo-cancelled input,
   and each second of it is checked for "stop" (`Interruptions`,
   `CtcDecoder.absence`).
5. `companion.dart` decides what to do and says it.

`tool/build_dictionary.py` turns
[English-Dictionary-Open-Source](https://github.com/CloudBytes-Academy/English-Dictionary-Open-Source)
v2 into SQLite. It adds inflected forms, homophones, and, for words with no
listed synonym, near-synonyms taken from one-word glosses in the definitions.

## Tests

```sh
flutter test
(cd android && ./gradlew :ana_listener:testDebugUnitTest)
(cd packages/ana_listener/darwin && swift test)
```

## License

Ana's code is under the [MIT License](LICENSE). The dictionary and the speech
models, which `tool/setup.sh` downloads, have their own terms. Those are in
`assets/licenses` and in the app, under Your words > ⓘ.
