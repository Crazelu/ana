import 'dart:async';
import 'dart:io';

import 'package:ana/speech/mouth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Ana's mouth on a pretend phone, whose speech engine takes 20 ms to say
/// whatever it is given.
class PretendPhone {
  PretendPhone(TargetPlatform platform) {
    debugDefaultTargetPlatformOverride = platform;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    _messenger.setMockMethodCallHandler(_channel, (call) async {
      switch (call.method) {
        case 'speak':
          final args = call.arguments;
          final part = (args is Map ? args['text'] : args) as String;
          spoken.add(part);
          times.add(_clock.elapsed);
          Timer(const Duration(milliseconds: 20), () async {
            await _tell('speak.onProgress', {
              'text': part,
              'start': '0',
              'end': '${part.length}',
              'word': part,
            });
            await _tell('speak.onComplete');
            _finished++;
          });
        case 'getVoices':
          return <Object>[];
      }
      return 1;
    });
  }

  static const _channel = MethodChannel('flutter_tts');
  final _messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  final _clock = Stopwatch()..start();

  final mouth = DeviceMouth(
    memory: File('${Directory.systemTemp.path}/no-such-voice'),
  );

  /// What the engine was asked to say, and when.
  final spoken = <String>[];
  final times = <Duration>[];
  int _finished = 0;

  /// Waits until Ana takes her first breath.
  Future<void> firstPause() async {
    while (_finished == 0) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  }

  Future<void> _tell(String event, [Object? details]) =>
      _messenger.handlePlatformMessage(
        _channel.name,
        _channel.codec.encodeMethodCall(MethodCall(event, details)),
        (_) {},
      );
}

void main() {
  const text = 'Wry: adjective. dryly funny.';
  const pauses = [5, 16];

  test('Given an iPhone, '
      'When Ana says something with pauses, '
      'Then she takes a breath at each', () async {
    // Given
    final phone = PretendPhone(TargetPlatform.iOS);

    // When
    await phone.mouth.say(text, pauses: pauses);

    // Then
    expect(phone.spoken, ['Wry: ', 'adjective. ', 'dryly funny.']);
    for (final i in [1, 2]) {
      expect(
        (phone.times[i] - phone.times[i - 1]).inMilliseconds,
        greaterThan(110),
      );
    }
  });

  test('Given an iPhone, '
      'When Ana says something with pauses, '
      'Then her progress is that in the whole text', () async {
    // Given
    final phone = PretendPhone(TargetPlatform.iOS);
    final reached = <int>[];

    // When
    await phone.mouth.say(text, pauses: pauses, onProgress: reached.add);

    // Then
    expect(reached, [...pauses, text.length]);
  });

  test('Given an Android phone, whose voice pauses by itself, '
      'When Ana says something with pauses, '
      'Then she says it in one go', () async {
    // Given
    final phone = PretendPhone(TargetPlatform.android);

    // When
    await phone.mouth.say(text, pauses: pauses);

    // Then
    expect(phone.spoken, [text]);
  });

  test('Given Ana is taking a breath, '
      'When she is told to stop, '
      'Then she stops at once and leaves the rest unsaid', () async {
    // Given
    final phone = PretendPhone(TargetPlatform.iOS);
    final saying = phone.mouth.say(text, pauses: pauses);
    await phone.firstPause();
    expect(phone.spoken, hasLength(1));

    // When
    final stopping = Stopwatch()..start();
    await phone.mouth.hush();
    await saying;
    stopping.stop();
    await Future<void>.delayed(const Duration(milliseconds: 300));

    // Then
    expect(stopping.elapsedMilliseconds, lessThan(60));
    expect(phone.spoken, hasLength(1));
  });

  test('Given Ana was stopped while taking a breath, '
      'When she is given something else to say, '
      'Then she says it', () async {
    // Given
    final phone = PretendPhone(TargetPlatform.iOS);
    final saying = phone.mouth.say(text, pauses: pauses);
    await phone.firstPause();
    await phone.mouth.hush();
    await saying;

    // When
    await phone.mouth.say('Go ahead, spell it.');

    // Then
    expect(phone.spoken, ['Wry: ', 'Go ahead, spell it.']);
  });

  test('Given Ana is taking a breath, '
      'When she is given something else to say, '
      'Then that takes over', () async {
    // Given
    final phone = PretendPhone(TargetPlatform.iOS);
    final first = phone.mouth.say(text, pauses: pauses);
    await phone.firstPause();

    // When
    await phone.mouth.say('Gaunt: adjective.', pauses: [7]);
    await first;

    // Then
    expect(phone.spoken, ['Wry: ', 'Gaunt: ', 'adjective.']);
  });
}
