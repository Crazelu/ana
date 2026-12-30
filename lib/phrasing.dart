import 'dictionary/entry.dart';

/// What an answer is mostly about, which decides what the screen emphasises.
enum Topic { definition, synonyms, example, spelling }

/// Something Ana says out loud.
class Speech {
  const Speech(
    this.text, {
    this.topic = Topic.definition,
    this.bodyStart = 0,
    this.pauses = const [],
  });

  final String text;
  final Topic topic;

  /// Where in [text] the definition or example begins, so the words on screen
  /// can light up as they are read.
  final int bodyStart;

  /// Where in [text] to go on after a short pause.
  final List<int> pauses;

  @override
  String toString() => text;
}

String _sentence(String text) =>
    text.endsWith('.') || text.endsWith('!') || text.endsWith('?')
    ? text
    : '$text.';

String _capital(String text) =>
    text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);

/// "Incredulous: adjective. Not disposed or willing to believe; unbelieving."
Speech phraseDefinition(Entry entry, int index) {
  final sense = entry.senses[index];
  final String lead;
  final pauses = <int>[];
  if (index > 0) {
    lead = 'It can also mean: ';
  } else {
    final asked = entry.askedAs;
    final pos = sense.partOfSpeech;
    final word =
        '${_capital(asked ?? entry.word)}'
        '${asked == null ? '' : ', from ${entry.word}'}';
    lead = pos == null ? '$word. ' : '$word: $pos. ';
    if (pos != null) pauses.add(word.length + 2);
  }
  return Speech(
    lead + _sentence(sense.definition),
    bodyStart: lead.length,
    pauses: [...pauses, lead.length],
  );
}

Speech phraseNoMore(Entry entry) =>
    Speech("That's everything I have for ${entry.word}.");

String _list(List<String> words) => switch (words) {
  [final only] => only,
  [...final most, final last] => '${most.join(', ')}, or $last',
  [] => '',
};

Speech phraseSynonyms(Entry entry, int sense) {
  final found = entry.synonymsFor(sense);
  if (found.words.isEmpty) {
    return Speech(
      "I don't have any synonyms for ${entry.word}.",
      topic: Topic.synonyms,
    );
  }
  final lead = switch (found.kind) {
    SynonymKind.exact => 'Another word for ${entry.word} is',
    SynonymKind.near => 'Close in meaning to ${entry.word}:',
    SynonymKind.otherMeaning => 'For another meaning of ${entry.word}:',
  };
  return Speech(
    '$lead ${_list(found.words)}.',
    topic: Topic.synonyms,
    pauses: [if (lead.endsWith(':')) lead.length + 1],
  );
}

Speech phraseExample(Entry entry, int sense) {
  final found = entry.exampleFor(sense);
  if (found == null) {
    return Speech(
      "I don't have an example for ${entry.word}.",
      topic: Topic.example,
    );
  }
  final lead = found.sense == sense
      ? 'For example: '
      : 'With another meaning: ';
  return Speech(
    lead + _sentence(found.text),
    topic: Topic.example,
    bodyStart: lead.length,
    pauses: [lead.length],
  );
}

Speech phraseSpelling(Entry entry) {
  final letters = entry.word
      .toUpperCase()
      .split('')
      .map(
        (c) => switch (c) {
          ' ' => 'space',
          '-' => 'hyphen',
          "'" => 'apostrophe',
          _ => c,
        },
      );
  return Speech(
    '${_capital(entry.word)}: ${letters.join(', ')}.',
    topic: Topic.spelling,
    pauses: [entry.word.length + 2],
  );
}

Speech phraseGiveUp() =>
    const Speech("Sorry, I'm out of guesses. Could you spell it?");

Speech phraseGoAhead() => const Speech('Go ahead, spell it.');

Speech phraseUnknownSpelling() =>
    const Speech("I don't know a word spelled like that. Try it again?");

/// What Ana may answer to "hey Ana". ("Mhm" is misread by some voices.)
const greetings = [
  Speech('Mm-hmm?'),
  Speech('Yes?'),
  Speech('Hello!'),
  Speech('Hi!'),
  Speech('I’m listening.'),
];
