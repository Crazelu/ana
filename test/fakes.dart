import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:ana/companion.dart';
import 'package:ana/dictionary/dictionary.dart';
import 'package:ana/history/history.dart';
import 'package:ana/speech/ctc_decoder.dart';
import 'package:ana_listener/ana_listener.dart';
import 'package:ana/speech/grammar.dart';
import 'package:ana/speech/mouth.dart';
import 'package:ana/speech/voice.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class FakeEars implements Ears {
  final controller = StreamController<EarsEvent>.broadcast(sync: true);
  bool allowed = true;
  bool muted = false;
  bool running = false;

  @override
  Stream<EarsEvent> get events => controller.stream;
  @override
  Future<bool> hasMicrophone() async => allowed;
  @override
  Future<bool> requestMicrophone() async => allowed;
  @override
  Future<void> openSettings() async {}
  @override
  Future<void> start() async {
    running = true;
    controller.add(const EarsReady());
  }

  @override
  Future<void> stop() async => running = false;
  @override
  Future<void> mute(bool value) async => muted = value;

  /// How many utterances the next one would be joined to.
  int kept = 0;
  @override
  Future<void> keep(int utterances) async => kept = utterances;
}

class FakeMouth implements Mouth {
  final said = <String>[];

  /// What was said last, cut at the pauses.
  List<String> parts = const [];

  /// When set, speech lasts until this completes.
  Completer<void>? hold;
  void Function()? onSay;

  @override
  Future<void> say(
    String text, {
    List<int> pauses = const [],
    void Function(int)? onProgress,
  }) async {
    said.add(text);
    final cuts = [0, ...pauses, text.length];
    parts = [
      for (var i = 1; i < cuts.length; i++)
        text.substring(cuts[i - 1], cuts[i]).trim(),
    ];
    onSay?.call();
    onProgress?.call(text.length ~/ 2);
    await hold?.future;
  }

  @override
  Future<void> hush() async {
    if (hold case final h? when !h.isCompleted) h.complete();
  }

  List<Voice> installed = const [
    Voice(name: 'Samantha', locale: 'en-US', quality: VoiceQuality.plain),
    Voice(name: 'Daniel', locale: 'en-GB', quality: VoiceQuality.plain),
    Voice(
      name: 'Ava (Premium)',
      locale: 'en-US',
      quality: VoiceQuality.premium,
    ),
  ];
  int settingsOpened = 0;

  @override
  Future<List<Voice>> voices() async => installed;
  @override
  String? choice;
  @override
  Future<void> choose(String? id) async => choice = id;
  @override
  Future<void> openVoiceSettings() async => settingsOpened++;
}

/// A companion with the real dictionary and pretend ears and mouth.
class Bench {
  Bench._(this.companion, this.ears, this.mouth);

  static Future<Bench> open() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    final ears = FakeEars();
    final mouth = FakeMouth();
    late final Bench bench;
    final companion = Companion(
      dictionary: await Dictionary.open(
        File('assets/dictionary/dictionary.db').absolute.path,
      ),
      history: await History.open(inMemoryDatabasePath),
      ears: ears,
      mouth: mouth,
      decode: (sound) async {
        final heard = sound.isEmpty ? bench._next : bench._joined;
        await bench.thinking?.future;
        return heard;
      },
      absence: (_, _) async => bench.stopAbsence,
      settle: Duration.zero,
      nextLetter: const Duration(milliseconds: 150),
      missingLetter: const Duration(milliseconds: 300),
    );
    await companion.wake();
    return bench = Bench._(companion, ears, mouth);
  }

  final Companion companion;
  final FakeEars ears;
  final FakeMouth mouth;

  Phase get phase => companion.phase;
  List<String> get said => mouth.said;

  /// The words in the history, newest first.
  List<String> get remembered => [
    for (final w in companion.history.words) w.word,
  ];

  /// When set, Ana ponders everything until this completes.
  Completer<void>? thinking;

  /// How little the next [Overheard] sounds like "stop".
  double stopAbsence = 9;
  Decoding _next = Decoding.nothing;
  Decoding _joined = Decoding.nothing;

  /// Pretends to hear [alone], which with the kept utterances before it sounds
  /// like [joined].
  Future<void> hearLetters(Decoding alone, [Decoding? joined]) async {
    _next = alone;
    _joined = joined ?? Decoding.nothing;
    ears.controller
      ..add(const SpeechStarted())
      ..add(
        SpeechEnded(
          Float32List(0),
          joined: ears.kept > 0 ? Float32List(1) : null,
        ),
      );
    await settle();
  }

  /// Waits for Ana to conclude that no more letters are coming.
  Future<void> noMoreLetters() async {
    await Future<void>.delayed(const Duration(milliseconds: 350));
    await settle();
  }

  /// Pretends the reader said something that decodes to [words] (or to
  /// [intent] alone), and waits for Ana to finish.
  Future<void> hear(
    Intent intent, [
    List<String> words = const [],
    double misfit = 0,
    List<(String, double)> unlikely = const [],
  ]) async {
    _next = Decoding(
      words.isEmpty
          ? [Reading(intent, null, 0)]
          : [
              for (final (i, w) in words.indexed)
                Reading(
                  intent,
                  w,
                  -i.toDouble(),
                  bare: intent == Intent.define,
                ),
              for (final (w, gap) in unlikely) Reading(intent, w, -gap),
            ],
      words.join(),
      misfit,
    );
    ears.controller
      ..add(const SpeechStarted())
      ..add(SpeechEnded(Float32List(0)));
    await settle();
  }

  /// Pretends that, while Ana is talking, there is a sound that differs from
  /// "stop" by [absence].
  Future<void> overhear(double absence) async {
    stopAbsence = absence;
    ears.controller.add(Overheard(Float32List(0)));
    await settle();
  }

  Future<void> settle() async {
    for (var i = 0; i < 40; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  Future<void> close() async {
    companion.dispose();
    await companion.history.close();
    await companion.dictionary.close();
  }
}
