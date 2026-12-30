/// What the reader wants Ana to do.
enum Intent {
  define,
  synonyms,
  example,
  more,
  repeat,
  spell,

  /// "No, not that one": try the next word that sounded similar.
  wrongWord,
  stop,

  /// "Let me spell it."
  dictate,

  /// "Hey Ana."
  greet,

  /// Just "Ana", which is easily confused with other short words.
  call,
}

/// A place in the grammar. Characters and the word slot lead to other nodes.
class GrammarNode {
  GrammarNode(this.id, this.letters);

  final int id;

  /// Letters of Ana's own phrases on the way here, not counting the word slot.
  final int letters;
  final Map<int, GrammarNode> next = {};

  /// Where to continue after a dictionary word, if one may start here.
  GrammarNode? afterWord;

  /// Where to continue after a word spelled out loud, if one may start here.
  GrammarNode? afterSpelling;

  /// Set when a sentence may end here.
  Intent? intent;
}

/// The sentences Ana understands. `*` is any dictionary word and `#` is one
/// spelled letter by letter; every sentence is
/// matched whole, so ordinary conversation has nowhere to fit.
const _sentences = <Intent, List<String>>{
  Intent.define: [
    '*',
    '* meaning',
    '* definition',
    'define *',
    'definition of *',
    'the definition of *',
    'meaning of *',
    'the meaning of *',
    'what does * mean',
    'what does the word * mean',
    'what does it mean to be *',
    "what's *",
    'what is *',
    'what is a *',
    'what is an *',
    "what's a *",
    "what's an *",
    'what is the meaning of *',
    "what's the meaning of *",
    'what is the definition of *',
    "what's the definition of *",
    'what is the word *',
    'what about *',
    'how about *',
    'look up *',
    'tell me what * means',
    'the word *',
    '#',
    'define #',
    'spell #',
    'what is #',
    'what does # mean',
  ],
  Intent.synonyms: [
    'synonym',
    'synonyms',
    'a synonym',
    'give me a synonym',
    'give me synonyms',
    'give me some synonyms',
    'any synonyms',
    'what are the synonyms',
    'what are some synonyms',
    "what's a synonym",
    'what is a synonym',
    'similar words',
    'another word for it',
    "what's another word for it",
    'synonym of *',
    'synonym for *',
    'synonyms of *',
    'synonyms for *',
    '* synonym',
    '* synonyms',
    'give me a synonym for *',
    'give me synonyms for *',
    "what's a synonym for *",
    'what is a synonym for *',
    'what are synonyms for *',
    'another word for *',
    "what's another word for *",
  ],
  Intent.example: [
    'example',
    'an example',
    'for example',
    'give me an example',
    'example sentence',
    'use it in a sentence',
    'in a sentence',
    'use * in a sentence',
  ],
  Intent.more: [
    'more',
    'tell me more',
    'another meaning',
    'other meanings',
    'any other meanings',
    'another definition',
    'other definitions',
    'what else',
    'next',
    'next meaning',
    'go on',
  ],
  Intent.repeat: [
    'repeat',
    'repeat that',
    'say that again',
    'say it again',
    'again',
    'one more time',
    'come again',
    'what was that',
    'pardon',
  ],
  Intent.spell: [
    'spell it',
    'spell that',
    'spelling',
    'how do you spell it',
    'how is it spelled',
    'how do you spell that',
  ],
  Intent.wrongWord: [
    'no',
    'nope',
    'not that',
    'not that one',
    'no not that',
    'no not that one',
    'wrong',
    'wrong word',
    "that's wrong",
    "that's not it",
    "that's not the word",
    'the other one',
    'try again',
    'no #',
    'spelled #',
    "it's spelled #",
    'it is spelled #',
    'i mean #',
  ],
  Intent.stop: [
    'stop',
    'be quiet',
    'quiet',
    'never mind',
    'thank you',
    'thanks',
  ],
  Intent.dictate: [
    'let me spell it',
    'let me spell that',
    "i'll spell it",
    'i will spell it',
    'can i spell it',
    'i want to spell it',
  ],
  // The speech model mostly writes her name with a double N.
  Intent.greet: [
    'hi ana',
    'hey ana',
    'hello ana',
    'hi anna',
    'hey anna',
    'hello anna',
  ],
  Intent.call: ['ana', 'anna'],
};

const _space = 0x20;
const _star = 0x2a;
const _hash = 0x23;

/// Compiles the sentences into a character trie and returns its root.
///
/// Text is spelled the way the speech model spells it: a space before each word.
GrammarNode buildGrammar() {
  var count = 0;
  final root = GrammarNode(count++, 0);
  _sentences.forEach((intent, sentences) {
    for (final sentence in sentences) {
      var node = root;
      for (final char in ' $sentence'.codeUnits) {
        node = switch (char) {
          _star => node.afterWord ??= GrammarNode(count++, node.letters),
          _hash => node.afterSpelling ??= GrammarNode(count++, node.letters),
          _ => node.next[char] ??= GrammarNode(
            count++,
            node.letters + (char == _space ? 0 : 1),
          ),
        };
      }
      node.intent = intent;
    }
  });
  assert(root.next.keys.every((c) => c == _space));
  return root;
}

/// A place in the spelling of a letter's name.
class LetterNode {
  final Map<int, LetterNode> next = {};

  /// The letters named by the text up to here, and what that reading costs.
  final List<(List<int> letters, double cost)> names = [];
}

/// Ordinary words the speech model writes when it hears a letter.
const _letterWords = {
  'a': ['eight', 'hey'],
  'b': ['be', 'bee'],
  'c': ['see', 'sea'],
  'd': ['the', 'dee'],
  'e': ['he'],
  'f': ['if', 'eff'],
  'g': ['gee'],
  'h': ['aitch', 'age', 'each', 'haitch'],
  'i': ['eye', 'hi'],
  'j': ['jay'],
  'k': ['kay', 'okay', 'ok'],
  'l': ['el', 'ell', 'all'],
  'm': ['em', 'am'],
  'n': ['and', 'in', 'an', 'en'],
  'o': ['oh', 'owe'],
  'p': ['pee', 'pea'],
  'q': ['queue', 'cue'],
  'r': ['are', 'our', 'or'],
  's': ['as', 'is', 'yes'],
  't': ['tea', 'tee'],
  'u': ['you'],
  'v': ['we', 'vee'],
  'w': ['double you', 'double u'],
  'x': ['ex', 'eggs'],
  'y': ['why'],
  'z': ['zed', 'zee', 'said'],
};

final _letterNames = {
  // Too common in conversation to count as letters while decoding.
  ...['uh', 'to', 'ta', 'they'],
  for (final names in _letterWords.values)
    for (final name in names) ...name.split(' '),
};

/// Whether [heard] could be nothing but letters: "see" may be a C.
bool maybeLetters(String heard) => heard
    .split(' ')
    .every((word) => word.length == 1 || _letterNames.contains(word));

/// Every way a letter may be written down, as a character trie.
LetterNode buildLetterNames() {
  final root = LetterNode();
  void add(String text, String letters, double cost) {
    var node = root;
    for (final char in text.codeUnits) {
      node = node.next[char] ??= LetterNode();
    }
    node.names.add((letters.codeUnits, cost));
  }

  // The costs keep plain words from passing for spelling: "you and I" should
  // not be U, N, I. A real spelling has enough true letters to afford a few.
  _letterWords.forEach((letter, words) {
    add(' $letter', letter, 0);
    add(letter, letter, 3);
    for (final word in words) {
      add(' $word', letter, 2.5);
    }
    add(' double $letter', '$letter$letter', 0);
    add(' w $letter', '$letter$letter', 2); // "Double L", misheard.
  });
  return root;
}
