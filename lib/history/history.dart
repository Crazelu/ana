import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';

/// A word the reader has asked about.
class PastWord {
  const PastWord({
    required this.word,
    required this.gloss,
    required this.count,
    required this.lastAsked,
  });

  final String word;
  final String gloss;
  final int count;
  final DateTime lastAsked;
}

/// Every word asked for, most recent first. Kept only on this device.
class History extends ChangeNotifier {
  History._(this._db);

  static Future<History> open(String path) async {
    final db = await openDatabase(
      path,
      version: 1,
      onCreate: (db, _) => db.execute(
        'CREATE TABLE words(word TEXT PRIMARY KEY, gloss TEXT NOT NULL, '
        'count INTEGER NOT NULL, last_asked INTEGER NOT NULL)',
      ),
    );
    final history = History._(db);
    await history._reload();
    return history;
  }

  final Database _db;
  List<PastWord> _words = const [];

  List<PastWord> get words => _words;

  Future<void> _reload() async {
    final rows = await _db.query('words', orderBy: 'last_asked DESC');
    _words = [
      for (final r in rows)
        PastWord(
          word: r['word'] as String,
          gloss: r['gloss'] as String,
          count: r['count'] as int,
          lastAsked: DateTime.fromMillisecondsSinceEpoch(
            r['last_asked'] as int,
          ),
        ),
    ];
    notifyListeners();
  }

  Future<void> add(String word, String gloss, {DateTime? at}) async {
    await _db.rawInsert(
      'INSERT INTO words VALUES(?, ?, 1, ?) ON CONFLICT(word) DO UPDATE SET '
      'gloss = excluded.gloss, count = count + 1, '
      'last_asked = excluded.last_asked',
      [word, gloss, (at ?? DateTime.now()).millisecondsSinceEpoch],
    );
    await _reload();
  }

  /// Takes back one [add], for a word Ana misheard.
  Future<void> undoAdd(String word) async {
    await _db.rawUpdate('UPDATE words SET count = count - 1 WHERE word = ?', [
      word,
    ]);
    await _db.delete(
      'words',
      where: 'word = ? AND count < 1',
      whereArgs: [word],
    );
    await _reload();
  }

  Future<void> remove(PastWord past) async {
    _words = [..._words]..remove(past);
    notifyListeners();
    await _db.delete('words', where: 'word = ?', whereArgs: [past.word]);
  }

  Future<void> restore(PastWord past) async {
    await _db.insert('words', {
      'word': past.word,
      'gloss': past.gloss,
      'count': past.count,
      'last_asked': past.lastAsked.millisecondsSinceEpoch,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    await _reload();
  }

  Future<void> close() => _db.close();
}
