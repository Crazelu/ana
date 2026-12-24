import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../history/history.dart';
import 'credits_page.dart';
import 'glass.dart';
import 'theme.dart';

/// The words asked for so far, by day.
class HistoryPage extends StatelessWidget {
  const HistoryPage({super.key, required this.history, required this.onAsk});

  final History history;
  final void Function(String word) onAsk;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: glassBar(
      context,
      'Your words',
      actions: [
        GlassButton(
          tooltip: 'Dictionary and speech credits',
          icon: Icons.info_outline,
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute<void>(builder: (_) => const CreditsPage()),
          ),
        ),
      ],
    ),
    body: ListenableBuilder(
      listenable: history,
      builder: (context, _) {
        final words = history.words;
        if (words.isEmpty) return const _Empty();
        final now = DateTime.now();
        return ListView.builder(
          padding: const EdgeInsets.fromLTRB(0, 4, 0, 40),
          itemCount: words.length,
          // Keeps rows from starting over when one above them goes.
          findChildIndexCallback: (key) {
            final i = words.indexWhere((w) => ValueKey(w.word) == key);
            return i < 0 ? null : i;
          },
          itemBuilder: (context, i) {
            final past = words[i];
            final day = dayLabel(past.lastAsked, now);
            final first =
                i == 0 || dayLabel(words[i - 1].lastAsked, now) != day;
            return Column(
              key: ValueKey(past.word),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (first)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 20, 20, 10),
                    child: Text(
                      day,
                      style: TextStyle(
                        color: AnaColors.of(context).faint,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                _Arrive(
                  index: i,
                  child: _PastWordTile(
                    past: past,
                    onTap: () {
                      Navigator.pop(context);
                      onAsk(past.word);
                    },
                    onRemove: () => _remove(context, past),
                  ),
                ),
              ],
            );
          },
        );
      },
    ),
  );

  void _remove(BuildContext context, PastWord past) {
    history.remove(past);
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text('Removed “${past.word}”'),
          persist: false,
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () => history.restore(past),
          ),
        ),
      );
  }
}

const _months = [
  'January', 'February', 'March', 'April', 'May', 'June', 'July', //
  'August', 'September', 'October', 'November', 'December',
];

String dayLabel(DateTime day, DateTime now) {
  final days = DateTime.utc(
    now.year,
    now.month,
    now.day,
  ).difference(DateTime.utc(day.year, day.month, day.day)).inDays;
  return switch (days) {
    0 => 'Today',
    1 => 'Yesterday',
    _ =>
      '${day.day} ${_months[day.month - 1]}'
          '${day.year == now.year ? '' : ' ${day.year}'}',
  };
}

class _PastWordTile extends StatelessWidget {
  const _PastWordTile({
    required this.past,
    required this.onTap,
    required this.onRemove,
  });

  final PastWord past;
  final VoidCallback onTap;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final colors = AnaColors.of(context);
    return _SlideToRemove(
      id: past.word,
      onRemove: onRemove,
      child: Material(
        color: colors.card,
        borderRadius: BorderRadius.circular(_SlideToRemove.radius),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        past.word,
                        style: TextStyle(
                          color: colors.ink,
                          fontSize: 21,
                          fontWeight: FontWeight.w700,
                          fontFamily: serif,
                        ),
                      ),
                    ),
                    if (past.count > 1)
                      Text(
                        'asked ${past.count} times',
                        style: TextStyle(color: colors.faint, fontSize: 13),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  past.gloss,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.faint,
                    fontSize: 15,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Slides aside to the left, drawing out a bin from the right.
class _SlideToRemove extends StatefulWidget {
  const _SlideToRemove({
    required this.id,
    required this.onRemove,
    required this.child,
  });

  static const radius = 18.0;

  final String id;
  final VoidCallback onRemove;
  final Widget child;

  @override
  State<_SlideToRemove> createState() => _SlideToRemoveState();
}

class _SlideToRemoveState extends State<_SlideToRemove> {
  static const _margin = 20.0;
  static const _gap = 8.0;

  /// How far the row has slid, and whether letting go now removes it.
  final _slide = ValueNotifier((0.0, false));
  bool _leaving = false;

  @override
  void dispose() {
    _slide.dispose();
    super.dispose();
  }

  void _onUpdate(DismissUpdateDetails details) {
    if (details.reached && !details.previousReached) {
      HapticFeedback.mediumImpact();
    }
    _slide.value = (details.progress, details.reached);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => Stack(
      children: [
        Positioned(
          top: 0,
          right: _margin,
          bottom: _gap,
          child: AnimatedOpacity(
            opacity: _leaving ? 0 : 1,
            duration: const Duration(milliseconds: 160),
            child: ValueListenableBuilder(
              valueListenable: _slide,
              builder: (context, slide, _) {
                // Never wider than the row it replaces.
                final width = (slide.$1 * constraints.maxWidth - _gap).clamp(
                  0.0,
                  constraints.maxWidth - 2 * _margin,
                );
                return SizedBox(
                  width: width,
                  child: _Bin(width: width, armed: slide.$2),
                );
              },
            ),
          ),
        ),
        Dismissible(
          key: ValueKey(widget.id),
          direction: DismissDirection.endToStart,
          dismissThresholds: const {DismissDirection.endToStart: 0.35},
          onUpdate: _onUpdate,
          onResize: () {
            if (!_leaving) setState(() => _leaving = true);
          },
          onDismissed: (_) => widget.onRemove(),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(_margin, 0, _margin, _gap),
            child: widget.child,
          ),
        ),
      ],
    ),
  );
}

/// What a row uncovers. It fills with colour once letting go would remove it.
class _Bin extends StatelessWidget {
  const _Bin({required this.width, required this.armed});

  final double width;
  final bool armed;

  @override
  Widget build(BuildContext context) {
    if (width == 0) return const SizedBox();
    final colors = AnaColors.of(context);
    final ink = armed ? AnaColors.bottle : colors.ink;
    // Grows out of nothing, and only then stretches.
    final grown = Curves.easeOut.transform((width / 72).clamp(0, 1));
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      alignment: Alignment.center,
      padding: EdgeInsets.symmetric(horizontal: 14 * grown),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: armed ? AnaColors.coral : colors.tint,
        borderRadius: BorderRadius.circular(_SlideToRemove.radius),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          children: [
            AnimatedSize(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              alignment: Alignment.centerRight,
              child: armed
                  ? Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: Text(
                        'Remove',
                        style: TextStyle(
                          color: ink,
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    )
                  : const SizedBox(),
            ),
            AnimatedScale(
              scale: armed ? 1.2 : 0.6 + 0.4 * grown,
              duration: const Duration(milliseconds: 260),
              curve: armed ? Curves.easeOutBack : Curves.easeOut,
              child: Icon(
                armed ? Icons.delete : Icons.delete_outline,
                color: ink,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Slides the first screenful of rows in, one after another.
class _Arrive extends StatefulWidget {
  const _Arrive({required this.index, required this.child});

  final int index;
  final Widget child;

  @override
  State<_Arrive> createState() => _ArriveState();
}

class _ArriveState extends State<_Arrive> {
  /// Where it was at first, as it may move up later.
  late final index = widget.index;

  @override
  Widget build(BuildContext context) {
    final child = widget.child;
    if (index > 9 || MediaQuery.disableAnimationsOf(context)) return child;
    return TweenAnimationBuilder(
      tween: Tween(begin: 0.0, end: 1.0),
      duration: Duration(milliseconds: 320 + index * 45),
      curve: Interval(index * 0.05, 1, curve: Curves.easeOutCubic),
      child: child,
      builder: (_, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, 28 * (1 - t)),
          child: child,
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(40),
      child: Text(
        'Words you ask about will collect here.',
        textAlign: TextAlign.center,
        style: TextStyle(color: AnaColors.of(context).faint, fontSize: 18),
      ),
    ),
  );
}
