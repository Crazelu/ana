import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../companion.dart';
import '../dictionary/entry.dart';
import '../phrasing.dart';
import 'theme.dart';

/// Everything Ana has on the current word, with what she is saying lit up.
class WordCard extends StatelessWidget {
  const WordCard({
    super.key,
    required this.answer,
    required this.progress,
    required this.onAsk,
    required this.onWrongWord,
    required this.onReadAloud,
  });

  final Answer answer;
  final ValueListenable<int> progress;
  final void Function(String word) onAsk;
  final void Function(String word) onWrongWord;
  final VoidCallback onReadAloud;

  @override
  Widget build(BuildContext context) {
    final colors = AnaColors.of(context);
    final entry = answer.entry;
    final topic = answer.speech.topic;
    final sense = entry.senses[answer.sense];
    final synonyms = entry.synonymsFor(answer.sense);
    final example = entry.exampleFor(answer.sense);
    final others = [
      for (var i = 0; i < entry.senses.length; i++)
        if (i != answer.sense) (i, entry.senses[i]),
    ];

    Widget reading(String text, TextStyle style, Topic when) =>
        topic == when && answer.speech.bodyStart > 0
        ? _ReadAlong(
            text: text,
            style: style,
            progress: progress,
            start: answer.speech.bodyStart,
          )
        : Text(text, style: style);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Headword(entry.word, key: ValueKey(entry.word)),
        Row(
          children: [
            Expanded(
              child: Text(
                [
                  ?sense.partOfSpeech,
                  if (entry.askedAs case final asked?) 'you asked for “$asked”',
                ].join(' · '),
                style: TextStyle(
                  color: colors.faint,
                  fontSize: 16,
                  fontStyle: FontStyle.italic,
                  fontFamily: serif,
                ),
              ),
            ),
            IconButton(
              tooltip: 'Read it out loud',
              icon: const Icon(Icons.volume_up_outlined),
              color: colors.faint,
              onPressed: onReadAloud,
            ),
          ],
        ),
        const SizedBox(height: 4),
        reading(
          sense.definition,
          TextStyle(
            color: colors.ink,
            fontSize: 23,
            height: 1.38,
            fontFamily: serif,
          ),
          Topic.definition,
        ),
        if (synonyms.words.isNotEmpty) ...[
          const SizedBox(height: 24),
          _Label(switch (synonyms.kind) {
            SynonymKind.exact => 'Synonyms',
            SynonymKind.near => 'Close in meaning',
            SynonymKind.otherMeaning => 'Synonyms for another meaning',
          }),
          _Chips(
            // Asking for them makes them pop in again.
            key: ValueKey((entry.word, answer.sense, topic == Topic.synonyms)),
            words: synonyms.words,
            filled: true,
            onTap: onAsk,
          ),
        ],
        if (example != null &&
            (example.sense == answer.sense || topic == Topic.example)) ...[
          const SizedBox(height: 24),
          _Label(
            example.sense == answer.sense
                ? 'For example'
                : 'With another meaning',
          ),
          reading(
            example.text,
            TextStyle(
              color: colors.ink,
              fontSize: 18,
              height: 1.4,
              fontFamily: serif,
              fontStyle: FontStyle.italic,
            ),
            Topic.example,
          ),
        ],
        if (answer.doubts > 0) ...[
          const SizedBox(height: 24),
          _Label('Not your word? Say “no”, or $tap'),
          _Chips(
            key: ValueKey(answer.soundsLike.first),
            words: answer.soundsLike.take(answer.doubts).toList(),
            filled: false,
            onTap: onWrongWord,
          ),
        ],
        if (others.isNotEmpty) ...[
          const SizedBox(height: 28),
          _Label(
            others.length == 1
                ? 'Another meaning'
                : '${others.length} other meanings',
          ),
          for (final (_, other) in others.take(12)) _OtherSense(other),
        ],
      ],
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      text,
      style: TextStyle(
        color: AnaColors.of(context).faint,
        fontSize: 14,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}

class _OtherSense extends StatelessWidget {
  const _OtherSense(this.sense);
  final Sense sense;

  @override
  Widget build(BuildContext context) {
    final colors = AnaColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Text.rich(
        TextSpan(
          children: [
            if (sense.partOfSpeech case final pos?)
              TextSpan(
                text: '$pos  ',
                style: TextStyle(
                  color: colors.faint,
                  fontStyle: FontStyle.italic,
                ),
              ),
            TextSpan(text: sense.definition),
          ],
        ),
        style: TextStyle(
          color: colors.ink,
          fontSize: 16,
          height: 1.4,
          fontFamily: serif,
        ),
      ),
    );
  }
}

/// The word, bouncing in letter by letter.
class _Headword extends StatefulWidget {
  const _Headword(this.word, {super.key});
  final String word;

  @override
  State<_Headword> createState() => _HeadwordState();
}

class _HeadwordState extends State<_Headword>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: 420 + widget.word.length * 28),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
    } else if (_controller.isDismissed) {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final letters = widget.word.characters.toList();
    final style = TextStyle(
      color: AnaColors.of(context).ink,
      fontSize: 46,
      height: 1.15,
      fontWeight: FontWeight.w700,
      fontFamily: serif,
    );
    return Semantics(
      header: true,
      label: widget.word,
      excludeSemantics: true,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Row(
          children: [
            for (final (i, letter) in letters.indexed)
              _Pop(
                animation: _controller,
                from: 0.6 * i / letters.length,
                child: Text(letter, style: style),
              ),
          ],
        ),
      ),
    );
  }
}

/// Springs its child up into place over part of [animation].
class _Pop extends StatelessWidget {
  const _Pop({
    required this.animation,
    required this.from,
    required this.child,
  });

  final Animation<double> animation;
  final double from;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = CurvedAnimation(
      parent: animation,
      curve: Interval(from, from + 0.4),
    );
    return FadeTransition(
      opacity: t,
      child: AnimatedBuilder(
        animation: t,
        builder: (_, child) {
          final spring = Curves.easeOutBack.transform(t.value);
          return Transform.translate(
            offset: Offset(0, 22 * (1 - spring)),
            child: Transform.scale(scale: 0.6 + 0.4 * spring, child: child),
          );
        },
        child: child,
      ),
    );
  }
}

class _Chips extends StatefulWidget {
  const _Chips({
    super.key,
    required this.words,
    required this.filled,
    required this.onTap,
  });

  final List<String> words;
  final bool filled;
  final void Function(String word) onTap;

  @override
  State<_Chips> createState() => _ChipsState();
}

class _ChipsState extends State<_Chips> with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
    } else if (_controller.isDismissed) {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AnaColors.of(context);
    return Wrap(
      spacing: 8,
      children: [
        for (final (i, word) in widget.words.indexed)
          _Pop(
            animation: _controller,
            from: 0.6 * i / widget.words.length,
            child: ActionChip(
              label: Text(word),
              onPressed: () => widget.onTap(word),
              shape: const StadiumBorder(),
              side: widget.filled
                  ? BorderSide.none
                  : BorderSide(color: colors.faint.withValues(alpha: 0.5)),
              backgroundColor: widget.filled ? colors.tint : colors.card,
              labelStyle: TextStyle(color: colors.ink, fontSize: 16),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
            ),
          ),
      ],
    );
  }
}

/// Text that fills with ink as it is read out.
class _ReadAlong extends StatelessWidget {
  const _ReadAlong({
    required this.text,
    required this.style,
    required this.progress,
    required this.start,
  });

  final String text;
  final TextStyle style;
  final ValueListenable<int> progress;
  final int start;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: progress,
    builder: (context, offset, _) {
      final read = (offset - start).clamp(0, text.length);
      return Text.rich(
        TextSpan(
          style: style,
          children: [
            TextSpan(text: text.substring(0, read)),
            TextSpan(
              text: text.substring(read),
              style: TextStyle(color: style.color!.withValues(alpha: 0.55)),
            ),
          ],
        ),
      );
    },
  );
}
