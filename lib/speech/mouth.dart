import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_tts/flutter_tts.dart';

import 'voice.dart';

/// Speaks out loud.
abstract interface class Mouth {
  /// Completes when [text] has been spoken or [hush] was called. [onProgress]
  /// receives how many characters have been reached. [pauses] are the offsets
  /// before which to pause, for voices that would rush on.
  Future<void> say(
    String text, {
    List<int> pauses = const [],
    void Function(int offset)? onProgress,
  });
  Future<void> hush();

  /// The voices to choose from, in no particular order.
  Future<List<Voice>> voices();

  /// The [Voice.id] of the reader's choice, or null for [bestVoice].
  String? get choice;
  Future<void> choose(String? id);

  /// Opens the device's settings where more voices can be downloaded, or as
  /// near to it as possible.
  Future<void> openVoiceSettings();
}

/// The device's own voice, restricted to ones that work offline.
class DeviceMouth implements Mouth {
  /// Remembers the reader's choice in [memory].
  DeviceMouth({required this.memory}) {
    // A better voice may have been downloaded in the meantime.
    AppLifecycleListener(
      onResume: () => _ready = _ready.then((_) => _chooseVoice()),
    );
  }

  static const _system = MethodChannel('ana/listener');

  final File memory;
  final FlutterTts _tts = FlutterTts();
  late Future<void> _ready = _prepare();
  Completer<void>? _speaking;
  void Function(int)? _onProgress;

  /// What is being said, to tell whether something else came in between.
  Object? _saying;
  Completer<void>? _pause;

  /// Apple's voices run on where Android's take a breath, most of all before
  /// a definition, as that starts in lower case.
  static bool get _runsOn => switch (defaultTargetPlatform) {
    TargetPlatform.iOS || TargetPlatform.macOS => true,
    _ => false,
  };

  /// Comes on top of the 0.3 seconds it takes to end one part and start the
  /// next. Together that is about as long as Android’s pauses.
  static const _breath = Duration(milliseconds: 100);

  @override
  String? choice;

  Future<void> _prepare() async {
    _tts
      ..setCompletionHandler(_finish)
      ..setCancelHandler(_finish)
      ..setErrorHandler((_) => _finish())
      ..setProgressHandler((_, _, end, _) => _onProgress?.call(end));
    await _tts.setLanguage('en-US');
    await _tts.setSpeechRate(0.46); // The normal pace is 0.5.
    try {
      if (await memory.exists()) choice = await memory.readAsString();
    } on FileSystemException {
      // The best voice will do.
    }
    await _chooseVoice();
  }

  Future<void> _chooseVoice() async {
    try {
      final voices = readVoices(await _tts.getVoices);
      // The reader's choice may have been deleted from the device.
      final voice =
          voices.where((v) => v.id == choice).firstOrNull ?? bestVoice(voices);
      if (voice == null) return;
      await _tts.setVoice({
        'name': voice.name,
        'locale': voice.locale,
        'identifier': ?voice.identifier,
      });
    } on PlatformException {
      // Some engines can't list voices; their default will do.
    }
  }

  @override
  Future<List<Voice>> voices() async {
    await _ready;
    try {
      return readVoices(await _tts.getVoices);
    } on PlatformException {
      return const [];
    }
  }

  @override
  Future<void> choose(String? id) async {
    await _ready;
    await hush();
    choice = id;
    await _chooseVoice();
    try {
      if (id != null) {
        await memory.writeAsString(id);
      } else if (await memory.exists()) {
        await memory.delete();
      }
    } on FileSystemException {
      // It still holds until Ana is closed.
    }
  }

  @override
  Future<void> openVoiceSettings() => _system.invokeMethod('openVoiceSettings');

  void _finish() {
    _onProgress = null;
    _speaking?.complete();
    _speaking = null;
  }

  @override
  Future<void> say(
    String text, {
    List<int> pauses = const [],
    void Function(int)? onProgress,
  }) async {
    await _ready;
    await hush();
    final saying = _saying = Object();
    final starts = [0, if (_runsOn) ...pauses];
    for (final (i, start) in starts.indexed) {
      if (i > 0) {
        final pause = _pause = Completer<void>();
        final timer = Timer(_breath, pause.complete);
        await pause.future;
        timer.cancel();
        if (!identical(_saying, saying)) return;
      }
      await _utter(
        text.substring(start, starts.elementAtOrNull(i + 1)),
        onProgress: (offset) => onProgress?.call(start + offset),
      );
      if (!identical(_saying, saying)) return;
    }
  }

  Future<void> _utter(String text, {void Function(int)? onProgress}) async {
    final speaking = _speaking = Completer<void>();
    _onProgress = onProgress;
    if (await _tts.speak(text) != 1) {
      if (identical(_speaking, speaking)) _finish();
      throw const MouthException();
    }
    // An engine that never reports back must not leave Ana deaf.
    await speaking.future.timeout(
      Duration(seconds: 8 + text.length ~/ 6),
      onTimeout: () {
        if (identical(_speaking, speaking)) _finish();
      },
    );
  }

  @override
  Future<void> hush() async {
    _saying = null;
    if (_pause case final pause? when !pause.isCompleted) pause.complete();
    final speaking = _speaking;
    if (speaking == null) return;
    await _tts.stop();
    // Wait for the engine to confirm, or that would be taken for the end of
    // whatever is said next.
    await speaking.future.timeout(
      const Duration(milliseconds: 300),
      onTimeout: () {},
    );
    if (identical(_speaking, speaking)) _finish();
  }
}

/// The device has no working speech engine.
class MouthException implements Exception {
  const MouthException();
}
