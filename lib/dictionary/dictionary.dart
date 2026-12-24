import 'package:sqflite/sqflite.dart';

import 'entry.dart';

/// Looks words up in the database built by tool/build_dictionary.py.
class Dictionary {
  Dictionary(this._db);

  static Future<Dictionary> open(String path) async =>
      Dictionary(await openDatabase(path, readOnly: true));

  final Database _db;

  static String _keyOf(String word) =>
      word.toLowerCase().replaceAll('’', "'").replaceAll('-', ' ').trim();

  /// Finds [word], however it is capitalized or hyphenated, or null.
  Future<Entry?> lookUp(String word) async {
    final key = _keyOf(word);
    var rows = await _find(key);
    String? askedAs;
    if (rows.isEmpty) {
      final forms = await _db.query(
        'forms',
        where: 'form = ?',
        whereArgs: [key],
      );
      if (forms.isEmpty) return null;
      rows = await _find(forms.first['base'] as String);
      if (rows.isEmpty) return null;
      askedAs = key;
    }
    final id = rows.first['id'];
    final senses = await _db.query(
      'senses',
      where: 'entry_id = ?',
      whereArgs: [id],
      orderBy: 'rank',
    );
    final related = await _db.query(
      'related',
      where: 'entry_id = ?',
      whereArgs: [id],
      orderBy: 'rank',
    );
    return Entry(
      word: rows.first['word'] as String,
      askedAs: askedAs,
      senses: [
        for (final s in senses)
          Sense(
            s['definition'] as String,
            partOfSpeech: s['pos'] as String?,
            example: s['example'] as String?,
          ),
      ],
      related: [
        for (final r in related)
          RelatedWord(
            r['word'] as String,
            exact: r['exact'] == 1,
            sense: r['sense'] as int?,
          ),
      ],
    );
  }

  /// Words that sound the same as [word] but are spelled differently, which no
  /// amount of listening can tell apart: "wry" for "rye".
  Future<List<String>> homophones(String word) async {
    final rows = await _db.rawQuery(
      'SELECT b.key FROM entries a JOIN entries b ON a.sound = b.sound '
      'WHERE a.key = ? AND b.key != a.key LIMIT 4',
      [word],
    );
    return [for (final r in rows) r['key'] as String];
  }

  /// Words beginning with [typed], the likeliest to be wanted first.
  Future<List<String>> startingWith(String typed, {int limit = 8}) async {
    final key = _keyOf(typed);
    if (key.length < 2) return const [];
    final rows = await _db.rawQuery(
      'SELECT word FROM entries WHERE key >= ? AND key < ? '
      'ORDER BY key != ?, sound IS NULL, length(key), key LIMIT ?',
      [key, '$key\uffff', key, limit],
    );
    return [for (final r in rows) r['word'] as String];
  }

  Future<List<Map<String, Object?>>> _find(String key) =>
      _db.query('entries', where: 'key = ?', whereArgs: [key], limit: 1);

  Future<void> close() => _db.close();
}
