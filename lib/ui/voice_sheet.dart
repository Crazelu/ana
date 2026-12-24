import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../companion.dart';
import '../speech/voice.dart';
import 'glass.dart';
import 'theme.dart';

/// Lets the reader choose how Ana sounds.
Future<void> showVoices(BuildContext context, Companion companion) =>
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      elevation: 0,
      barrierColor: Colors.black.withValues(alpha: 0.18),
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (_) => Padding(
        padding: const EdgeInsets.fromLTRB(8, 72, 8, 8),
        child: Glass(radius: 32, child: VoiceList(companion: companion)),
      ),
    );

/// The voices on this device, and how to get more.
class VoiceList extends StatefulWidget {
  const VoiceList({super.key, required this.companion});

  final Companion companion;

  @override
  State<VoiceList> createState() => _VoiceListState();
}

class _VoiceListState extends State<VoiceList> {
  late final AppLifecycleListener _lifecycle;
  List<Voice>? _voices;

  Companion get _ana => widget.companion;

  @override
  void initState() {
    super.initState();
    // Perhaps back from downloading one.
    _lifecycle = AppLifecycleListener(onResume: _load);
    _load();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final voices = await _ana.mouth.voices();
    if (!mounted) return;
    setState(() => _voices = [...voices]..sort(_byQuality));
  }

  static int _byQuality(Voice a, Voice b) {
    final quality = b.quality.index.compareTo(a.quality.index);
    if (quality != 0) return quality;
    final accent = a.accent.compareTo(b.accent);
    return accent != 0 ? accent : a.name.compareTo(b.name);
  }

  Future<void> _try(String? id) async {
    final speaking = _ana.tryVoice(id);
    setState(() {});
    await speaking;
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final voices = _voices;
    if (voices == null) return const SizedBox(height: 200);
    final best = bestVoice(voices);
    final choice = voices.any((v) => v.id == _ana.mouth.choice)
        ? _ana.mouth.choice
        : null;
    return ListenableBuilder(
      listenable: _ana,
      builder: (context, _) {
        final speaking = _ana.phase == Phase.speaking;
        final list = ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(12, _fade, 12, 20),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
              child: Text(
                '${tap[0].toUpperCase()}${tap.substring(1)} one to hear it.',
                style: TextStyle(
                  color: AnaColors.of(context).ink,
                  fontSize: 16,
                ),
              ),
            ),
            if (best != null)
              _VoiceTile(
                name: 'Best available',
                detail: 'Right now that’s ${_nameOf(best, voices)}',
                chosen: choice == null,
                speaking: speaking,
                onTap: () => _try(null),
              ),
            for (final voice in voices)
              _VoiceTile(
                key: ValueKey(voice.id),
                name: _nameOf(voice, voices),
                detail: [voice.accent, ?_qualityOf(voice)].join(' · '),
                chosen: choice == voice.id,
                speaking: speaking,
                onTap: () => _try(voice.id),
              ),
            const SizedBox(height: 18),
            _MoreVoices(onOpen: _ana.mouth.openVoiceSettings),
          ],
        );
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const _Header(),
            Flexible(
              // The voices melt away below the header instead of being cut.
              child: ShaderMask(
                blendMode: BlendMode.dstIn,
                shaderCallback: (bounds) => LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: const [Colors.transparent, Colors.black],
                  stops: [0, _fade / bounds.height],
                ).createShader(bounds),
                child: list,
              ),
            ),
          ],
        );
      },
    );
  }

  static const _fade = 12.0;
}

/// Stays put above the voices. Dragging it down closes the sheet too.
class _Header extends StatelessWidget {
  const _Header();

  @override
  Widget build(BuildContext context) {
    final colors = AnaColors.of(context);
    return Column(
      children: [
        Container(
          width: 40,
          height: 5,
          margin: const EdgeInsets.only(top: 9),
          decoration: ShapeDecoration(
            color: colors.ink.withValues(alpha: 0.28),
            shape: const StadiumBorder(),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(26, 6, 12, 0),
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  // Leaves room for the voices.
                  child: MediaQuery.withClampedTextScaling(
                    maxScaleFactor: 1.3,
                    child: Text(
                      'Ana’s voice',
                      style: TextStyle(
                        color: colors.ink,
                        fontSize: 26,
                        fontWeight: FontWeight.w700,
                        fontFamily: serif,
                      ),
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Close',
                onPressed: () => Navigator.pop(context),
                constraints: const BoxConstraints.tightFor(
                  width: 48,
                  height: 48,
                ),
                padding: const EdgeInsets.all(5),
                icon: DecoratedBox(
                  decoration: ShapeDecoration(
                    color: colors.ink.withValues(alpha: 0.1),
                    shape: const CircleBorder(),
                  ),
                  child: SizedBox.square(
                    dimension: 38,
                    child: Icon(Icons.close, size: 22, color: colors.ink),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Android's voices only have codes for names, so those are numbered.
String _nameOf(Voice voice, List<Voice> all) {
  if (voice.identifier != null || !voice.name.contains('-')) {
    return voice.shortName;
  }
  final alike = [
    for (final v in all)
      if (v.accent == voice.accent) v.name,
  ]..sort();
  return '${voice.accent} ${alike.indexOf(voice.name) + 1}';
}

String? _qualityOf(Voice voice) => switch (voice.quality) {
  VoiceQuality.premium => 'Premium',
  VoiceQuality.enhanced => 'Enhanced',
  VoiceQuality.normal => null,
  VoiceQuality.basic || VoiceQuality.plain => 'Basic',
};

class _VoiceTile extends StatelessWidget {
  const _VoiceTile({
    super.key,
    required this.name,
    required this.detail,
    required this.chosen,
    required this.speaking,
    required this.onTap,
  });

  final String name;
  final String detail;
  final bool chosen;
  final bool speaking;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AnaColors.of(context);
    return Semantics(
      inMutuallyExclusiveGroup: true,
      checked: chosen,
      button: true,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          color: AnaColors.marigold.withValues(alpha: chosen ? 1 : 0),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 11),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          style: TextStyle(
                            color: chosen ? AnaColors.bottle : colors.ink,
                            fontSize: 18,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          detail,
                          style: TextStyle(
                            color: chosen ? AnaColors.bottle : colors.ink,
                            fontSize: 14,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (chosen)
                    Icon(
                      speaking ? Icons.graphic_eq : Icons.check,
                      color: AnaColors.bottle,
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Only the reader can download voices, so this says where.
class _MoreVoices extends StatelessWidget {
  const _MoreVoices({required this.onOpen});

  final VoidCallback onOpen;

  static final _steps = switch (defaultTargetPlatform) {
    TargetPlatform.iOS =>
      'In the Accessibility settings, go to Read & Speak (or Spoken Content) > '
          'Voices > English and download one. Those marked Premium sound the '
          'most natural.',
    TargetPlatform.macOS =>
      'In the Accessibility settings, go to Read & Speak (or Spoken Content), '
          'click the ⓘ next to the system voice and download one. Those marked '
          'Premium sound the most natural.',
    _ =>
      'Your phone’s text-to-speech settings can install voice data for more '
          'kinds of English.',
  };

  static final _button = switch (defaultTargetPlatform) {
    TargetPlatform.iOS || TargetPlatform.macOS => 'Open Accessibility',
    _ => 'Open settings',
  };

  @override
  Widget build(BuildContext context) {
    final colors = AnaColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Want more voices?',
            style: TextStyle(
              color: colors.ink,
              fontSize: 18,
              fontWeight: FontWeight.w700,
              fontFamily: serif,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '$_steps New voices show up here by themselves.',
            style: TextStyle(color: colors.ink, fontSize: 15, height: 1.4),
          ),
          const SizedBox(height: 14),
          FilledButton(
            onPressed: onOpen,
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(50),
              textStyle: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
            child: Text(_button),
          ),
        ],
      ),
    );
  }
}
