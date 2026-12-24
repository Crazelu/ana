import 'dart:typed_data';

import 'package:flutter/services.dart';

/// Something Ana's ears noticed.
sealed class EarsEvent {
  const EarsEvent();
}

/// The microphone is open.
class EarsReady extends EarsEvent {
  const EarsReady();
}

/// Loudness, 0 to 1, about 30 times a second.
class EarsLevel extends EarsEvent {
  const EarsLevel(this.value);
  final double value;
}

class SpeechStarted extends EarsEvent {
  const SpeechStarted();
}

/// Someone finished talking. [logProbs] is null if it can't have been for Ana.
class SpeechEnded extends EarsEvent {
  const SpeechEnded(this.logProbs, {this.joined});
  final Float32List? logProbs;

  /// The same, for the utterances kept with [Ears.keep] and this one together.
  final Float32List? joined;
}

/// A second of sound from while Ana was talking, which may be the reader
/// telling her to stop.
class Overheard extends EarsEvent {
  const Overheard(this.logProbs);
  final Float32List logProbs;
}

/// Listening was ended from the notification.
class EarsStopped extends EarsEvent {
  const EarsStopped();
}

class EarsFailed extends EarsEvent {
  const EarsFailed(this.message);
  final String message;
}

/// The microphone, and the speech model behind it.
abstract interface class Ears {
  Stream<EarsEvent> get events;
  Future<bool> hasMicrophone();
  Future<bool> requestMicrophone();
  Future<void> openSettings();
  Future<void> start();
  Future<void> stop();

  /// While muted, everything is [Overheard] at most.
  Future<void> mute(bool muted);

  /// Has the last [utterances] transcribed again together with the next one.
  /// The model needs the letters around it to tell a C from "see".
  Future<void> keep(int utterances);
}

/// Talks to ListeningService.kt on Android, and to Listener.swift on iOS and
/// macOS.
class DeviceEars implements Ears {
  static const _methods = MethodChannel('ana/listener');
  static const _events = EventChannel('ana/listener/events');

  @override
  late final Stream<EarsEvent> events = _events.receiveBroadcastStream().map(
    (e) => _parse(e as Map<Object?, Object?>),
  );

  static EarsEvent _parse(Map<Object?, Object?> e) => switch (e['type']) {
    'ready' => const EarsReady(),
    'level' => EarsLevel(e['value']! as double),
    'started' => const SpeechStarted(),
    'ended' => SpeechEnded(
      e['logProbs'] as Float32List?,
      joined: e['joined'] as Float32List?,
    ),
    'overheard' => Overheard(e['logProbs']! as Float32List),
    'stopped' => const EarsStopped(),
    _ => EarsFailed(e['message'] as String? ?? 'Listening stopped'),
  };

  @override
  Future<bool> hasMicrophone() async =>
      await _methods.invokeMethod<bool>('hasMicrophone') ?? false;

  @override
  Future<bool> requestMicrophone() async =>
      await _methods.invokeMethod<bool>('requestMicrophone') ?? false;

  @override
  Future<void> openSettings() => _methods.invokeMethod('openSettings');

  @override
  Future<void> start() => _methods.invokeMethod('start');

  @override
  Future<void> stop() => _methods.invokeMethod('stop');

  @override
  Future<void> mute(bool muted) => _methods.invokeMethod('mute', muted);

  @override
  Future<void> keep(int utterances) =>
      _methods.invokeMethod('keep', utterances);

  /// Makes a bundled asset available as a file and returns its path.
  static Future<String> install(String asset) async =>
      (await _methods.invokeMethod<String>('install', asset))!;
}
