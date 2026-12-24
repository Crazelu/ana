import 'dart:convert';
import 'dart:typed_data';

/// What kind of headword a lexicon entry is. The order matches the class digit
/// written by tool/build_dictionary.py.
enum WordClass {
  inBoth(0),
  modern(-0.5),
  webster(-2),
  inflected(-1),
  phrase(-2.5),
  name(-4);

  const WordClass(this.prior);

  /// Log-probability offset: when two words sound the same, prefer the one a
  /// reader is likelier to meet.
  final double prior;
}

/// Every word Ana can hear: a sorted list searched as if it were a trie.
///
/// A trie node is a range of words sharing a prefix, so there is nothing to
/// build beyond one pass over the file, and 285k words cost about 5 MB.
class Lexicon {
  Lexicon._(this._bytes, this._starts);

  /// Parses `lexicon.txt`: ASCII, sorted bytewise, class digit before each \n.
  factory Lexicon.parse(Uint8List bytes) {
    var count = 0;
    for (final b in bytes) {
      if (b == 0x0a) count++;
    }
    final starts = Int32List(count + 1);
    var n = 0;
    for (var i = 0; i < bytes.length; i++) {
      if (bytes[i] == 0x0a) starts[++n] = i + 1;
    }
    return Lexicon._(bytes, starts);
  }

  final Uint8List _bytes;
  final Int32List _starts;

  int get length => _starts.length - 1;

  int lengthOf(int i) => _starts[i + 1] - _starts[i] - 2;

  /// The byte of word [i] at [depth], or -1 past its end.
  int _at(int i, int depth) =>
      depth < lengthOf(i) ? _bytes[_starts[i] + depth] : -1;

  String word(int i) => ascii.decode(
    Uint8List.sublistView(_bytes, _starts[i], _starts[i + 1] - 2),
  );

  WordClass classOf(int i) =>
      WordClass.values[_bytes[_starts[i + 1] - 2] - 0x30];

  /// Whether the word at the bottom of a range is exactly the range's prefix.
  bool endsAt(int lo, int depth) => lengthOf(lo) == depth;

  /// First index in [lo, hi) whose byte at [depth] is at least [char].
  int _lowerBound(int lo, int hi, int depth, int char) {
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (_at(mid, depth) < char) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo;
  }

  /// Narrows [lo, hi), whose words share [depth] bytes, to those whose next
  /// byte is [char]. Returns null if there are none.
  (int, int)? descend(int lo, int hi, int depth, int char) {
    final from = _lowerBound(lo, hi, depth, char);
    if (from == hi || _at(from, depth) != char) return null;
    return (from, _lowerBound(from, hi, depth, char + 1));
  }

  /// The index of [word], or null.
  int? indexOf(String word) {
    var lo = 0, hi = length;
    for (var d = 0; d < word.length; d++) {
      final next = descend(lo, hi, d, word.codeUnitAt(d));
      if (next == null) return null;
      (lo, hi) = next;
    }
    return hi > lo && endsAt(lo, word.length) ? lo : null;
  }
}
