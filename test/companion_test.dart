import 'dart:async';
import 'dart:typed_data';

import 'package:ana/companion.dart';
import 'package:ana/phrasing.dart';
import 'package:ana/speech/ctc_decoder.dart';
import 'package:ana/speech/grammar.dart';
import 'package:ana_listener/ana_listener.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

void main() {
  /// Ana is awake, and nothing has been asked yet.
  Future<Bench> listening() async {
    final bench = await Bench.open();
    addTearDown(bench.close);
    return bench;
  }

  /// Ana has just said what the first of [words] means. The others are what
  /// else it sounded like.
  Future<Bench> defined(List<String> words) async {
    final bench = await listening();
    await bench.hear(Intent.define, words);
    return bench;
  }

  /// Ana is in the middle of saying what [word] means.
  Future<Bench> speaking(String word) async {
    final bench = await listening();
    bench.mouth.hold = Completer();
    await bench.hear(Intent.define, [word]);
    return bench;
  }

  Future<Bench> paused() async {
    final bench = await listening();
    await bench.companion.pause();
    return bench;
  }

  test('Given the microphone is allowed, '
      'When Ana wakes, '
      'Then she listens', () async {
    // Given
    final bench = await paused();
    bench.ears.allowed = true;

    // When
    await bench.companion.wake();

    // Then
    expect(bench.phase, Phase.listening);
    expect(bench.ears.running, isTrue);
  });

  test('Given Ana is listening, '
      'When the reader says a word, '
      'Then she reads what it means and remembers it', () async {
    // Given
    final bench = await listening();

    // When
    await bench.hear(Intent.define, ['incredulous', 'credulous']);

    // Then
    expect(
      bench.said.single,
      'Incredulous: adjective. '
      'not disposed or willing to believe; unbelieving.',
    );
    expect(bench.mouth.parts, [
      'Incredulous:',
      'adjective.',
      'not disposed or willing to believe; unbelieving.',
    ], reason: 'she pauses around the part of speech');
    expect(bench.phase, Phase.listening);
    expect(bench.remembered, ['incredulous']);
  });

  test('Given Ana is listening, '
      'When the reader says an inflected word, '
      'Then she defines its base', () async {
    // Given
    final bench = await listening();

    // When
    await bench.hear(Intent.define, ['vicissitudes']);

    // Then
    expect(
      bench.said.single,
      startsWith('Vicissitudes, from vicissitude: noun.'),
    );
    expect(bench.mouth.parts.take(2), [
      'Vicissitudes, from vicissitude:',
      'noun.',
    ]);
    expect(bench.remembered, ['vicissitude']);
  });

  for (final (word, request, intent, answer, beforePause) in [
    (
      'incredulous',
      'synonym',
      Intent.synonyms,
      equals('Close in meaning to incredulous: unbelieving, or skeptical.'),
      'Close in meaning to incredulous:',
    ),
    (
      'incredulous',
      'another meaning',
      Intent.more,
      startsWith('It can also mean: Not credulous'),
      'It can also mean:',
    ),
    (
      'incredulous',
      'spell it',
      Intent.spell,
      contains('I, N, C, R'),
      'Incredulous:',
    ),
    (
      'gaunt',
      'example',
      Intent.example,
      equals(
        'For example: a nightmare population of gaunt men and skeletal boys.',
      ),
      'For example:',
    ),
  ]) {
    test('Given Ana has defined $word, '
        'When the reader says "$request", '
        'Then she answers about the same word', () async {
      // Given
      final bench = await defined([word]);

      // When
      await bench.hear(intent);

      // Then
      expect(bench.said.last, answer);
      expect(bench.mouth.parts.first, beforePause);
      expect(bench.phase, Phase.listening);
      expect(bench.remembered, [word]);
    });
  }

  test('Given Ana has read another meaning, '
      'When the reader says "say that again", '
      'Then she repeats that meaning', () async {
    // Given
    final bench = await defined(['incredulous']);
    await bench.hear(Intent.more);

    // When
    await bench.hear(Intent.repeat);

    // Then
    expect(bench.said, hasLength(3));
    expect(bench.said.last, startsWith('It can also mean: Not credulous'));
  });

  test('Given Ana has read one meaning of a word, '
      'When the reader says "synonym", '
      'Then the synonyms are for that meaning', () async {
    // Given
    final bench = await defined(['sanguine']);

    // When
    await bench.hear(Intent.synonyms);

    // Then
    expect(bench.said.last, 'Another word for sanguine is sanguineous.');
  });

  test('Given the meaning Ana has read has no synonyms, '
      'When the reader says "synonym", '
      'Then she says that they are for another meaning', () async {
    // Given
    final bench = await defined(['goose']);

    // When
    await bench.hear(Intent.synonyms);

    // Then
    expect(bench.said.last, startsWith('For another meaning of goose: bozo'));
  });

  final replies = [for (final greeting in greetings) greeting.text];

  for (final intent in [Intent.greet, Intent.call]) {
    test('Given Ana is listening, '
        'When she hears a ${intent.name}, '
        'Then she answers and goes on listening', () async {
      // Given
      final bench = await listening();

      // When
      await bench.hear(intent);

      // Then
      expect(bench.said.single, isIn(replies));
      expect(bench.phase, Phase.listening);
      expect(bench.ears.muted, isFalse);
      expect(bench.companion.answer, isNull);
      expect(bench.remembered, isEmpty);
    });
  }

  test('Given Ana is listening, '
      'When she is greeted again and again, '
      'Then she never answers the same way twice in a row', () async {
    // Given
    final bench = await listening();

    // When
    for (var i = 0; i < 30; i++) {
      await bench.hear(Intent.greet);
    }

    // Then
    expect(bench.said, hasLength(30));
    for (var i = 1; i < 30; i++) {
      expect(bench.said[i], isNot(bench.said[i - 1]));
    }
  });

  test('Given Ana has defined a word, '
      'When she is greeted, '
      'Then the definition stays as it is', () async {
    // Given
    final bench = await defined(['gaunt']);
    final answer = bench.companion.answer!;
    final moves = <int>[];
    bench.companion.progress.addListener(
      () => moves.add(bench.companion.progress.value),
    );

    // When
    await bench.hear(Intent.greet);

    // Then
    expect(bench.said.last, isIn(replies));
    expect(bench.companion.spoken.value, bench.said.last.length);
    expect(bench.companion.answer, same(answer));
    expect(bench.companion.progress.value, answer.speech.text.length);
    expect(moves, isEmpty);
    expect(bench.remembered, ['gaunt']);
  });

  test('Given Ana was greeted after defining a word, '
      'When the reader says "synonym", '
      'Then it is about that word', () async {
    // Given
    final bench = await defined(['happy']);
    await bench.hear(Intent.greet);

    // When
    await bench.hear(Intent.synonyms);

    // Then
    expect(bench.said.last, contains('happy'));
    expect(bench.said.last, isNot(isIn(replies)));
  });

  test('Given Ana is making out a greeting, '
      'When the reader speaks on, '
      'Then she lets them finish', () async {
    // Given
    final bench = await listening();
    final thinking = bench.thinking = Completer();
    await bench.hear(Intent.greet);

    // When
    bench.ears.controller.add(const SpeechStarted());
    thinking.complete();
    await bench.settle();

    // Then
    expect(bench.said, isEmpty);
    expect(bench.phase, Phase.hearing);
  });

  test('Given Ana is listening, '
      'When a voice is tried out, '
      'Then she introduces herself, with a pause', () async {
    // Given
    final bench = await listening();

    // When
    await bench.companion.tryVoice(null);

    // Then
    expect(bench.mouth.parts.first, 'Hi, I’m Ana.');
  });

  test('Given Ana has misheard a word but had a second guess, '
      'When the reader says "no", '
      'Then she defines the second guess', () async {
    // Given
    final bench = await defined(['enter', 'enthrone']);

    // When
    await bench.hear(Intent.wrongWord);

    // Then
    expect(bench.said.last, startsWith('Enthrone'));
    expect(bench.remembered, ['enthrone']);
  });

  test('Given Ana has misheard a word and had no other guess, '
      'When the reader says "no", '
      'Then she defines one that sounds the same', () async {
    // Given
    final bench = await defined(['rye']);

    // When
    await bench.hear(Intent.wrongWord);

    // Then
    expect(bench.said.last, startsWith('Wry: adjective. humorously sarcastic'));
    expect(bench.remembered, ['wry']);
  });

  test('Given all of Ana’s guesses were wrong, '
      'When the reader says "no", '
      'Then she admits it and forgets the word', () async {
    // Given
    final bench = await defined(['rye']);
    await bench.hear(Intent.wrongWord);

    // When
    await bench.hear(Intent.wrongWord);

    // Then
    expect(bench.said.last, contains('out of guesses'));
    expect(bench.remembered, isEmpty);
    expect(bench.companion.answer, isNull);
  });

  test('Given Ana is listening, '
      'When a word could well have been another, '
      'Then she offers the other', () async {
    // Given
    final bench = await listening();

    // When
    await bench.hear(Intent.define, ['wry', 'rye', 'wryly']);

    // Then
    final answer = bench.companion.answer!;
    expect(answer.soundsLike, contains('rye'));
    expect(answer.soundsLike, isNot(contains('wryly')));
    expect(answer.doubts, answer.soundsLike.length);
  });

  test('Given Ana is listening, '
      'When a word is unlikely to have been another, '
      'Then she has no doubts', () async {
    // Given
    final bench = await listening();

    // When
    await bench.hear(Intent.define, ['gaunt'], 0, const [('gone', 20)]);

    // Then
    expect(bench.companion.answer!.soundsLike, ['gone']);
    expect(bench.companion.answer!.doubts, 0);
  });

  for (final (sound, make) in <(String, Future<void> Function(Bench))>[
    ('chatter', (bench) => bench.hear(Intent.define, ['funny'], 0.9)),
    ('an everyday word', (bench) => bench.hear(Intent.define, ['okay'])),
    ('a follow-up to nothing', (bench) => bench.hear(Intent.synonyms)),
    ('"no" to nothing', (bench) => bench.hear(Intent.wrongWord)),
    (
      'a sound that is no speech',
      (bench) {
        bench.ears.controller
          ..add(const SpeechStarted())
          ..add(const SpeechEnded(null));
        return bench.settle();
      },
    ),
  ]) {
    test('Given nothing has been asked yet, '
        'When Ana hears $sound, '
        'Then she stays quiet', () async {
      // Given
      final bench = await listening();

      // When
      await make(bench);

      // Then
      expect(bench.said, isEmpty);
      expect(bench.phase, Phase.listening);
    });
  }

  test('Given Ana is listening, '
      'When she starts to speak, '
      'Then she is deaf to herself', () async {
    // Given
    final bench = await listening();
    bench.mouth.hold = Completer();

    // When
    await bench.hear(Intent.define, ['gaunt']);

    // Then
    expect(bench.phase, Phase.speaking);
    expect(bench.ears.muted, isTrue);
  });

  test('Given Ana is speaking, '
      'When she is tapped, '
      'Then she stops and listens', () async {
    // Given
    final bench = await speaking('gaunt');

    // When
    await bench.companion.poke();

    // Then
    expect(bench.phase, Phase.listening);
    expect(bench.ears.muted, isFalse);
    expect(bench.said, hasLength(1));
  });

  test('Given Ana is speaking, '
      'When someone says "stop", '
      'Then she stops and still shows the word', () async {
    // Given
    final bench = await speaking('gaunt');

    // When
    await bench.overhear(0);

    // Then
    expect(bench.phase, Phase.listening);
    expect(bench.ears.muted, isFalse);
    expect(bench.companion.answer!.entry.word, 'gaunt');
  });

  test('Given Ana is speaking, '
      'When someone says something else, '
      'Then she goes on', () async {
    // Given
    final bench = await speaking('gaunt');

    // When
    await bench.overhear(6);

    // Then
    expect(bench.phase, Phase.speaking);
  });

  test('Given Ana is speaking, '
      'When one "stop" is noticed several times, '
      'Then she stops once', () async {
    // Given
    final bench = await speaking('gaunt');
    bench.stopAbsence = 0;

    // When
    for (var i = 0; i < 3; i++) {
      bench.ears.controller.add(Overheard(Float32List(0)));
    }
    await bench.settle();

    // Then
    expect(bench.phase, Phase.listening);
    expect(bench.said, hasLength(1));
  });

  test('Given Ana has finished speaking, '
      'When a late "stop" arrives, '
      'Then she keeps listening', () async {
    // Given
    final bench = await defined(['gaunt']);

    // When
    await bench.overhear(0);

    // Then
    expect(bench.phase, Phase.listening);
  });

  test('Given Ana is saying the word "stop" herself, '
      'When she hears it, '
      'Then she goes on', () async {
    // Given
    final bench = await speaking('stop');

    // When
    await bench.overhear(0);

    // Then
    expect(bench.phase, Phase.speaking);
  });

  for (final (text, resemblance, limit) in [
    ('a chisel of steel', 'something like "stop"', lessThan(1)),
    ('a stone wall', 'something very like "stop"', lessThan(0)),
    ('very thin', 'nothing like "stop"', equals(3)),
  ]) {
    test('Given Ana is about to say "$text", '
        'When it is compared with "stop", '
        'Then it counts as $resemblance', () {
      // Given
      final saying = text;

      // When
      final strictness = stopLimit(saying);

      // Then
      expect(strictness, limit);
    });
  }

  test('Given Ana is listening, '
      'When she is tapped, '
      'Then she closes the microphone', () async {
    // Given
    final bench = await listening();

    // When
    await bench.companion.poke();

    // Then
    expect(bench.phase, Phase.paused);
    expect(bench.ears.running, isFalse);
  });

  test('Given Ana is listening, '
      'When listening is ended from the notification, '
      'Then she is paused', () async {
    // Given
    final bench = await listening();

    // When
    bench.ears.controller.add(const EarsStopped());
    await bench.settle();

    // Then
    expect(bench.phase, Phase.paused);
  });

  test('Given Ana is paused, '
      'When she is tapped, '
      'Then she listens again', () async {
    // Given
    final bench = await paused();

    // When
    await bench.companion.poke();

    // Then
    expect(bench.phase, Phase.listening);
  });

  test('Given Ana is paused, '
      'When a word is picked on screen, '
      'Then she reads it and stays paused', () async {
    // Given
    final bench = await paused();

    // When
    await bench.companion.ask('gaunt');

    // Then
    expect(bench.said.single, startsWith('Gaunt'));
    expect(bench.phase, Phase.paused);
  });

  test('Given Ana is listening, '
      'When a word is typed, '
      'Then she shows it without reading it out', () async {
    // Given
    final bench = await listening();

    // When
    final found = await bench.companion.look(' Gaunt ');

    // Then
    expect(found, isTrue);
    expect(bench.companion.answer!.entry.word, 'gaunt');
    expect(bench.said, isEmpty);
    expect(bench.phase, Phase.listening);
    expect(bench.remembered, ['gaunt']);
  });

  test('Given a typed word is showing, '
      'When the reader says "synonym", '
      'Then Ana answers about that word', () async {
    // Given
    final bench = await listening();
    await bench.companion.look('gaunt');

    // When
    await bench.hear(Intent.synonyms);

    // Then
    expect(bench.said.single, contains('gaunt'));
  });

  test('Given a typed word is showing, '
      'When the reader asks for it out loud, '
      'Then Ana reads it', () async {
    // Given
    final bench = await listening();
    await bench.companion.look('gaunt');

    // When
    await bench.companion.readAloud();

    // Then
    expect(bench.said.single, startsWith('Gaunt'));
  });

  for (final typed in ['gauntt', '']) {
    test('Given a word is showing, '
        'When "$typed" is typed, '
        'Then nothing is found and the word stays', () async {
      // Given
      final bench = await listening();
      await bench.companion.look('gaunt');

      // When
      final found = await bench.companion.look(typed);

      // Then
      expect(found, isFalse);
      expect(bench.companion.answer!.entry.word, 'gaunt');
    });
  }

  test('Given Ana is reading a word out, '
      'When another is typed, '
      'Then she stops and listens', () async {
    // Given
    final bench = await listening();
    bench.mouth.hold = Completer();
    final talking = bench.companion.ask('gaunt');
    await bench.settle();

    // When
    await bench.companion.look('wry');
    await talking;

    // Then
    expect(bench.companion.answer!.entry.word, 'wry');
    expect(bench.phase, Phase.listening);
    expect(bench.ears.muted, isFalse);
    expect(bench.said, hasLength(1));
  });

  test('Given Ana is paused, '
      'When a word is typed, '
      'Then she shows it and stays paused', () async {
    // Given
    final bench = await paused();

    // When
    await bench.companion.look('gaunt');

    // Then
    expect(bench.companion.answer!.entry.word, 'gaunt');
    expect(bench.phase, Phase.paused);
    expect(bench.said, isEmpty);
  });

  for (final (typed, outcome, matches) in [
    ('incredulou', 'the whole word is offered', contains('incredulous')),
    (
      'Gaunt',
      'the word itself comes first',
      predicate<List<String>>((words) => words.first == 'gaunt'),
    ),
    ('g', 'it is too short to offer any', isEmpty),
    ('zzqx', 'there are none to offer', isEmpty),
  ]) {
    test('Given the dictionary is open, '
        'When "$typed" has been typed, '
        'Then $outcome', () async {
      // Given
      final dictionary = (await listening()).companion.dictionary;

      // When
      final words = await dictionary.startingWith(typed);

      // Then
      expect(words, matches);
    });
  }

  test('Given the microphone is not allowed, '
      'When Ana wakes, '
      'Then she needs it', () async {
    // Given
    final bench = await paused();
    bench.ears.allowed = false;

    // When
    await bench.companion.wake();

    // Then
    expect(bench.phase, Phase.needsMicrophone);
  });

  test('Given Ana needs the microphone, '
      'When the reader refuses, '
      'Then she points to the settings', () async {
    // Given
    final bench = await paused();
    bench.ears.allowed = false;
    await bench.companion.wake();

    // When
    await bench.companion.allowMicrophone();

    // Then
    expect(bench.phase, Phase.needsMicrophone);
    expect(bench.companion.notice, contains('Settings'));
  });

  test('Given Ana needs the microphone, '
      'When the reader allows it, '
      'Then she listens', () async {
    // Given
    final bench = await paused();
    bench.ears.allowed = false;
    await bench.companion.wake();

    // When
    bench.ears.allowed = true;
    await bench.companion.allowMicrophone();

    // Then
    expect(bench.phase, Phase.listening);
  });

  test('Given two words have been asked for, '
      'When the older one is asked for again, '
      'Then it comes first and is counted twice', () async {
    // Given
    final bench = await listening();
    await bench.companion.ask('gaunt');
    // Apart, as readers do.
    await Future<void>.delayed(const Duration(milliseconds: 2));
    await bench.companion.ask('wry');
    await Future<void>.delayed(const Duration(milliseconds: 2));

    // When
    await bench.companion.ask('gaunt');

    // Then
    expect(bench.companion.history.words.map((w) => (w.word, w.count)), [
      ('gaunt', 2),
      ('wry', 1),
    ]);
  });

  test('Given two words have been asked for, '
      'When one is removed, '
      'Then only the other is left', () async {
    // Given
    final bench = await listening();
    await bench.companion.ask('gaunt');
    await bench.companion.ask('wry');
    final history = bench.companion.history;

    // When
    await history.remove(history.words.firstWhere((w) => w.word == 'gaunt'));

    // Then
    expect(bench.remembered, ['wry']);
  });

  test('Given a word asked for twice has been removed, '
      'When it is restored, '
      'Then it is back where it was, with its count', () async {
    // Given
    final bench = await listening();
    await bench.companion.ask('wry');
    await Future<void>.delayed(const Duration(milliseconds: 2));
    await bench.companion.ask('gaunt');
    await bench.companion.ask('gaunt');
    final history = bench.companion.history;
    final gaunt = history.words.first;
    await history.remove(gaunt);

    // When
    await history.restore(gaunt);

    // Then
    expect(history.words.map((w) => (w.word, w.count)), [
      ('gaunt', 2),
      ('wry', 1),
    ]);
  });

  /// Letters heard so far, and the words they could make.
  Decoding letters(
    String letters, {
    List<String> words = const [],
    double wordMisfit = 0.2,
    bool corrects = false,
  }) => Decoding(
    const [],
    letters.split('').join(' '),
    double.infinity,
    spelling: Spelling(
      letters,
      0.2,
      words: words,
      wordMisfit: words.isEmpty ? double.infinity : wordMisfit,
      corrects: corrects,
    ),
  );

  /// A sound that may be a word or a misheard letter.
  Decoding ambiguous(String word) =>
      Decoding([Reading(Intent.define, word, 0, bare: true)], word, 0);

  /// The reader spells [word] in one go, and Ana answers.
  Future<void> spell(Bench bench, String word, {bool corrects = false}) async {
    await bench.hearLetters(letters(word, words: [word], corrects: corrects));
    await bench.noMoreLetters();
  }

  test('Given Ana is listening, '
      'When the reader spells the start of a word, '
      'Then she shows the letters and waits for more', () async {
    // Given
    final bench = await listening();

    // When
    await bench.hearLetters(letters('enth'));

    // Then
    expect(bench.companion.spelling, 'enth');
    expect(bench.ears.kept, 1);
    expect(bench.said, isEmpty);
  });

  test('Given the start of a word has been spelled, '
      'When the rest follows, '
      'Then the pieces are joined, and more could still come', () async {
    // Given
    final bench = await listening();
    await bench.hearLetters(letters('enth'));

    // When
    await bench.hearLetters(
      Decoding.nothing, // What the second piece means on its own.
      letters('enthralled', words: ['enthralled', 'inthralled']),
    );

    // Then
    expect(bench.companion.spelling, 'enthralled');
    expect(bench.said, isEmpty);
  });

  test('Given a word has been spelled in two pieces, '
      'When no more letters come, '
      'Then Ana defines it', () async {
    // Given
    final bench = await listening();
    await bench.hearLetters(letters('enth'));
    await bench.hearLetters(
      Decoding.nothing,
      letters('enthralled', words: ['enthralled', 'inthralled']),
    );

    // When
    await bench.noMoreLetters();

    // Then
    expect(bench.said.single, startsWith('Enthralled: adjective.'));
    expect(bench.companion.answer!.soundsLike, ['inthralled']);
    expect(bench.companion.spelling, isNull);
    expect(bench.ears.kept, 0);
  });

  test('Given Ana is listening, '
      'When she hears "see", '
      'Then she waits, as it may be a C', () async {
    // Given
    final bench = await listening();

    // When
    await bench.hearLetters(ambiguous('see'));

    // Then
    expect(bench.said, isEmpty);
  });

  test('Given Ana has heard "see", '
      'When letters follow, '
      'Then it was a C', () async {
    // Given
    final bench = await listening();
    await bench.hearLetters(ambiguous('see'));

    // When
    await bench.hearLetters(
      Decoding.nothing,
      letters('coterie', words: ['coterie']),
    );
    await bench.noMoreLetters();

    // Then
    expect(bench.said.single, startsWith('Coterie'));
  });

  test('Given Ana has heard "see", '
      'When no letters follow, '
      'Then it was the word', () async {
    // Given
    final bench = await listening();
    await bench.hearLetters(ambiguous('see'));

    // When
    await bench.noMoreLetters();

    // Then
    expect(bench.said.single, startsWith('See'));
  });

  test('Given the start of a word has been spelled, '
      'When letters are misheard as words, '
      'Then Ana goes on collecting', () async {
    // Given
    final bench = await listening();
    await bench.hearLetters(letters('enth', words: ['tenth']));

    // When
    await bench.hearLetters(ambiguous('see'));
    await bench.hearLetters(ambiguous('elf'));

    // Then
    expect(bench.said, isEmpty);
    expect(bench.companion.spelling, 'enth');
    expect(bench.ears.kept, 3);
  });

  test('Given the start of a word has been spelled, '
      'When more letters sound like "Ana", '
      'Then she goes on collecting', () async {
    // Given
    final bench = await listening();
    await bench.hearLetters(letters('enth', words: ['tenth']));

    // When
    await bench.hear(Intent.call);

    // Then
    expect(bench.said, isEmpty);
    expect(bench.companion.spelling, 'enth');
    expect(bench.ears.kept, 2);
  });

  test('Given letters have been misheard as words, '
      'When the last ones make sense of them, '
      'Then Ana defines the word', () async {
    // Given
    final bench = await listening();
    await bench.hearLetters(letters('enth', words: ['tenth']));
    await bench.hearLetters(ambiguous('see'));
    await bench.hearLetters(ambiguous('elf'));

    // When
    await bench.hearLetters(
      Decoding.nothing,
      letters('enthralled', words: ['enthralled']),
    );
    await bench.noMoreLetters();

    // Then
    expect(bench.said.single, startsWith('Enthralled'));
  });

  /// Ana is still thinking about the first piece when the second arrives and
  /// the third begins. Then she catches up.
  Future<Bench> caughtUp() async {
    final bench = await listening();
    final thinking = bench.thinking = Completer();
    await bench.hearLetters(letters('enth', words: ['tenth']));
    bench.ears.kept = 1; // The service is a step ahead of Ana here.
    await bench.hearLetters(
      Decoding.nothing,
      letters('enthralled', words: ['enthralled']),
    );
    expect(bench.phase, Phase.thinking);
    bench.ears.controller.add(const SpeechStarted());
    thinking.complete();
    await bench.settle();
    return bench;
  }

  test('Given letters arrived while Ana was thinking, '
      'When the reader is still speaking, '
      'Then she has them all and holds her answer', () async {
    // Given
    final bench = await caughtUp();

    // When
    await bench.noMoreLetters();

    // Then
    expect(bench.phase, Phase.hearing);
    expect(bench.companion.spelling, 'enthralled');
    expect(bench.said, isEmpty);
  });

  test('Given letters arrived while Ana was thinking, '
      'When the reader falls silent, '
      'Then she defines the word', () async {
    // Given
    final bench = await caughtUp();

    // When
    bench.ears.controller.add(const SpeechEnded(null));
    await bench.noMoreLetters();

    // Then
    expect(bench.said.single, startsWith('Enthralled'));
    expect(bench.phase, Phase.listening);
  });

  test('Given Ana has guessed wrong twice, '
      'When the reader spells the word, '
      'Then it replaces the guess in the history', () async {
    // Given
    final bench = await defined(['enter', 'enthrone']);
    await bench.hear(Intent.wrongWord);

    // When
    await spell(bench, 'enthralled');

    // Then
    expect(bench.remembered, ['enthralled']);
  });

  test('Given Ana has defined a word, '
      'When the reader spells another, '
      'Then both are in the history', () async {
    // Given
    final bench = await defined(['gaunt']);

    // When
    await spell(bench, 'wry');

    // Then
    expect(bench.remembered, unorderedEquals(['wry', 'gaunt']));
  });

  test('Given two words are in the history, '
      'When the reader says "no" and spells one, '
      'Then it replaces only the last', () async {
    // Given
    final bench = await defined(['gaunt']);
    await spell(bench, 'wry');

    // When
    await spell(bench, 'rye', corrects: true);

    // Then
    expect(bench.remembered, ['rye', 'gaunt']);
  });

  test('Given Ana has defined a word she may have misheard, '
      'When the reader says "let me spell it", '
      'Then the spelled word replaces it', () async {
    // Given
    final bench = await defined(['enter']);

    // When
    await bench.hear(Intent.dictate);
    await spell(bench, 'enthralled');

    // Then
    expect(bench.remembered, ['enthralled']);
  });

  test('Given a word was spelled, so not misheard, '
      'When the reader says "let me spell it" for others, '
      'Then all are in the history', () async {
    // Given
    final bench = await listening();
    await bench.hear(Intent.dictate);
    await spell(bench, 'enthralled');

    // When
    for (final word in ['coterie', 'cacophony']) {
      await bench.hear(Intent.dictate);
      await spell(bench, word);
    }

    // Then
    expect(bench.remembered, ['cacophony', 'coterie', 'enthralled']);
  });

  test('Given Ana is listening, '
      'When the reader says "let me spell it", '
      'Then she invites them to', () async {
    // Given
    final bench = await listening();

    // When
    await bench.hear(Intent.dictate);

    // Then
    expect(bench.said.single, 'Go ahead, spell it.');
    expect(bench.companion.spelling, '');
  });

  test('Given Ana has invited the reader to spell, '
      'When they do, '
      'Then she defines the word', () async {
    // Given
    final bench = await listening();
    await bench.hear(Intent.dictate);

    // When
    await spell(bench, 'wry');

    // Then
    expect(bench.said.last, startsWith('Wry'));
  });

  test('Given Ana has invited the reader to spell, '
      'When nothing comes, '
      'Then she gives up quietly', () async {
    // Given
    final bench = await listening();
    await bench.hear(Intent.dictate);

    // When
    await Future<void>.delayed(const Duration(milliseconds: 1300));

    // Then
    expect(bench.companion.spelling, isNull);
    expect(bench.phase, Phase.listening);
    expect(bench.said, hasLength(1));
  });

  /// The reader has spelled something that is no word.
  Future<Bench> spelledNonsense() async {
    final bench = await listening();
    await bench.hearLetters(
      letters('perichor', words: ['pericarp'], wordMisfit: 1.2),
    );
    return bench;
  }

  test('Given the letters make no word, '
      'When no more come, '
      'Then Ana says so and lets the reader try again', () async {
    // Given
    final bench = await spelledNonsense();

    // When
    await bench.noMoreLetters();

    // Then
    expect(bench.said.single, contains("don't know a word spelled like that"));
    expect(bench.companion.spelling, '');
  });

  test('Given Ana did not know the spelled word, '
      'When the reader says another word, '
      'Then she defines that', () async {
    // Given
    final bench = await spelledNonsense();
    await bench.noMoreLetters();

    // When
    await bench.hear(Intent.define, ['gaunt']);

    // Then
    expect(bench.said.last, startsWith('Gaunt'));
    expect(bench.companion.spelling, isNull);
  });

  test('Given the start of a word has been spelled, '
      'When Ana is paused, '
      'Then she forgets it', () async {
    // Given
    final bench = await listening();
    await bench.hearLetters(letters('enth'));

    // When
    await bench.companion.poke();
    await bench.noMoreLetters();

    // Then
    expect(bench.companion.spelling, isNull);
    expect(bench.said, isEmpty);
    expect(bench.phase, Phase.paused);
  });
}
