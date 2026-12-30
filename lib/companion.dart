import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'dictionary/dictionary.dart';
import 'dictionary/entry.dart';
import 'history/history.dart';
import 'phrasing.dart';
import 'speech/ctc_decoder.dart';

import 'package:ana_listener/ana_listener.dart';

import 'speech/grammar.dart';
import 'speech/mouth.dart';

enum Phase {
  /// Loading the speech model.
  waking,
  needsMicrophone,
  listening,

  /// Someone is talking.
  hearing,
  thinking,
  speaking,

  /// Not listening, by choice.
  paused,
  failed,
}

/// What Ana is telling the reader about.
@immutable
class Answer {
  const Answer({
    required this.entry,
    required this.speech,
    this.sense = 0,
    this.soundsLike = const [],
    this.doubts = 0,
  });

  final Entry entry;

  /// The meaning under discussion.
  final int sense;
  final Speech speech;

  /// Other words it might have been, likeliest first.
  final List<String> soundsLike;

  /// How many of [soundsLike] were close enough to be worth offering unasked.
  final int doubts;
}

/// Words people say near a book without wanting them defined. Asking in full
/// ("define well") still works.
const _everyday = {
  'a', 'ah', 'all right', 'alright', 'and', 'aye', 'bye', 'but', 'cool', //
  'good', 'goodbye', 'great', 'ha', 'hello', 'hey', 'hi', 'hm', 'hmm', 'huh',
  'i', 'it', 'mm', 'mum', 'now', 'oh', 'ok', 'okay', 'on', 'ooh', 'or', 'ow',
  'please', 'right', 'so', 'sorry', 'sure', 'the', 'then', 'um', 'uh', 'us',
  'we', 'well', 'what', 'who', 'why', 'wow', 'yeah', 'yep', 'yes', 'you',
};

/// Readings this close in log probability could well be the right one.
const _doubt = 8.0;

/// Decides whether an utterance was meant for Ana, and if so what it asks.
///
/// The limits were measured on synthetic speech: 9 in 10 rare words score under
/// 0.65, while conversation starts around 0.9.
Reading? interpret(Decoding heard, {required bool hasAnswer}) {
  final best = heard.readings.firstOrNull;
  if (best == null) return null;
  final limit = switch (best) {
    // "Oh no" and a mumbled "Ana" start around 0.75, but a correction changes
    // the history. Real ones score under 0.6.
    Reading(intent: Intent.wrongWord) => 0.7,
    Reading(bare: true) => 0.75,
    _ => 1.0,
  };
  if (heard.misfit > limit) return null;
  if (best.bare && _everyday.contains(best.word)) return null;
  return switch (best.intent) {
    // "Hello Anna, how was your day?" is for someone else.
    Intent.greet || Intent.call => heard.heard.length <= 16 ? best : null,
    Intent.dictate => best,
    _ => best.word != null || hasAnswer ? best : null,
  };
}

/// Letters fit this well when someone really is spelling. Measured like the
/// limits above: spelling scores under 0.6, conversation over 1.8.
const _spellingLimit = 1.0;

/// Whether the reader was spelling a word, or has begun to.
bool isSpelling(Decoding heard) {
  final spelling = heard.spelling;
  return spelling != null &&
      spelling.misfit <= _spellingLimit &&
      (spelling.likely ||
          // "B" is a word as well, but more letters may follow.
          spelling.letters.length == 1 &&
              heard.readings.first.word == spelling.letters);
}

/// How plainly "stop" must be heard over Ana saying [nearby], as a limit for
/// [CtcDecoder.absence]. Some of her own voice always gets through.
///
/// Reading out 138 definitions she never scored below 3.7 herself, except near
/// an "st": "steel" 2.3, "nonsteroidal" 0.6. Readers mostly score 0.
double stopLimit(String nearby) => switch (nearby.toLowerCase()) {
  final s when s.contains(RegExp('sto|top')) => double.negativeInfinity,
  final s when s.contains(RegExp('s ?t')) => 0.5,
  _ => 3,
};

/// Ana herself: hears a request, finds the answer, says it, listens again.
class Companion extends ChangeNotifier {
  Companion({
    required this.dictionary,
    required this.history,
    required this.ears,
    required this.mouth,
    required this.decode,
    required this.absence,
    this.settle = const Duration(milliseconds: 250),
    this.nextLetter = const Duration(milliseconds: 1100),
    this.missingLetter = const Duration(seconds: 4),
  }) {
    _subscription = ears.events.listen(
      _onEvent,
      onError: (Object _) => _fail('Listening stopped unexpectedly'),
    );
  }

  final Dictionary dictionary;
  final History history;
  final Ears ears;
  final Mouth mouth;
  final Future<Decoding> Function(Float32List logProbs) decode;

  /// See [CtcDecoder.absence].
  final Future<double> Function(Float32List logProbs, String word) absence;

  /// How long to stay deaf after speaking, for the room to go quiet.
  final Duration settle;

  /// How long to wait for more letters after a whole word has been spelled,
  /// and after part of one.
  final Duration nextLetter, missingLetter;

  late final StreamSubscription<EarsEvent> _subscription;

  Phase _phase = Phase.waking;
  Phase get phase => _phase;

  Answer? _answer;
  Answer? get answer => _answer;

  /// The word being spelled, as far as it has been heard. People pause between
  /// letters, so it may take several utterances.
  Decoding? _spelled;

  /// A request that might be the first letter of a spelling: "see".
  Decoding? _held;

  /// Whether someone is talking right now, even if Ana is still thinking.
  bool _talking = false;

  /// What was said while Ana was thinking about something earlier.
  final List<SpeechEnded> _unheard = [];

  /// How many utterances the next one may belong with.
  int _kept = 0;

  /// Runs out when no more letters come.
  Timer? _spellingTimer;

  /// The letters spelled so far, or null if nobody is spelling.
  String? get spelling =>
      _spelled?.spelling?.letters ?? (_awaitingLetters ? '' : null);

  /// Ana asked for a spelling, or was told one is coming.
  bool _awaitingLetters = false;

  /// The answer is a second guess, so a spelling that follows replaces it.
  bool _guessing = false;

  /// The answer was spelled out, so there is no doubt about it.
  bool _certain = false;

  /// A short remark, such as why nothing happened.
  String? _notice;
  String? get notice => _notice;

  /// How loud it is, 0 to 1.
  final ValueNotifier<double> level = ValueNotifier(0);

  /// How far into the answer's speech Ana has read, in characters.
  final ValueNotifier<int> progress = ValueNotifier(0);

  /// The same for whatever Ana is saying, answer or not.
  final ValueNotifier<int> spoken = ValueNotifier(0);

  /// How Ana answered the last greeting.
  Speech? _greeting;
  final _random = math.Random();

  String _saying = '';

  /// Told to stop, but not yet listening again.
  bool _hushed = false;

  /// Whether the microphone is open, whatever else is going on.
  bool _open = false;

  /// Identifies the latest thing said, so an interrupted one can't resume.
  int _turn = 0;
  bool _disposed = false;

  void _set(Phase phase, {String? notice}) {
    if (_disposed) return;
    _phase = phase;
    _notice = notice;
    if (phase != Phase.listening && phase != Phase.hearing) level.value = 0;
    notifyListeners();
  }

  void _fail(String message) {
    _open = false;
    _stopSpelling();
    _forgetSpeech();
    _set(Phase.failed, notice: message);
  }

  /// Starts listening if allowed to; otherwise shows why it can't yet.
  Future<void> wake() async {
    if (!await ears.hasMicrophone()) return _set(Phase.needsMicrophone);
    await _start();
  }

  Future<void> allowMicrophone() async {
    if (await ears.requestMicrophone()) {
      await _start();
    } else {
      _set(
        Phase.needsMicrophone,
        notice:
            'I’m not allowed to use the microphone. You can change that in '
            'Settings.',
      );
    }
  }

  Future<void> _start() async {
    _set(Phase.waking);
    try {
      await ears.mute(false);
      await ears.start();
    } on Exception {
      _fail("I couldn't start listening");
    }
  }

  Future<void> pause() async {
    _turn++;
    _open = false;
    _stopSpelling();
    _forgetSpeech();
    _set(Phase.paused);
    await mouth.hush();
    await ears.stop();
  }

  /// What tapping Ana does.
  Future<void> poke() => switch (_phase) {
    Phase.speaking => hush(),
    Phase.listening || Phase.hearing || Phase.thinking => pause(),
    Phase.paused || Phase.failed => wake(),
    Phase.needsMicrophone => allowMicrophone(),
    Phase.waking => Future.value(),
  };

  Future<void> hush() async {
    _turn++;
    _hushed = true;
    await mouth.hush();
    await _listenAgain(_turn);
  }

  Future<void> _onEvent(EarsEvent event) async {
    switch (event) {
      case EarsReady():
        _open = true;
        if (_phase == Phase.waking) _set(Phase.listening);
      case EarsLevel(:final value):
        level.value = value;
      case SpeechStarted():
        if (_phase != Phase.listening && _phase != Phase.thinking) return;
        _talking = true;
        _spellingTimer?.cancel();
        if (_phase == Phase.listening) _set(Phase.hearing);
      case SpeechEnded():
        if (!_talking) return;
        _talking = false;
        if (_phase == Phase.thinking) {
          _unheard.add(event);
        } else {
          await _take(event);
        }
      case Overheard(:final logProbs):
        await _heedStop(logProbs);
      case EarsStopped():
        await pause();
      case EarsFailed(:final message):
        _fail(message);
    }
  }

  Future<void> _heedStop(Float32List logProbs) async {
    if (_phase != Phase.speaking || _hushed) return;
    final turn = _turn;
    // Some voices don't report progress, and then it could be any moment.
    final at = spoken.value;
    final nearby = at == 0
        ? _saying
        : _saying.substring(
            math.max(0, at - 45),
            math.min(_saying.length, at + 20),
          );
    final absent = await absence(logProbs, 'stop');
    if (absent <= stopLimit(nearby) &&
        turn == _turn &&
        _phase == Phase.speaking) {
      await hush();
    }
  }

  Future<void> _take(SpeechEnded speech) async {
    if (speech.logProbs case final logProbs?) {
      _set(Phase.thinking);
      await _understand(logProbs, speech.joined);
    } else {
      _keep(_kept);
      _listen();
    }
  }

  /// Back to listening, or to what was said while Ana was thinking.
  void _listen() {
    if (_unheard.isNotEmpty) {
      _take(_unheard.removeAt(0));
    } else {
      _set(_talking ? Phase.hearing : Phase.listening);
    }
  }

  Future<void> _understand(Float32List logProbs, Float32List? joined) async {
    final turn = _turn;
    bool current() => turn == _turn && _phase == Phase.thinking;

    if (joined != null) {
      final whole = await decode(joined);
      if (!current()) return;
      if (isSpelling(whole)) return _spell(whole, _kept + 1);
    }
    final heard = await decode(logProbs);
    if (!current()) return;
    if (isSpelling(heard)) {
      // A few letters that don't fit the rest are the reader starting over.
      final startsOver = _spelled == null || heard.spelling!.letters.length > 2;
      return startsOver ? _spell(heard, 1) : _spell(_spelled!, _kept + 1);
    }
    final reading = interpret(heard, hasAnswer: _answer != null);
    // Halfway through a spelling, a short word is a letter misheard: the next
    // letters may yet make sense of it.
    final misheard = switch (reading) {
      Reading(intent: Intent.greet || Intent.call) => spelling != null,
      Reading(intent: Intent.wrongWord) => _spelled != null,
      Reading(word: _?, bare: true) =>
        _spelled != null && heard.heard.length <= 6,
      _ => false,
    };
    if (reading != null && !misheard) {
      if (reading.bare && reading.word != null && maybeLetters(heard.heard)) {
        _held = heard;
        _keep(_kept + 1);
        return _listen();
      }
      _stopSpelling();
      return _respond(heard);
    }
    // Not for Ana, or a letter she couldn't make out on its own.
    if (spelling != null) {
      _keep(_kept + 1);
    } else {
      _keep(heard.heard.length > 24 ? 0 : math.min(_kept + 1, 2));
    }
    _listen();
  }

  void _spell(Decoding heard, int utterances) {
    _held = null;
    _spelled = heard;
    _keep(utterances);
    _listen();
  }

  /// Keeps the last few [utterances] for a while, in case more letters follow.
  void _keep(int utterances) {
    _kept = utterances;
    ears.keep(utterances);
    _spellingTimer?.cancel();
    if (_talking || _unheard.isNotEmpty) return;
    final spelling = _spelled?.spelling;
    final whole = spelling != null
        ? spelling.words.firstOrNull == spelling.letters
        : _held != null;
    if (utterances == 0 && !_awaitingLetters) return;
    final wait = utterances == 0
        ? missingLetter * 4
        : whole
        ? nextLetter
        : missingLetter;
    _spellingTimer = Timer(wait, _noMoreLetters);
  }

  /// Drops what the reader is in the middle of saying.
  void _forgetSpeech() {
    _talking = false;
    _unheard.clear();
  }

  void _stopSpelling() {
    _spellingTimer?.cancel();
    ears.keep(0);
    _kept = 0;
    _held = null;
    _spelled = null;
    _awaitingLetters = false;
  }

  Future<void> _noMoreLetters() async {
    final held = _held;
    final heard = _spelled;
    final awaited = _awaitingLetters;
    _stopSpelling();
    if (held != null) return _respond(held);
    if (heard == null) return notifyListeners();

    final spelling = heard.spelling!;
    // One or two letters are more likely to be an ordinary short word.
    if (spelling.letters.length < 3 && !awaited && !spelling.corrects) {
      return interpret(heard, hasAnswer: _answer != null) == null
          ? notifyListeners()
          : _respond(heard);
    }
    if (spelling.wordMisfit > _spellingLimit) {
      return _askForSpelling(phraseUnknownSpelling());
    }
    final [word, ...others] = spelling.words;
    if (_answer case final answer?) {
      // Without a "no", this may just be the next word in the book.
      final wasWrong =
          spelling.corrects ||
          !_certain &&
              (_guessing ||
                  answer.soundsLike.contains(word) ||
                  awaited && answer.entry.word[0].toLowerCase() == word[0]);
      if (wasWrong) await history.undoAdd(answer.entry.word);
    }
    await ask(word, soundsLike: others, certain: true);
  }

  Future<void> _respond(Decoding heard) async {
    final reading = interpret(heard, hasAnswer: _answer != null);
    if (reading == null) return _listen();

    if (reading.word case final word?) {
      final others = <String, double>{};
      for (final r in heard.readings.skip(1)) {
        final other = r.word;
        // "Incredulously" is no real alternative to "incredulous".
        if (other == null || other.startsWith(word) || word.startsWith(other)) {
          continue;
        }
        others.putIfAbsent(other, () => reading.score - r.score);
      }
      final twins = await dictionary.homophones(word);
      final close = {
        ...twins,
        for (final MapEntry(key: other, value: gap) in others.entries)
          if (gap < _doubt) other,
      };
      return ask(
        word,
        intent: reading.intent,
        soundsLike: {...close, ...others.keys}.take(6).toList(),
        doubts: close.length,
      );
    }
    if (reading.intent == Intent.dictate) {
      return _askForSpelling(phraseGoAhead());
    }
    if (reading.intent == Intent.greet || reading.intent == Intent.call) {
      return _greet();
    }
    final answer = _answer!;
    switch (reading.intent) {
      case Intent.dictate || Intent.greet || Intent.call:
        break;
      case Intent.stop:
        _listen();
      case Intent.wrongWord:
        await wrongWord();
      case Intent.more:
        final next = answer.sense + 1;
        final found = next < answer.entry.senses.length;
        await _tell(
          Answer(
            entry: answer.entry,
            speech: found
                ? phraseDefinition(answer.entry, next)
                : phraseNoMore(answer.entry),
            sense: found ? next : answer.sense,
            soundsLike: answer.soundsLike,
          ),
        );
      case Intent.repeat:
        await _tell(answer);
      case Intent.define || Intent.synonyms || Intent.example || Intent.spell:
        await _discuss(
          answer.entry,
          reading.intent,
          answer.sense,
          answer.soundsLike,
          answer.doubts,
        );
    }
  }

  /// Answers a greeting, never twice the same way in a row.
  Future<void> _greet() async {
    // The reader has gone on to what they wanted, which matters more.
    if (_talking || _unheard.isNotEmpty) return _listen();
    final others = [
      for (final greeting in greetings)
        if (greeting != _greeting) greeting,
    ];
    await _say(_greeting = others[_random.nextInt(others.length)]);
  }

  /// Says [speech], then expects letters.
  Future<void> _askForSpelling(Speech speech) => _say(speech, thenSpell: true);

  /// Answers [intent] about [word], by voice or from a tap.
  Future<void> ask(
    String word, {
    Intent intent = Intent.define,
    List<String> soundsLike = const [],
    int doubts = 0,
    bool guess = false,
    bool certain = false,
  }) async {
    _stopSpelling();
    _guessing = guess;
    _certain = certain;
    final entry = await dictionary.lookUp(word);
    if (entry == null) {
      return _set(_resting, notice: "I don't have “$word”");
    }
    await history.add(entry.word, entry.senses.first.definition);
    await _discuss(
      entry,
      intent,
      0,
      soundsLike,
      math.min(doubts, soundsLike.length),
    );
  }

  /// Looks up a word that was typed rather than said. Whoever types may be
  /// somewhere quiet, so this only shows the answer. Returns false if Ana
  /// doesn't have the word.
  Future<bool> look(String typed) async {
    final entry = await dictionary.lookUp(typed);
    if (entry == null) return false;
    await history.add(entry.word, entry.senses.first.definition);
    final turn = ++_turn;
    _stopSpelling();
    _forgetSpeech();
    _guessing = false;
    _certain = true;
    final speech = phraseDefinition(entry, 0);
    _answer = Answer(entry: entry, speech: speech);
    progress.value = speech.text.length;
    switch (_phase) {
      case Phase.speaking:
        _hushed = true;
        notifyListeners();
        await mouth.hush();
        await _listenAgain(turn);
      case Phase.listening || Phase.hearing || Phase.thinking:
        _set(_resting);
      case Phase.waking ||
          Phase.needsMicrophone ||
          Phase.paused ||
          Phase.failed:
        notifyListeners();
    }
    return true;
  }

  /// Says the answer on screen, again or for the first time.
  Future<void> readAloud() async {
    if (_answer case final answer?) await _tell(answer);
  }

  /// Switches to another voice and lets the reader hear it.
  Future<void> tryVoice(String? id) async {
    final before = _phase;
    await mouth.choose(id);
    final turn = _turn + 1;
    await _say(
      const Speech(
        'Hi, I’m Ana. Ask me about any word you like.',
        pauses: [13],
      ),
    );
    if (turn != _turn) return;
    if (before == Phase.needsMicrophone) _set(before);
  }

  /// Swaps a misheard word for the next one that sounded like it.
  Future<void> wrongWord() async {
    final answer = _answer;
    if (answer == null) return;
    await history.undoAdd(answer.entry.word);
    if (answer.soundsLike.isEmpty) {
      _answer = null;
      return _askForSpelling(phraseGiveUp());
    }
    final [next, ...rest] = answer.soundsLike;
    await ask(next, soundsLike: rest, doubts: rest.length, guess: true);
  }

  /// The reader tapped the word they had really said.
  Future<void> pickInstead(String word) async {
    final answer = _answer;
    if (answer != null) await history.undoAdd(answer.entry.word);
    final rest = [
      for (final other in answer?.soundsLike ?? const <String>[])
        if (other != word) other,
    ];
    await ask(word, soundsLike: rest, doubts: rest.length);
  }

  Future<void> _discuss(
    Entry entry,
    Intent intent,
    int sense,
    List<String> soundsLike,
    int doubts,
  ) {
    final speech = switch (intent) {
      Intent.synonyms => phraseSynonyms(entry, sense),
      Intent.example => phraseExample(entry, sense),
      Intent.spell => phraseSpelling(entry),
      _ => phraseDefinition(entry, sense),
    };
    return _tell(
      Answer(
        entry: entry,
        speech: speech,
        sense: sense,
        soundsLike: soundsLike,
        doubts: doubts,
      ),
    );
  }

  Future<void> _tell(Answer answer) {
    _answer = answer;
    return _say(answer.speech);
  }

  Phase get _resting => _open ? Phase.listening : Phase.paused;

  Future<void> _say(Speech speech, {bool thenSpell = false}) async {
    final turn = ++_turn;
    final answering = identical(speech, _answer?.speech);
    void reach(int offset) {
      spoken.value = offset;
      if (answering) progress.value = offset;
    }

    _saying = speech.text;
    _hushed = false;
    _stopSpelling();
    _forgetSpeech();
    _awaitingLetters = thenSpell;
    reach(0);
    _set(Phase.speaking);
    String? notice;
    try {
      await ears.mute(true);
      await mouth.say(
        speech.text,
        pauses: speech.pauses,
        onProgress: (offset) {
          if (turn == _turn) reach(offset);
        },
      );
    } on Exception {
      notice = "This device's voice isn't working, so I can only show you";
    }
    if (turn != _turn) return;
    reach(speech.text.length);
    await _listenAgain(turn, notice: notice);
  }

  Future<void> _listenAgain(int turn, {String? notice}) async {
    await Future<void>.delayed(settle);
    if (turn != _turn || _disposed) return;
    await ears.mute(false);
    if (turn != _turn) return;
    if (_awaitingLetters) _keep(0);
    _set(_resting, notice: notice);
  }

  @override
  void dispose() {
    _disposed = true;
    _turn++;
    _stopSpelling();
    _subscription.cancel();
    mouth.hush();
    ears.stop();
    level.dispose();
    progress.dispose();
    spoken.dispose();
    super.dispose();
  }
}
