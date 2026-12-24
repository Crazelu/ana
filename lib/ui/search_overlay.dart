import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../companion.dart';
import 'glass.dart';
import 'theme.dart';

/// Asking by typing, for when talking isn't an option.
///
/// Lies over the page. While [open] is 0 it is just a button in the top right
/// corner, which grows into a text field as [open] goes to 1.
class SearchOverlay extends StatefulWidget {
  const SearchOverlay({
    super.key,
    required this.companion,
    required this.open,
    required this.onOpen,
    required this.onClose,
  });

  /// How far everything stays from the edges.
  static const margin = 16.0;

  final Companion companion;
  final Animation<double> open;
  final VoidCallback onOpen;
  final VoidCallback onClose;

  @override
  State<SearchOverlay> createState() => _SearchOverlayState();
}

class _SearchOverlayState extends State<SearchOverlay> {
  final _field = TextEditingController();
  final _focus = FocusNode();
  List<String> _suggestions = const [];

  /// What Ana was asked for last, if she doesn't have it.
  String? _unknown;

  @override
  void initState() {
    super.initState();
    widget.open.addStatusListener(_onStatus);
  }

  @override
  void dispose() {
    widget.open.removeStatusListener(_onStatus);
    _field.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _onStatus(AnimationStatus status) {
    switch (status) {
      case AnimationStatus.forward:
        // The field is only there from the next frame on.
        if (!_touch) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _focus.requestFocus();
          });
        }
      case AnimationStatus.reverse:
        _focus.unfocus();
      case AnimationStatus.dismissed:
        _field.clear();
        setState(() {
          _suggestions = const [];
          _unknown = null;
        });
      case AnimationStatus.completed:
        _focus.requestFocus();
    }
  }

  /// Loading an on-screen keyboard would make the animation stutter, so there
  /// it comes afterwards.
  static final _touch = switch (defaultTargetPlatform) {
    TargetPlatform.iOS || TargetPlatform.android => true,
    _ => false,
  };

  Future<void> _suggest(String typed) async {
    final found = await widget.companion.dictionary.startingWith(typed);
    if (!mounted || _field.text != typed) return;
    setState(() {
      _suggestions = found;
      _unknown = null;
    });
  }

  Future<void> _ask(String typed) async {
    if (typed.trim().isEmpty) return _focus.requestFocus();
    if (await widget.companion.look(typed)) {
      if (mounted) widget.onClose();
    } else if (mounted) {
      setState(() => _unknown = typed.trim());
      _focus.requestFocus();
    }
  }

  void _clear() {
    _field.clear();
    _suggest('');
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, size) => AnimatedBuilder(
      animation: widget.open,
      builder: (context, _) {
        const margin = SearchOverlay.margin;
        const closed = GlassButton.size;
        final t = widget.open.value;
        final width = math.min(size.maxWidth - 2 * margin, 600.0);
        final height = math.max(
          56.0,
          MediaQuery.textScalerOf(context).scale(22) * 1.3 + 20,
        );
        return Stack(
          children: [
            Positioned(
              top: 8,
              right: margin,
              width: lerpDouble(closed, width, t),
              height: lerpDouble(closed, height, t),
              // The same glass throughout, as new glass takes a moment to show.
              child: Glass(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (t > 0) _input(context, t, width, height),
                    if (t < 0.4)
                      Align(
                        alignment: Alignment.centerRight,
                        child: Opacity(
                          opacity: 1 - const Interval(0, 0.4).transform(t),
                          child: IconButton(
                            tooltip: 'Type a word',
                            icon: const Icon(Icons.search, size: 24),
                            color: AnaColors.of(context).ink,
                            constraints: const BoxConstraints.tightFor(
                              width: closed,
                              height: closed,
                            ),
                            onPressed: t == 0 ? widget.onOpen : null,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            // Always there, as making glass takes a moment too.
            Positioned(
              top: 8 + height + 10,
              right: margin,
              width: width,
              child: Offstage(
                offstage: t == 0,
                child: Transform.scale(
                  // Drops out of the field once that is mostly there.
                  scale: const Interval(0.35, 1).transform(t),
                  alignment: Alignment.topRight,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: math.max(
                        0,
                        size.maxHeight - height - 18 - margin,
                      ),
                    ),
                    child: Glass(radius: 28, child: _results(context)),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    ),
  );

  /// Laid out at its final size from the start, and uncovered as it grows.
  Widget _input(BuildContext context, double t, double width, double height) {
    final colors = AnaColors.of(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(height / 2),
      child: OverflowBox(
        alignment: Alignment.centerRight,
        minWidth: width,
        maxWidth: width,
        minHeight: height,
        maxHeight: height,
        child: Opacity(
          opacity: const Interval(0.4, 0.9).transform(t),
          child: Row(
            children: [
              const SizedBox(width: 4),
              IconButton(
                tooltip: 'Back',
                icon: const Icon(Icons.arrow_back),
                color: colors.ink,
                onPressed: widget.onClose,
              ),
              Expanded(
                child: TextField(
                  controller: _field,
                  focusNode: _focus,
                  autocorrect: false,
                  enableSuggestions: false,
                  textInputAction: TextInputAction.search,
                  onChanged: _suggest,
                  onSubmitted: _ask,
                  // Or it would lose focus when there is no such word.
                  onEditingComplete: () {},
                  cursorColor: colors.ink,
                  style: TextStyle(
                    color: colors.ink,
                    fontSize: 22,
                    fontFamily: serif,
                  ),
                  decoration: InputDecoration.collapsed(
                    hintText: 'Type a word',
                    hintStyle: TextStyle(color: colors.faint),
                  ),
                ),
              ),
              ValueListenableBuilder(
                valueListenable: _field,
                builder: (_, value, _) => value.text.isEmpty
                    ? const SizedBox(width: 20)
                    : IconButton(
                        tooltip: 'Clear',
                        icon: const Icon(Icons.close),
                        color: colors.ink,
                        onPressed: _clear,
                      ),
              ),
              const SizedBox(width: 4),
            ],
          ),
        ),
      ),
    );
  }

  Widget _results(BuildContext context) {
    final colors = AnaColors.of(context);
    final unknown = _unknown;
    final empty = _field.text.trim().isEmpty;
    final message = unknown != null
        ? 'I don’t have “$unknown”. Is it spelled right?'
        : empty
        ? 'I’ll show you what it means without saying it out loud.'
        : _suggestions.isEmpty
        ? 'I don’t know a word like that.'
        : null;
    return AnimatedSize(
      duration: _calm(context, const Duration(milliseconds: 260)),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          if (message != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
              child: Semantics(
                container: true,
                liveRegion: true,
                child: Text(
                  message,
                  style: TextStyle(
                    color: colors.ink,
                    fontSize: 16,
                    height: 1.4,
                  ),
                ),
              ),
            ),
          if (unknown == null)
            for (final (i, word) in _suggestions.indexed)
              _Appear(
                key: ValueKey(word),
                delay: i,
                child: _Suggestion(
                  word: word,
                  typed: _field.text.trimLeft().length,
                  onTap: () => _ask(word),
                ),
              ),
        ],
      ),
    );
  }
}

Duration _calm(BuildContext context, Duration duration) =>
    MediaQuery.disableAnimationsOf(context) ? Duration.zero : duration;

/// Lets its [child] rise into place, later the higher its [delay].
class _Appear extends StatelessWidget {
  const _Appear({super.key, required this.delay, required this.child});

  final int delay;
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder(
    tween: Tween(begin: 0.0, end: 1.0),
    duration: _calm(context, Duration(milliseconds: 220 + delay * 35)),
    curve: Interval(delay * 0.07, 1, curve: Curves.easeOutCubic),
    child: child,
    builder: (_, t, child) => Opacity(
      opacity: t,
      child: Transform.translate(offset: Offset(0, 14 * (1 - t)), child: child),
    ),
  );
}

/// A word that begins with what has been typed, the rest of it standing out.
class _Suggestion extends StatelessWidget {
  const _Suggestion({
    required this.word,
    required this.typed,
    required this.onTap,
  });

  final String word;
  final int typed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AnaColors.of(context);
    final split = typed.clamp(0, word.length);
    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(text: word.substring(0, split)),
                TextSpan(
                  text: word.substring(split),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ],
            ),
            style: TextStyle(
              color: colors.ink,
              fontSize: 20,
              fontFamily: serif,
            ),
          ),
        ),
      ),
    );
  }
}
