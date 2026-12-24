import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'ctc_decoder.dart';
import 'lexicon.dart';

/// Runs [CtcDecoder] in its own isolate, so thinking never stalls animations.
class Recognizer {
  Recognizer._(this._isolate, this._requests, this._replies);

  static Future<Recognizer> spawn({
    required Uint8List lexicon,
    required String tokens,
  }) async {
    final port = ReceivePort();
    final isolate = await Isolate.spawn(_run, (
      port.sendPort,
      lexicon,
      tokens,
    ), debugName: 'recognizer');
    final replies = StreamIterator<Object?>(port);
    await replies.moveNext();
    return Recognizer._(isolate, replies.current! as SendPort, replies);
  }

  final Isolate _isolate;
  final SendPort _requests;
  final StreamIterator<Object?> _replies;
  Future<void> _last = Future.value();

  Future<Decoding> decode(Float32List logProbs) async =>
      await _ask((logProbs, null)) as Decoding? ?? Decoding.nothing;

  /// See [CtcDecoder.absence].
  Future<double> absence(Float32List logProbs, String word) async =>
      await _ask((logProbs, word)) as double? ?? double.infinity;

  Future<Object?> _ask((Float32List, String?) request) {
    final result = _last.then((_) async {
      _requests.send(request);
      return await _replies.moveNext() ? _replies.current : null;
    });
    _last = result;
    return result;
  }

  void dispose() {
    _isolate.kill();
    _replies.cancel();
  }

  static Future<void> _run((SendPort, Uint8List, String) start) async {
    final (replies, lexicon, tokens) = start;
    final decoder = CtcDecoder(Lexicon.parse(lexicon), parseTokens(tokens));
    final requests = ReceivePort();
    replies.send(requests.sendPort);
    await for (final request in requests) {
      final (logProbs, word) = request as (Float32List, String?);
      replies.send(
        word == null
            ? decoder.decode(logProbs)
            : decoder.absence(logProbs, word),
      );
    }
  }
}

/// Reads `tokens.txt`, whose lines are "token id" in id order.
List<String> parseTokens(String text) => [
  for (final line in text.split('\n'))
    if (line.isNotEmpty) line.substring(0, line.lastIndexOf(' ')),
];
