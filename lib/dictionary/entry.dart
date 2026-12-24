/// One meaning of a word.
class Sense {
  const Sense(this.definition, {this.partOfSpeech, this.example});

  final String definition;
  final String? partOfSpeech;
  final String? example;
}

/// A word that means the same or nearly the same.
class RelatedWord {
  const RelatedWord(this.word, {required this.exact, this.sense});

  final String word;

  /// True for a listed synonym, false if only a definition links the two.
  final bool exact;

  /// Index of the meaning it goes with, if known.
  final int? sense;
}

class Entry {
  const Entry({
    required this.word,
    required this.senses,
    this.related = const [],
    this.askedAs,
  });

  final String word;

  /// Commonest first. Never empty.
  final List<Sense> senses;
  final List<RelatedWord> related;

  /// The form that was looked up, if [word] is only its base ("vicissitudes").
  final String? askedAs;

  /// Words close to meaning [sense].
  ///
  /// Falls back from its synonyms, to near-synonyms of it and the meanings
  /// beside it (later ones tend to be archaic), to those of other meanings.
  ({List<String> words, SynonymKind kind}) synonymsFor(
    int sense, {
    int limit = 5,
  }) {
    for (final (kind, test) in <(SynonymKind, bool Function(RelatedWord))>[
      (SynonymKind.exact, (r) => r.exact && r.sense == sense),
      (
        SynonymKind.near,
        (r) => switch (r.sense) {
          final s? => !r.exact && (s - sense).abs() <= 2,
          null => false,
        },
      ),
      (SynonymKind.otherMeaning, (r) => r.exact),
      (SynonymKind.near, (r) => true),
    ]) {
      final found = related.where(test).take(limit);
      if (found.isNotEmpty) {
        return (words: [for (final r in found) r.word], kind: kind);
      }
    }
    return (words: const [], kind: SynonymKind.near);
  }

  /// An example, preferring one for [sense].
  ({String text, int sense})? exampleFor(int sense) {
    for (final i in [
      sense,
      for (var i = 0; i < senses.length; i++)
        if (i != sense) i,
    ]) {
      if (senses[i].example case final text?) return (text: text, sense: i);
    }
    return null;
  }
}

enum SynonymKind {
  exact,

  /// Linked only by a definition.
  near,

  /// True synonyms, but of a different meaning of the word.
  otherMeaning,
}
