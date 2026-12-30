import 'dart:math' as math;
import 'dart:typed_data';

import 'grammar.dart';
import 'lexicon.dart';

/// One reading of what was said.
class Reading {
  const Reading(this.intent, this.word, this.score, {this.bare = false});

  final Intent intent;

  /// The dictionary word in the sentence, if it had one.
  final String? word;

  /// Whether [word] was said on its own, with nothing to show it was a question.
  final bool bare;

  /// Log probability, including the word's prior.
  final double score;

  @override
  String toString() =>
      '${intent.name}(${word ?? ''}) ${score.toStringAsFixed(1)}';
}

/// The outcome of decoding one utterance.
class Decoding {
  const Decoding(this.readings, this.heard, this.misfit, {this.spelling});

  static const nothing = Decoding([], '', double.infinity);

  /// Best first. Empty if nothing in the grammar comes close.
  final List<Reading> readings;

  /// What the model hears with no grammar at all.
  final String heard;

  /// The best reading as spelled letters, if there is one.
  final Spelling? spelling;

  /// How much worse the best reading explains the sound than [heard] does, in
  /// nats per character of [heard]. Near 0 for something meant for Ana; large
  /// for chatter that had to be forced into the grammar.
  final double misfit;
}

/// An utterance read as a word being spelled out loud.
class Spelling {
  const Spelling(
    this.letters,
    this.misfit, {
    this.words = const [],
    this.wordMisfit = double.infinity,
    this.likely = true,
    this.corrects = false,
  });

  /// The letters so far, which always begin some dictionary word.
  final String letters;

  /// As [Decoding.misfit], for [letters].
  final double misfit;

  /// Dictionary words the letters may complete, best first.
  final List<String> words;

  /// As [Decoding.misfit], for the first of [words].
  final double wordMisfit;

  /// Whether it sounded more like letters than like a sentence.
  final bool likely;

  /// Whether it was put as a correction: "no, G, A, U, N, T".
  final bool corrects;
}

/// Decodes CTC output while only allowing sentences from the grammar, with
/// words from the lexicon.
///
/// Speech models hear rare words well but spell them badly: "verisimilitude"
/// comes out as "very similitude". Searching only real words avoids that. This
/// is a prefix beam search in which each hypothesis carries its place in the
/// grammar, and any split of a word into model tokens is accepted.
class CtcDecoder {
  CtcDecoder(
    this.lexicon,
    List<String> tokens, {
    this.beam = 300,
    this.letterBonus = 0.8,
    this.blankPenalty = 1,
  }) : _root = buildGrammar() {
    void number(GrammarNode node) {
      if (_nodes.length <= node.id) {
        _nodes.length = node.id + 1;
      }
      if (_nodes[node.id] != null) return;
      _nodes[node.id] = node;
      node.next.values.forEach(number);
      if (node.afterWord case final after?) number(after);
      if (node.afterSpelling case final after?) number(after);
    }

    number(_root);

    // Tokens differing only in case are one class; punctuation counts as blank.
    final classes = <String, int>{};
    _classOf = Int32List(tokens.length);
    for (var i = 0; i < tokens.length; i++) {
      final text = tokens[i].replaceAll('\u2581', ' ').toLowerCase();
      final spoken = RegExp(r"^ ?[a-z']*$").hasMatch(text) && text.isNotEmpty;
      _classOf[i] = spoken
          ? classes.putIfAbsent(text, () {
              _classes.add(Uint8List.fromList(text.codeUnits));
              return _classes.length;
            })
          : 0;
    }
  }

  final Lexicon lexicon;
  final int beam;

  /// Added per letter, and taken from every silent frame. The model
  /// is quick to call a sound silence, which favours words that are too short.
  final double letterBonus, blankPenalty;
  final GrammarNode _root;
  final List<GrammarNode?> _nodes = [];
  final LetterNode _letters = buildLetterNames();

  /// Model token -> class, where 0 is blank and c > 0 spells _classes[c - 1].
  late final Int32List _classOf;
  final List<Uint8List> _classes = [];

  static const _never = double.negativeInfinity;

  /// "Synonym", "stop" and "example" are dictionary words too, but on their own
  /// they are meant as commands. ("Define stop" still looks the word up.)
  static const commandPrior = 3.0;

  /// Lower for "Ana", or she would answer when asked about an arena.
  static const callPrior = 1.5;

  /// Tokens and hypotheses this far below the best are dropped.
  static const _tokenFloor = -11.0;
  static const _beamWidth = 22.0;

  static double _logAdd(double a, double b) {
    if (a < b) (a, b) = (b, a);
    return b == _never ? a : a + math.log(1 + math.exp(b - a));
  }

  /// [logProbs] is frames x tokens, flattened.
  Decoding decode(Float32List logProbs, {int alternatives = 6}) {
    final width = _classOf.length;
    final frames = logProbs.length ~/ width;
    final heard = StringBuffer();
    var freeScore = 0.0;
    var previous = 0;

    var hyps = <_State, _Hyp>{
      _State(_root.id, -1, 0, 0, -1, 0): _Hyp()..blank = 0,
    };
    final frame = Float64List(_classes.length + 1);

    for (var t = 0; t < frames; t++) {
      frame.fillRange(0, frame.length, _never);
      for (var i = 0; i < width; i++) {
        final p = logProbs[t * width + i];
        if (p > -20) frame[_classOf[i]] = _logAdd(frame[_classOf[i]], p);
      }

      var top = 0;
      final live = <int>[];
      for (var c = 0; c < frame.length; c++) {
        if (frame[c] > frame[top]) top = c;
        if (c > 0 && frame[c] > _tokenFloor) live.add(c);
      }
      final silence = frame[0] - blankPenalty;
      var free = silence;
      for (final c in live) {
        if (frame[c] > free) free = frame[c];
      }
      freeScore += free;
      if (top != 0 && top != previous) {
        heard.write(String.fromCharCodes(_classes[top - 1]));
      }
      previous = top;

      final next = <_State, _Hyp>{};
      hyps.forEach((state, hyp) {
        final stay = next.putIfAbsent(state, _Hyp.new);
        stay.blank = _logAdd(stay.blank, hyp.total + silence);
        if (state.last > 0) {
          stay.token = _logAdd(stay.token, hyp.token + frame[state.last]);
        }
        for (final c in live) {
          // A repeated token only counts as new after a blank.
          final from = c == state.last ? hyp.blank : hyp.total;
          if (from == _never) continue;
          for (final to in _advance(state, c)) {
            final h = next.putIfAbsent(to, _Hyp.new);
            h.token = _logAdd(h.token, from + frame[c] - to.cost);
          }
        }
      });
      hyps = _prune(next);
    }

    // Letters so far as (first word, length), and the words they complete.
    final prefixes = <(int, int), _Tally>{};
    final spelled = <int, _Tally>{};
    void spell(int node, int lo, int depth, double sound) {
      final at = _nodes[node]!;
      final prior = letterBonus * (at.letters + depth);
      final corrects = at.intent == Intent.wrongWord;
      (prefixes[(lo, depth)] ??= _Tally()).add(sound, prior, corrects);
      if (lexicon.endsAt(lo, depth)) {
        (spelled[lo] ??= _Tally()).add(
          sound,
          prior + lexicon.classOf(lo).prior,
          corrects,
        );
      }
    }

    final scores = <(Intent, int, bool), double>{};
    var bestSound = _never;
    hyps.forEach((state, hyp) {
      if (state.letter case final letter?) {
        if (letter == _letters) {
          spell(state.node, state.lo, state.depth, hyp.total);
        }
        return;
      }
      if (state.spelled) {
        if (_nodes[state.node]!.intent != null) {
          final length = lexicon.lengthOf(state.word);
          spell(state.node, state.word, length, hyp.total);
        }
        return;
      }
      for (final (intent, word) in _endings(state)) {
        final letters =
            _nodes[state.node]!.letters +
            (word < 0 ? 0 : lexicon.lengthOf(word));
        final prior =
            letterBonus * letters +
            (word >= 0
                ? lexicon.classOf(word).prior
                : intent == Intent.call
                ? callPrior
                : commandPrior);
        if (hyp.total > bestSound) bestSound = hyp.total;
        final key = (intent, word, _nodes[state.node]!.letters == 0);
        scores[key] = _logAdd(scores[key] ?? _never, hyp.total + prior);
      }
    });
    final ranked = scores.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final readings = [
      for (final e in ranked.take(alternatives))
        Reading(
          e.key.$1,
          e.key.$2 < 0 ? null : lexicon.word(e.key.$2),
          e.value,
          bare: e.key.$3,
        ),
    ];
    final text = heard.toString().trim();
    double misfit(double sound) =>
        math.max(0, freeScore - sound) / math.max(3, text.length);

    Spelling? spelling;
    if (prefixes.isNotEmpty) {
      final MapEntry(key: (lo, depth), value: best) = prefixes.entries.reduce(
        (a, b) => a.value.score >= b.value.score ? a : b,
      );
      final words = spelled.entries.toList()
        ..sort((a, b) => b.value.score.compareTo(a.value.score));
      spelling = Spelling(
        lexicon.word(lo).substring(0, depth),
        misfit(best.sound),
        words: [for (final e in words.take(alternatives)) lexicon.word(e.key)],
        wordMisfit: words.isEmpty
            ? double.infinity
            : misfit(words.first.value.sound),
        likely: readings.isEmpty || best.score > readings.first.score,
        corrects: best.corrects,
      );
    }
    return Decoding(
      readings,
      text,
      readings.isEmpty ? double.infinity : misfit(bestSound),
      spelling: spelling,
    );
  }

  /// How much worse [logProbs] fits if [word] was said somewhere in it: near 0
  /// if it plainly was.
  double absence(Float32List logProbs, String word) {
    final width = _classOf.length;
    final frames = logProbs.length ~/ width;
    final text = ' $word';
    final frame = Float64List(_classes.length + 1);
    // Classes that spell part of the word, by where they may start.
    final steps = [
      for (var at = 0; at < text.length; at++)
        [
          for (var c = 1; c <= _classes.length; c++)
            if (text.startsWith(String.fromCharCodes(_classes[c - 1]), at)) c,
        ],
    ];
    // Best scores after some letters, by the last class (0 is a blank).
    var paths = <(int, int), double>{};
    var free = 0.0;
    var found = _never; // The whole word, then anything.
    for (var t = 0; t < frames; t++) {
      frame.fillRange(0, frame.length, _never);
      for (var i = 0; i < width; i++) {
        final c = _classOf[i];
        frame[c] = math.max(frame[c], logProbs[t * width + i]);
      }
      final best = frame.reduce(math.max);
      final next = <(int, int), double>{};
      void reach(int at, int c, double score) {
        final key = (at, c);
        if (score > (next[key] ?? _never)) next[key] = score;
      }

      for (final c in steps[0]) {
        reach(_classes[c - 1].length, c, free + frame[c]);
      }
      paths.forEach((key, score) {
        final (at, last) = key;
        reach(at, 0, score + frame[0]);
        if (last > 0) reach(at, last, score + frame[last]);
        for (final c in steps[at]) {
          if (c == last) continue;
          reach(at + _classes[c - 1].length, c, score + frame[c]);
        }
      });
      free += best;
      found += best;
      next.removeWhere((key, score) {
        if (key.$1 < text.length) return false;
        found = math.max(found, score);
        return true;
      });
      paths = next;
    }
    return free - found;
  }

  Map<_State, _Hyp> _prune(Map<_State, _Hyp> hyps) {
    var best = _never;
    for (final h in hyps.values) {
      h.total = _logAdd(h.blank, h.token);
      if (h.total > best) best = h.total;
    }
    final kept = [
      for (final e in hyps.entries)
        if (e.value.total > best - _beamWidth) e,
    ];
    if (kept.length > beam) {
      kept.sort((a, b) => b.value.total.compareTo(a.value.total));
      kept.length = beam;
    }
    return Map.fromEntries(kept);
  }

  /// The states reached from [state] by appending token class [c].
  List<_State> _advance(_State state, int c) {
    var states = [state.cost == 0 ? state : state.settled()];
    for (final char in _classes[c - 1]) {
      final reached = <_State>[];
      for (final s in states) {
        _step(s, char, c, reached);
      }
      if (reached.isEmpty) return const [];
      states = reached;
    }
    return states;
  }

  void _step(_State s, int char, int last, List<_State> out) {
    if (s.letter case final letter?) {
      _spell(s.node, s.lo, s.hi, s.depth, letter, s.cost, char, last, out);
      if (letter == _letters && s.depth > 0 && lexicon.endsAt(s.lo, s.depth)) {
        final to = _nodes[s.node]!.next[char];
        if (to != null) {
          out.add(
            _State(to.id, -1, 0, 0, s.lo, last, spelled: true, cost: s.cost),
          );
        }
      }
      return;
    }
    if (s.inWord) {
      final range = lexicon.descend(s.lo, s.hi, s.depth, char);
      if (range != null) {
        out.add(_State(s.node, range.$1, range.$2, s.depth + 1, -1, last));
      }
      if (lexicon.endsAt(s.lo, s.depth)) {
        // The word is complete, so the sentence may carry on after it.
        final to = _nodes[s.node]!.next[char];
        if (to != null) out.add(_State(to.id, -1, 0, 0, s.lo, last));
      }
      return;
    }
    final node = _nodes[s.node]!;
    if (node.next[char] case final to?) {
      out.add(
        _State(to.id, -1, 0, 0, s.word, last, spelled: s.spelled, cost: s.cost),
      );
    }
    if (node.afterSpelling case final after?) {
      _spell(after.id, 0, lexicon.length, 0, _letters, s.cost, char, last, out);
    }
    if (node.afterWord case final after?) {
      final range = lexicon.descend(0, lexicon.length, 0, char);
      if (range != null) {
        out.add(_State(after.id, range.$1, range.$2, 1, -1, last));
      }
    }
  }

  /// Moves through the name of a letter, and past it once it is complete.
  void _spell(
    int node,
    int lo,
    int hi,
    int depth,
    LetterNode at,
    double cost,
    int char,
    int last,
    List<_State> out,
  ) {
    final to = at.next[char];
    if (to == null) return;
    if (to.next.isNotEmpty) {
      out.add(_State(node, lo, hi, depth, -1, last, letter: to, cost: cost));
    }
    for (final (letters, extra) in to.names) {
      (int, int)? range = (lo, hi);
      for (var i = 0; i < letters.length && range != null; i++) {
        range = lexicon.descend(range.$1, range.$2, depth + i, letters[i]);
      }
      if (range == null) continue;
      out.add(
        _State(
          node,
          range.$1,
          range.$2,
          depth + letters.length,
          -1,
          last,
          letter: _letters,
          cost: cost + extra,
        ),
      );
    }
  }

  Iterable<(Intent, int)> _endings(_State s) sync* {
    final intent = _nodes[s.node]!.intent;
    if (intent == null) return;
    if (!s.inWord) {
      yield (intent, s.word);
    } else if (lexicon.endsAt(s.lo, s.depth)) {
      yield (intent, s.lo);
    }
  }
}

/// A place in the grammar plus the last token, which CTC needs to tell a held
/// sound from a repeated one.
class _State {
  _State(
    this.node,
    this.lo,
    this.hi,
    this.depth,
    this.word,
    this.last, {
    this.letter,
    this.spelled = false,
    this.cost = 0,
  });

  /// In a word, the node that follows it.
  final int node;

  /// The lexicon words still possible, or lo == -1 outside a word.
  final int lo, hi, depth;

  /// The word already completed, or -1.
  final int word;
  final int last;

  /// While spelling, the place in the current letter's name.
  final LetterNode? letter;

  /// Whether [word] was spelled out.
  final bool spelled;

  /// What the step into this state cost, on top of the sound. Not part of its
  /// identity.
  final double cost;

  bool get inWord => lo >= 0;

  _State settled() =>
      _State(node, lo, hi, depth, word, last, letter: letter, spelled: spelled);

  @override
  bool operator ==(Object other) =>
      other is _State &&
      other.node == node &&
      other.lo == lo &&
      other.depth == depth &&
      other.word == word &&
      other.last == last &&
      identical(other.letter, letter) &&
      other.spelled == spelled;

  @override
  int get hashCode => Object.hash(node, lo, depth, word, last, letter, spelled);
}

class _Hyp {
  double blank = CtcDecoder._never;
  double token = CtcDecoder._never;
  late double total = blank;
}

/// Adds up the ways of saying one thing.
class _Tally {
  double score = CtcDecoder._never;

  /// The likeliest single way, without priors.
  double sound = CtcDecoder._never;
  bool corrects = false;

  void add(double sound, double prior, bool corrects) {
    score = CtcDecoder._logAdd(score, sound + prior);
    if (sound > this.sound) {
      this.sound = sound;
      this.corrects = corrects;
    }
  }
}
