import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'companion.dart';
import 'dictionary/dictionary.dart';
import 'history/history.dart';

import 'package:ana_listener/ana_listener.dart';

import 'speech/mouth.dart';
import 'speech/recognizer.dart';
import 'ui/home_page.dart';
import 'ui/theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const AnaApp());
}

class AnaApp extends StatelessWidget {
  const AnaApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Ana',
    debugShowCheckedModeBanner: false,
    theme: anaTheme(Brightness.light),
    darkTheme: anaTheme(Brightness.dark),
    home: const _Startup(),
  );
}

/// Unpacks the dictionary, which takes a moment on first launch.
class _Startup extends StatefulWidget {
  const _Startup();

  @override
  State<_Startup> createState() => _StartupState();
}

class _StartupState extends State<_Startup> {
  late Future<Companion> _companion = _assemble();

  static Future<Companion> _assemble() async {
    final folder = await getDatabasesPath();
    final (dictionary, history, lexicon, tokens) = await (
      DeviceEars.install('assets/dictionary/dictionary.db')
          .then(Dictionary.open),
      History.open(p.join(folder, 'history.db')),
      rootBundle.load('assets/dictionary/lexicon.txt'),
      rootBundle.loadString('assets/speech/tokens.txt'),
    ).wait;
    final recognizer = await Recognizer.spawn(
      lexicon: Uint8List.sublistView(lexicon),
      tokens: tokens,
    );
    final companion = Companion(
      dictionary: dictionary,
      history: history,
      ears: DeviceEars(),
      mouth: DeviceMouth(memory: File(p.join(folder, 'voice.txt'))),
      decode: recognizer.decode,
      absence: recognizer.absence,
    );
    await companion.wake();
    return companion;
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _companion,
    builder: (context, snapshot) {
      if (snapshot.data case final companion?) {
        return HomePage(companion: companion);
      }
      final colors = AnaColors.of(context);
      return Scaffold(
        body: Center(
          child: snapshot.hasError
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Ana couldn’t unpack her dictionary.\n'
                      'She needs about 60 MB of free space.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: colors.ink, fontSize: 17),
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: () => setState(() => _companion = _assemble()),
                      child: const Text('Try again'),
                    ),
                  ],
                )
              : const SizedBox.shrink(),
        ),
      );
    },
  );
}
