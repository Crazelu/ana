import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ana/companion.dart';
import 'package:ana/speech/ctc_decoder.dart';
import 'package:ana/speech/grammar.dart';
import 'package:ana/speech/lexicon.dart';
import 'package:ana/speech/voice.dart';
import 'package:ana/speech/recognizer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Read once, as they take a while and never change.
  final lexicon = Lexicon.parse(
    File('assets/dictionary/lexicon.txt').readAsBytesSync(),
  );
  final tokens = parseTokens(
    File('assets/speech/tokens.txt').readAsStringSync(),
  );
  final decoder = CtcDecoder(lexicon, tokens);

  /// Model output that spells [text], one confident token per two frames. The
  /// first token of [unclear] is just as likely to be the second.
  Float32List saying(String text, {(String, String)? unclear}) {
    final width = tokens.length;
    var rest = text.split(' ').map((w) => '\u2581$w').join();
    final path = <int>[width - 1];
    while (rest.isNotEmpty) {
      final token = Iterable<int>.generate(width - 1)
          .where((i) => rest.startsWith(tokens[i]))
          .reduce((a, b) => tokens[a].length >= tokens[b].length ? a : b);
      path.addAll([token, width - 1]);
      rest = rest.substring(tokens[token].length);
    }
    final out = Float32List(path.length * width)
      ..fillRange(0, path.length * width, math.log(0.05 / width));
    for (final (t, token) in path.indexed) {
      out[t * width + token] = math.log(0.95);
      if (unclear case (final said, final other) when tokens[token] == said) {
        out[t * width + token] = math.log(0.475);
        out[t * width + tokens.indexOf(other)] = math.log(0.475);
      }
    }
    return out;
  }

  test('Given Ana’s dictionary, '
      'When its words are counted, '
      'Then none are missing', () {
    // Given
    final dictionary = lexicon;

    // When
    final count = dictionary.length;

    // Then
    expect(count, greaterThan(280000));
  });

  test('Given the place of a word in the dictionary, '
      'When the word there is looked up, '
      'Then it is the same one', () {
    // Given
    final place = lexicon.indexOf('incredulous')!;

    // When
    final word = lexicon.word(place);

    // Then
    expect(word, 'incredulous');
  });

  for (final (word, kind) in [
    ('incredulous', WordClass.inBoth),
    ('vicissitudes', WordClass.inflected),
  ]) {
    test('Given "$word" is in the dictionary, '
        'When its class is looked up, '
        'Then it is ${kind.name}', () {
      // Given
      final place = lexicon.indexOf(word)!;

      // When
      final found = lexicon.classOf(place);

      // Then
      expect(found, kind);
    });
  }

  for (final text in ['incredul', 'zzzz']) {
    test('Given "$text" is not a word, '
        'When it is looked up, '
        'Then it has no place', () {
      // Given
      final noWord = text;

      // When
      final place = lexicon.indexOf(noWord);

      // Then
      expect(place, isNull);
    });
  }

  for (final text in [
    'incredulous',
    'incredulous meaning',
    'what does incredulous mean',
    'define incredulous',
    "what's the meaning of incredulous",
  ]) {
    test('Given nothing has been asked yet, '
        'When the reader says "$text", '
        'Then they want the definition', () {
      // Given
      const hasAnswer = false;

      // When
      final heard = decoder.decode(saying(text));

      // Then
      final reading = interpret(heard, hasAnswer: hasAnswer);
      expect(reading?.intent, Intent.define);
      expect(reading?.word, 'incredulous');
    });
  }

  for (final (text, intent) in [
    ('synonym', Intent.synonyms),
    ('synonyms', Intent.synonyms),
    ('use it in a sentence', Intent.example),
    ('example', Intent.example),
    ('another meaning', Intent.more),
    ('say that again', Intent.repeat),
    ('spell it', Intent.spell),
    ('no', Intent.wrongWord),
    ('stop', Intent.stop),
  ]) {
    test('Given Ana has answered, '
        'When the reader says "$text", '
        'Then it is about that answer', () {
      // Given
      const hasAnswer = true;

      // When
      final heard = decoder.decode(saying(text));

      // Then
      final reading = interpret(heard, hasAnswer: hasAnswer);
      expect(reading?.intent, intent);
      expect(reading?.word, isNull);
    });

    test('Given nothing has been asked yet, '
        'When the reader says "$text", '
        'Then it is not taken for a word', () {
      // Given
      const hasAnswer = false;

      // When
      final heard = decoder.decode(saying(text));

      // Then
      expect(interpret(heard, hasAnswer: hasAnswer)?.word, isNull);
    });
  }

  for (final (text, intent, word) in [
    ('define stop', Intent.define, 'stop'),
    ('synonyms for happy', Intent.synonyms, 'happy'),
    ('what does ad hoc mean', Intent.define, 'ad hoc'),
    ('define anna', Intent.define, 'anna'),
  ]) {
    test('Given Ana has answered, '
        'When the reader says "$text", '
        'Then it is about "$word" instead', () {
      // Given
      const hasAnswer = true;

      // When
      final heard = decoder.decode(saying(text));

      // Then
      final reading = interpret(heard, hasAnswer: hasAnswer);
      expect(reading?.intent, intent);
      expect(reading?.word, word);
    });
  }

  for (final (text, intent) in [
    ('hi ana', Intent.greet),
    ('hey ana', Intent.greet),
    ('hello ana', Intent.greet),
    ('hi anna', Intent.greet),
    ('hey anna', Intent.greet),
    ('hello anna', Intent.greet),
    ('ana', Intent.call),
    ('anna', Intent.call),
  ]) {
    test('Given nothing has been asked yet, '
        'When the reader says "$text", '
        'Then Ana knows she is meant', () {
      // Given
      const hasAnswer = false;

      // When
      final heard = decoder.decode(saying(text));

      // Then
      expect(interpret(heard, hasAnswer: hasAnswer)?.intent, intent);
    });
  }

  test('Given "arena" is said so that it could be "Ana", '
      'When it is decoded, '
      'Then it is the word', () {
    // Given
    final sound = saying('arena', unclear: ('\u2581are', '\u2581a'));

    // When
    final heard = decoder.decode(sound);

    // Then
    expect(heard.readings.first.word, 'arena');
    expect(heard.readings.map((r) => r.intent), contains(Intent.call));
  });

  for (final (text, reading, misfit) in [
    ('hello and how was your day', const Reading(Intent.greet, null, 0), 0.9),
    ('oh no', const Reading(Intent.wrongWord, null, 0), 0.8),
  ]) {
    test('Given "$text" comes close to a ${reading.intent.name}, '
        'When Ana decides what it means, '
        'Then it is not for her', () {
      // Given
      final heard = Decoding([reading], text, misfit);

      // When
      final meant = interpret(heard, hasAnswer: true);

      // Then
      expect(meant, isNull);
    });
  }

  test('Given Ana has not been asked anything, '
      'When the reader says "let me spell it", '
      'Then they want to spell', () {
    // Given
    const hasAnswer = false;

    // When
    final heard = decoder.decode(saying('let me spell it'));

    // Then
    expect(interpret(heard, hasAnswer: hasAnswer)?.intent, Intent.dictate);
  });

  test('Given speech that sounds like a misspelled word, '
      'When it is decoded, '
      'Then it becomes the real word', () {
    // Given
    final sound = saying('lachrimose');

    // When
    final heard = decoder.decode(sound);

    // Then
    expect(heard.readings.first.word, 'lachrymose');
  });

  for (final (name, sound) in [
    for (final chatter in [
      'the train was late again this morning',
      'did you remember to buy milk on the way home',
      'yeah i know right',
      'okay',
      'yeah',
      'hello',
      'hello anna how was your day',
    ])
      ('"$chatter"', saying(chatter)),
    (
      'silence',
      Float32List.fromList([
        for (var frame = 0; frame < 20; frame++)
          for (var t = 1; t <= tokens.length; t++) t < tokens.length ? -12 : 0,
      ]),
    ),
    ('no sound at all', Float32List(0)),
  ]) {
    test('Given $name, '
        'When it is decoded, '
        'Then it is not for Ana', () {
      // Given
      final overheard = sound;

      // When
      final heard = decoder.decode(overheard);

      // Then
      expect(interpret(heard, hasAnswer: true), isNull);
    });
  }

  for (final text in [
    'e n t h r a l l e d',
    'e n t h r a double l e d',
    'spell e and t age are a l l e d',
    'what does e n t h r a l l e d mean',
    'no e n t h r a l l e d',
  ]) {
    test('Given the reader says "$text", '
        'When it is decoded, '
        'Then it spells enthralled', () {
      // Given
      final sound = saying(text);

      // When
      final spelling = decoder.decode(sound).spelling!;

      // Then
      expect(spelling.likely, isTrue);
      expect(spelling.letters, 'enthralled');
      expect(spelling.words.first, 'enthralled');
      expect(spelling.wordMisfit, lessThan(1));
      expect(spelling.corrects, text.startsWith('no'));
    });
  }

  for (final (text, letters) in [('e n t h r', 'enthr'), ('b', 'b')]) {
    test('Given the reader spells only "$text", '
        'When it is decoded, '
        'Then it is a spelling already', () {
      // Given
      final sound = saying(text);

      // When
      final heard = decoder.decode(sound);

      // Then
      expect(isSpelling(heard), isTrue);
      expect(heard.spelling!.letters, letters);
    });
  }

  for (final text in [
    'incredulous',
    'what does incredulous mean',
    'what does volcano mean',
    'volcano',
    'gaunt',
    'synonym',
    'spell it',
    'you and i are the only ones here',
    'did you remember to buy milk on the way home',
  ]) {
    test('Given someone says "$text", '
        'When it is decoded, '
        'Then it is not a spelling', () {
      // Given
      final sound = saying(text);

      // When
      final heard = decoder.decode(sound);

      // Then
      expect(isSpelling(heard), isFalse);
    });
  }

  for (final (text, could) in [('see oh', true), ('gaunt', false)]) {
    test('Given "$text" was heard, '
        'When letters are looked for in it, '
        'Then there ${could ? 'may be some' : 'are none'}', () {
      // Given
      final heard = text;

      // When
      final letters = maybeLetters(heard);

      // Then
      expect(letters, could);
    });
  }

  for (final (name, sound, found) in [
    ('"stop"', saying('stop'), true),
    ('"stop" amid other words', saying('filled with stop wonder'), true),
    ('other words', saying('filled with wonder'), false),
    ('no sound at all', Float32List(0), false),
  ]) {
    test('Given $name, '
        'When "stop" is looked for in it, '
        'Then it is ${found ? 'there' : 'absent'}', () {
      // Given
      final overheard = sound;

      // When
      final absence = decoder.absence(overheard, 'stop');

      // Then
      expect(absence, found ? lessThan(0.1) : greaterThan(3));
    });
  }

  test('Given an Android phone with all kinds of voices, '
      'When they are read, '
      'Then the English ones that work offline are left', () {
    // Given
    Map<String, String> android(
      String name,
      String locale,
      String quality, {
      bool online = false,
    }) => {
      'name': name,
      'locale': locale,
      'quality': quality,
      'network_required': online ? '1' : '0',
    };
    final installed = [
      android('cloud', 'en-US', 'very high', online: true),
      android('french', 'fr-FR', 'very high'),
      android('british', 'en-GB', 'high'),
      android('american', 'en-US', 'high'),
    ];

    // When
    final voices = readVoices(installed);

    // Then
    expect(voices.map((v) => v.name), ['british', 'american']);
    expect(bestVoice(voices)?.name, 'american');
  });

  test('Given a phone without voices, '
      'When they are read, '
      'Then there is no best one', () {
    // Given
    const Object? installed = null;

    // When
    final voices = readVoices(installed);

    // Then
    expect(voices, isEmpty);
    expect(bestVoice(voices), isNull);
  });

  group('Given an iPhone', () {
    Map<String, String> apple(String name, String quality, [String? id]) => {
      'name': name,
      'locale': 'en-US',
      'quality': quality,
      'identifier': id ?? 'com.apple.voice.$name',
    };

    test('with a novelty voice, '
        'When its voices are read, '
        'Then that one is left out', () {
      // Given
      final installed = [
        apple('Cellos', 'default', 'com.apple.speech.synthesis.voice.Cellos'),
        apple('Samantha', 'default'),
      ];

      // When
      final voices = readVoices(installed);

      // Then
      expect(voices.map((v) => v.name), ['Samantha']);
    });

    final plain = apple('Samantha', 'default');
    final siri = apple('Nicky', 'default', 'com.apple.ttsbundle.siri_Nicky');
    final enhanced = apple('Zoe (Enhanced)', 'enhanced');
    final premium = apple('Ava (Premium)', 'premium');
    for (final (name, installed, best) in [
      ('a plain voice', [plain], 'Samantha'),
      ('Siri’s voice as well', [plain, siri], 'Nicky'),
      ('an enhanced voice as well', [plain, siri, enhanced], 'Zoe'),
      ('a premium voice as well', [plain, siri, enhanced, premium], 'Ava'),
    ]) {
      test('with $name, '
          'When the best is chosen, '
          'Then it is $best', () {
        // Given
        final voices = readVoices(installed);

        // When
        final chosen = bestVoice(voices);

        // Then
        expect(chosen?.shortName, best);
      });
    }
  });
}
