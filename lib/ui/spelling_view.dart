import 'package:flutter/material.dart';

import 'theme.dart';

/// The letters heard so far, each springing in as it arrives.
class SpellingView extends StatelessWidget {
  const SpellingView({super.key, required this.letters});

  final String letters;

  @override
  Widget build(BuildContext context) {
    final colors = AnaColors.of(context);
    final style = TextStyle(
      color: colors.ink,
      fontSize: 46,
      height: 1.15,
      fontWeight: FontWeight.w700,
      fontFamily: serif,
    );
    final calm = MediaQuery.disableAnimationsOf(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 12),
      child: Semantics(
        label: letters.isEmpty
            ? 'Spell the word'
            : 'Spelled so far: ${letters.split('').join(', ')}',
        excludeSemantics: true,
        child: letters.isEmpty
            ? Text(
                'Spell it for me, letter by letter',
                textAlign: TextAlign.center,
                style: style.copyWith(fontSize: 28, height: 1.25),
              )
            : FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final (i, letter) in letters.split('').indexed)
                      TweenAnimationBuilder(
                        // A letter that turns out to be another springs again.
                        key: ValueKey((i, letter)),
                        tween: Tween(begin: calm ? 1.0 : 0.0, end: 1.0),
                        duration: const Duration(milliseconds: 380),
                        builder: (_, t, child) {
                          final spring = Curves.easeOutBack.transform(t);
                          return Opacity(
                            opacity: t,
                            child: Transform.translate(
                              offset: Offset(0, 22 * (1 - spring)),
                              child: child,
                            ),
                          );
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 3),
                          child: Text(letter, style: style),
                        ),
                      ),
                  ],
                ),
              ),
      ),
    );
  }
}
