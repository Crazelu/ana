import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../companion.dart';
import 'ana_face.dart';
import 'glass.dart';
import 'history_page.dart';
import 'search_overlay.dart';
import 'spelling_view.dart';
import 'theme.dart';
import 'voice_sheet.dart';
import 'word_card.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.companion});

  final Companion companion;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage>
    with SingleTickerProviderStateMixin {
  late final AppLifecycleListener _lifecycle;
  final _scroll = ScrollController();
  final _page = FocusNode();
  late final _search = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 460),
    reverseDuration: const Duration(milliseconds: 340),
  )..addStatusListener((_) => setState(() {}));
  late final _searchCurve = CurvedAnimation(
    parent: _search,
    curve: Curves.easeInOutCubic,
    reverseCurve: Curves.easeInOutCubic,
  );
  Answer? _shown;

  Companion get _ana => widget.companion;

  @override
  void initState() {
    super.initState();
    _ana.addListener(_onChange);
    _lifecycle = AppLifecycleListener(
      // Perhaps back from allowing the microphone in Settings.
      onResume: () {
        if (_ana.phase == Phase.needsMicrophone) _ana.wake();
      },
    );
  }

  /// A new answer starts at the top.
  void _onChange() {
    if (identical(_ana.answer, _shown)) return;
    _shown = _ana.answer;
    if (_scroll.hasClients && _scroll.offset > 0) {
      _scroll.animateTo(
        0,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  void dispose() {
    _ana.removeListener(_onChange);
    _lifecycle.dispose();
    _searchCurve.dispose();
    _search.dispose();
    _page.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _openHistory() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => HistoryPage(history: _ana.history, onAsk: _ana.ask),
    ),
  );

  bool get _searching => _search.isForwardOrCompleted;

  void _openSearch() {
    if (MediaQuery.disableAnimationsOf(context)) {
      _search.forward(from: 0.99);
    } else {
      _search.forward();
    }
  }

  void _closeSearch() {
    if (MediaQuery.disableAnimationsOf(context)) {
      _search.reverse(from: 0.01);
    } else {
      _search.reverse();
    }
    // Or the keyboard shortcuts would stop working.
    _page.requestFocus();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_searching,
    onPopInvokedWithResult: (popped, _) {
      if (!popped) _closeSearch();
    },
    child: CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyF, meta: true): _openSearch,
        const SingleActivator(LogicalKeyboardKey.keyF, control: true):
            _openSearch,
        if (_searching)
          const SingleActivator(LogicalKeyboardKey.escape): _closeSearch,
      },
      child: Focus(
        focusNode: _page,
        autofocus: true,
        includeSemantics: false,
        child: Scaffold(
          // Only the search needs to make way for a keyboard.
          resizeToAvoidBottomInset: false,
          body: SafeArea(
            child: Stack(
              children: [
                ListenableBuilder(
                  listenable: _ana,
                  builder: (context, _) => Column(
                    children: [
                      _TopBar(
                        companion: _ana,
                        searching: _searchCurve,
                        onVoice: () => showVoices(context, _ana),
                        onHistory: _openHistory,
                      ),
                      Expanded(
                        child: _Recede(
                          by: _searchCurve,
                          onTap: _searching ? _closeSearch : null,
                          child: Column(
                            children: [
                              Expanded(child: _body(context)),
                              _Status(companion: _ana),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Positioned.fill(
                  bottom: MediaQuery.viewInsetsOf(context).bottom,
                  child: SearchOverlay(
                    companion: _ana,
                    open: _searchCurve,
                    onOpen: _openSearch,
                    onClose: _closeSearch,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _body(BuildContext context) {
    final answer = _ana.answer;
    final spelling = _ana.phase == Phase.speaking ? null : _ana.spelling;
    final face = Semantics(
      container: true,
      button: true,
      onTap: _ana.poke,
      label: _pokeLabel(_ana.phase),
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _ana.poke,
        child: AnaFace(
          phase: _ana.phase,
          level: _ana.level,
          progress: _ana.progress,
        ),
      ),
    );
    final below = AnimatedSwitcher(
      // The old card clears before the new one arrives.
      duration: const Duration(milliseconds: 350),
      reverseDuration: const Duration(milliseconds: 110),
      switchInCurve: const Interval(0.3, 1, curve: Curves.easeOutCubic),
      layoutBuilder: (current, previous) => Stack(
        alignment: Alignment.topCenter,
        children: [...previous, ?current],
      ),
      child: spelling != null
          ? SpellingView(key: const ValueKey('spelling'), letters: spelling)
          : answer == null
          ? _Welcome(key: const ValueKey('welcome'), companion: _ana)
          : SingleChildScrollView(
              key: ValueKey(answer.entry.word),
              controller: _scroll,
              padding: const EdgeInsets.fromLTRB(28, 4, 28, 28),
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: WordCard(
                    answer: answer,
                    progress: _ana.progress,
                    onAsk: _ana.ask,
                    onWrongWord: _ana.pickInstead,
                    onReadAloud: _ana.readAloud,
                  ),
                ),
              ),
            ),
    );
    return LayoutBuilder(
      builder: (context, size) {
        if (size.maxWidth > size.maxHeight) {
          return Row(
            children: [
              SizedBox(width: size.maxWidth * 0.36, child: face),
              Expanded(child: below),
            ],
          );
        }
        // Her face gets what the text below leaves, within limits.
        final most = size.maxHeight * 0.73;
        return Column(
          children: [
            Expanded(
              child: SizedBox(width: double.infinity, child: face),
            ),
            AnimatedContainer(
              duration: const Duration(milliseconds: 600),
              curve: Curves.easeInOutCubicEmphasized,
              constraints: BoxConstraints(
                minWidth: size.maxWidth,
                minHeight: answer == null ? size.maxHeight * 0.44 : most,
                maxHeight: most,
              ),
              child: AnimatedSize(
                duration: const Duration(milliseconds: 400),
                curve: Curves.easeInOutCubicEmphasized,
                alignment: Alignment.topCenter,
                child: below,
              ),
            ),
          ],
        );
      },
    );
  }
}

final _tapNow = tap[0].toUpperCase() + tap.substring(1);

String _pokeLabel(Phase phase) => switch (phase) {
  Phase.speaking => 'Stop talking',
  Phase.listening || Phase.hearing || Phase.thinking => 'Pause listening',
  Phase.paused || Phase.failed => 'Start listening',
  Phase.needsMicrophone => 'Allow the microphone',
  Phase.waking => 'Ana is waking up',
};

/// Moves its [child] into the background, out of reach.
class _Recede extends StatelessWidget {
  const _Recede({required this.by, required this.onTap, required this.child});

  final Animation<double> by;

  /// What tapping the background does, or null while it isn't one.
  final VoidCallback? onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    excludeFromSemantics: true,
    onTap: onTap,
    child: IgnorePointer(
      ignoring: onTap != null,
      child: ExcludeSemantics(
        excluding: onTap != null,
        child: AnimatedBuilder(
          animation: by,
          child: RepaintBoundary(child: child),
          builder: (_, child) => Transform.scale(
            scale: 1 - 0.05 * by.value,
            child: Opacity(
              opacity: 1 - 0.65 * by.value,
              child: ImageFiltered(
                enabled: by.value > 0,
                imageFilter: ImageFilter.blur(
                  sigmaX: 9 * by.value,
                  sigmaY: 9 * by.value,
                  tileMode: TileMode.decal,
                ),
                child: child,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Shortens big numbers: 999, 1k, 1.2k, 12k.
String shortCount(int count) {
  if (count < 1000) return '$count';
  final (unit, letter) = count < 1000000 ? (1000, 'k') : (1000000, 'm');
  final tenths = count * 10 ~/ unit;
  // Never rounded up, so nobody is told of words they haven't asked for.
  return tenths >= 100 || tenths % 10 == 0
      ? '${tenths ~/ 10}$letter'
      : '${tenths ~/ 10}.${tenths % 10}$letter';
}

/// Everything at the top but the search button, for which it leaves room.
class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.companion,
    required this.searching,
    required this.onVoice,
    required this.onHistory,
  });

  final Companion companion;
  final Animation<double> searching;
  final VoidCallback onVoice;
  final VoidCallback onHistory;

  @override
  Widget build(BuildContext context) {
    final colors = AnaColors.of(context);
    // Out of the way before the search field gets there.
    final gone = CurvedAnimation(
      parent: searching,
      curve: const Interval(0, 0.6),
    );
    final here = ReverseAnimation(gone);
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.4,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          28,
          8,
          SearchOverlay.margin + GlassButton.size + 8,
          0,
        ),
        child: Row(
          children: [
            FadeTransition(
              opacity: here,
              child: Text(
                'Ana',
                style: TextStyle(
                  color: colors.ink,
                  fontSize: 26,
                  fontWeight: FontWeight.w700,
                  fontFamily: serif,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Align(
                alignment: Alignment.centerRight,
                child: ScaleTransition(
                  scale: here,
                  alignment: Alignment.centerRight,
                  child: ListenableBuilder(
                    listenable: companion.history,
                    builder: (_, _) => _WordCount(
                      count: companion.history.words.length,
                      onPressed: onHistory,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            ScaleTransition(
              scale: here,
              child: GlassButton(
                tooltip: 'Ana’s voice',
                icon: Icons.record_voice_over_outlined,
                onPressed: onVoice,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Opens the history. Says less where there is little room.
class _WordCount extends StatelessWidget {
  const _WordCount({required this.count, required this.onPressed});

  final int count;
  final VoidCallback onPressed;

  static const _icon = 22.0, _gap = 8.0, _inset = 14.0;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      inherit: false,
      color: AnaColors.of(context).ink,
      fontSize: 16,
      fontWeight: FontWeight.w500,
      fontFamily: DefaultTextStyle.of(context).style.fontFamily,
      textBaseline: TextBaseline.alphabetic,
    );
    final full = switch (count) {
      0 => 'Your words',
      1 => '1 word',
      _ => '${shortCount(count)} words',
    };
    return LayoutBuilder(
      builder: (context, size) {
        final painter = TextPainter(
          text: TextSpan(text: full, style: style),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout();
        final needed = painter.width.ceil() + _icon + _gap + 2 * _inset;
        painter.dispose();
        final label = needed <= size.maxWidth
            ? full
            : count == 0
            ? null
            : shortCount(count);
        return Semantics(
          container: true,
          button: true,
          label: count == 0 ? 'Your words' : 'Your words: $count',
          excludeSemantics: true,
          onTap: onPressed,
          child: Glass(
            child: InkWell(
              customBorder: const StadiumBorder(),
              onTap: onPressed,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: _inset),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.auto_stories_outlined,
                          size: _icon,
                          color: style.color,
                        ),
                        if (label != null) ...[
                          const SizedBox(width: _gap),
                          AnimatedSwitcher(
                            duration: const Duration(milliseconds: 300),
                            transitionBuilder: (child, t) => ScaleTransition(
                              scale: CurvedAnimation(
                                parent: t,
                                curve: Curves.easeOutBack,
                              ),
                              child: child,
                            ),
                            child: Text(
                              label,
                              key: ValueKey(label),
                              maxLines: 1,
                              softWrap: false,
                              style: style,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Shown until the first word: what to say, or what is needed first.
class _Welcome extends StatelessWidget {
  const _Welcome({super.key, required this.companion});

  final Companion companion;

  @override
  Widget build(BuildContext context) {
    final colors = AnaColors.of(context);
    final title = TextStyle(
      color: colors.ink,
      fontSize: 28,
      height: 1.25,
      fontWeight: FontWeight.w700,
      fontFamily: serif,
    );
    final body = TextStyle(color: colors.faint, fontSize: 17, height: 1.45);

    final children = switch (companion.phase) {
      Phase.needsMicrophone => [
        Text('Read. I’ll listen for the hard words.', style: title),
        const SizedBox(height: 12),
        Text(
          'Say a word and I’ll tell you what it means. I keep listening while '
          'Ana is open, even with the screen off. Everything stays on this '
          'device.',
          style: body,
        ),
        const SizedBox(height: 24),
        FilledButton(
          onPressed: companion.allowMicrophone,
          style: FilledButton.styleFrom(
            backgroundColor: AnaColors.marigold,
            foregroundColor: AnaColors.bottle,
            minimumSize: const Size(200, 56),
            textStyle: const TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w600,
            ),
          ),
          child: const Text('Allow microphone'),
        ),
        if (companion.notice != null)
          TextButton(
            onPressed: companion.ears.openSettings,
            child: const Text('Open Settings'),
          ),
      ],
      Phase.paused => [
        Text('Taking a nap', style: title),
        const SizedBox(height: 12),
        Text('$_tapNow me when you’re reading again.', style: body),
      ],
      Phase.failed => [
        Text('Something went wrong', style: title),
        const SizedBox(height: 12),
        Text('$_tapNow me to try listening again.', style: body),
      ],
      Phase.waking => [Text('Waking up…', style: title)],
      _ => [
        Text('Met a new word?', style: title),
        const SizedBox(height: 12),
        _Prompts(style: body),
      ],
    };
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 36),
      child: Column(
        children: [
          for (final child in children)
            child is Text
                ? Text(
                    child.data!,
                    style: child.style,
                    textAlign: TextAlign.center,
                  )
                : child,
        ],
      ),
    );
  }
}

/// Cycles through things to say.
class _Prompts extends StatefulWidget {
  const _Prompts({required this.style});
  final TextStyle style;

  @override
  State<_Prompts> createState() => _PromptsState();
}

class _PromptsState extends State<_Prompts> {
  static const _prompts = [
    'Say “incredulous”',
    'Say “what does laconic mean?”',
    'Then say “synonym”',
    'Or “use it in a sentence”',
    'If I mishear, just say “no”',
    'Or spell it: “G, A, U, N, T”',
  ];

  late final Timer _timer;
  int _index = 0;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(
      const Duration(milliseconds: 3200),
      (_) => setState(() => _index = (_index + 1) % _prompts.length),
    );
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: const Duration(milliseconds: 450),
    transitionBuilder: (child, t) => FadeTransition(
      opacity: t,
      child: SlideTransition(
        position: Tween(
          begin: const Offset(0, 0.4),
          end: Offset.zero,
        ).animate(CurvedAnimation(parent: t, curve: Curves.easeOutCubic)),
        child: child,
      ),
    ),
    child: Text(
      _prompts[_index],
      key: ValueKey(_index),
      textAlign: TextAlign.center,
      style: widget.style,
    ),
  );
}

/// What Ana is doing right now, in words.
class _Status extends StatelessWidget {
  const _Status({required this.companion});
  final Companion companion;

  @override
  Widget build(BuildContext context) {
    final colors = AnaColors.of(context);
    final phase = companion.phase;
    final text =
        (phase == Phase.failed && companion.notice != null
            ? '${companion.notice}. $_tapNow me to try again.'
            : companion.notice) ??
        switch (phase) {
          Phase.waking => 'Getting ready',
          Phase.needsMicrophone => '',
          Phase.listening when companion.spelling != null => 'Keep spelling',
          Phase.listening => 'Listening',
          Phase.hearing => 'I hear you',
          Phase.thinking => 'Looking it up',
          Phase.speaking => 'Say “stop” or $tap me',
          Phase.paused => 'Paused',
          Phase.failed => 'Not listening',
        };
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 8, 28, 14),
      child: Semantics(
        container: true,
        liveRegion: true,
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 200),
          child: Text(
            text,
            key: ValueKey(text),
            textAlign: TextAlign.center,
            style: TextStyle(color: colors.faint, fontSize: 15),
          ),
        ),
      ),
    );
  }
}
