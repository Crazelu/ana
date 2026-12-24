import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import 'theme.dart';

/// A surface that floats over the rest: Liquid Glass on Apple's systems, a
/// card elsewhere.
///
/// Don't fade it, as the system can't draw see-through glass. Resize it.
class Glass extends StatelessWidget {
  const Glass({super.key, this.radius, required this.child});

  /// Null makes the ends round.
  final double? radius;
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.passthrough,
    children: [
      Positioned.fill(
        child: ExcludeSemantics(
          child: switch (defaultTargetPlatform) {
            TargetPlatform.iOS => UiKitView(
              viewType: 'ana/glass',
              creationParams: radius,
              creationParamsCodec: const StandardMessageCodec(),
              hitTestBehavior: PlatformViewHitTestBehavior.transparent,
            ),
            TargetPlatform.macOS => AppKitView(
              viewType: 'ana/glass',
              creationParams: radius,
              creationParamsCodec: const StandardMessageCodec(),
              hitTestBehavior: PlatformViewHitTestBehavior.transparent,
            ),
            _ => DecoratedBox(
              decoration: ShapeDecoration(
                color: AnaColors.of(context).card,
                shape: radius == null
                    ? const StadiumBorder()
                    : RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(radius!),
                      ),
              ),
            ),
          },
        ),
      ),
      Material(type: MaterialType.transparency, child: child),
    ],
  );
}

/// A round button made of [Glass].
class GlassButton extends StatelessWidget {
  const GlassButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  static const size = 48.0;

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: Glass(
      child: IconButton(
        tooltip: tooltip,
        icon: Icon(icon, size: 24),
        color: AnaColors.of(context).ink,
        onPressed: onPressed,
      ),
    ),
  );
}

/// The top of a page that is reached from another one.
AppBar glassBar(
  BuildContext context,
  String title, {
  List<Widget> actions = const [],
}) => AppBar(
  toolbarHeight: 64,
  leadingWidth: 72,
  leading: Center(
    child: GlassButton(
      tooltip: 'Back',
      icon: Icons.arrow_back,
      onPressed: () => Navigator.pop(context),
    ),
  ),
  title: Text(title),
  actions: [...actions, const SizedBox(width: 16)],
  titleTextStyle: TextStyle(
    color: AnaColors.of(context).ink,
    fontSize: 26,
    fontWeight: FontWeight.w700,
    fontFamily: serif,
  ),
);
