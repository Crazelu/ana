import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import 'glass.dart';
import 'theme.dart';

/// Whose words, voices and code Ana is made of.
class CreditsPage extends StatelessWidget {
  const CreditsPage({super.key});

  @override
  Widget build(BuildContext context) {
    void open(Widget page) =>
        Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page));
    return Scaffold(
      appBar: glassBar(context, 'Credits'),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          _Row(
            icon: Icons.menu_book_outlined,
            title: 'Dictionary',
            subtitle: 'English-Dictionary-Open-Source',
            onTap: () => open(
              const LicenseText(
                title: 'Dictionary',
                files: ['dictionary_source', 'dictionary'],
              ),
            ),
          ),
          _Row(
            icon: Icons.graphic_eq,
            title: 'Speech',
            subtitle: 'NVIDIA NeMo, Silero and ONNX Runtime',
            onTap: () =>
                open(const LicenseText(title: 'Speech', files: ['speech'])),
          ),
          _Row(
            icon: Icons.code,
            title: 'Software',
            subtitle: 'Flutter and the packages Ana uses',
            onTap: () =>
                showLicensePage(context: context, applicationName: 'Ana'),
          ),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title, subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AnaColors.of(context);
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 4),
      leading: Icon(icon, color: colors.ink),
      title: Text(
        title,
        style: TextStyle(
          color: colors.ink,
          fontSize: 19,
          fontWeight: FontWeight.w600,
          fontFamily: serif,
        ),
      ),
      subtitle: Text(subtitle, style: TextStyle(color: colors.faint)),
      trailing: Icon(Icons.chevron_right, color: colors.faint),
      onTap: onTap,
    );
  }
}

/// Markdown files from assets/licenses, one after the other.
class LicenseText extends StatefulWidget {
  const LicenseText({super.key, required this.title, required this.files});

  final String title;
  final List<String> files;

  @override
  State<LicenseText> createState() => _LicenseTextState();
}

class _LicenseTextState extends State<LicenseText> {
  late final _text = Future.wait([
    for (final file in widget.files)
      rootBundle.loadString('assets/licenses/$file.md'),
  ]).then((texts) => texts.join('\n\n---\n\n'));

  /// Where dictionary.md comes from, and what its links are relative to.
  static final _home = Uri.parse(
    'https://github.com/CloudBytes-Academy/English-Dictionary-Open-Source'
    '/blob/main/v2/LICENSE-DATA.md',
  );

  Future<void> _open(String link) async {
    final messenger = ScaffoldMessenger.of(context);
    var opened = false;
    try {
      opened = await launchUrl(
        _home.resolve(link),
        mode: LaunchMode.externalApplication,
      );
    } on PlatformException {
      // No browser.
    }
    if (!opened) {
      messenger.showSnackBar(
        const SnackBar(content: Text("The link didn't open.")),
      );
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: glassBar(context, widget.title),
    body: FutureBuilder(
      future: _text,
      builder: (context, text) => !text.hasData
          ? const SizedBox()
          : SelectionArea(
              child: Markdown(
                data: text.data!,
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 48),
                styleSheet: _style(context),
                builders: {'pre': _Notice()},
                onTapLink: (_, link, _) => link == null ? null : _open(link),
              ),
            ),
    ),
  );
}

MarkdownStyleSheet _style(BuildContext context) {
  final colors = AnaColors.of(context);
  final body = TextStyle(color: colors.ink, fontSize: 15, height: 1.5);
  TextStyle heading(double size) => TextStyle(
    color: colors.ink,
    fontSize: size,
    height: 1.3,
    fontWeight: FontWeight.w700,
    fontFamily: serif,
  );
  return MarkdownStyleSheet.fromTheme(Theme.of(context)).copyWith(
    p: body,
    listBullet: body,
    a: TextStyle(
      color: colors.ink,
      decoration: TextDecoration.underline,
      decorationColor: colors.faint,
    ),
    code: TextStyle(
      color: colors.ink,
      fontSize: 13,
      fontFamily: 'monospace',
      fontFamilyFallback: const ['Menlo'],
      backgroundColor: colors.tint,
    ),
    h1: heading(24),
    h2: heading(20),
    h1Padding: const EdgeInsets.only(top: 8),
    h2Padding: const EdgeInsets.only(top: 12),
    blockSpacing: 14,
    blockquote: body,
    blockquotePadding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
    blockquoteDecoration: BoxDecoration(
      color: colors.card,
      borderRadius: BorderRadius.circular(14),
    ),
    tableHead: body.copyWith(fontSize: 13, fontWeight: FontWeight.w700),
    tableBody: body.copyWith(fontSize: 13),
    tableHeadAlign: TextAlign.start,
    tableBorder: TableBorder.all(
      color: colors.tint,
      borderRadius: BorderRadius.circular(10),
    ),
    tableCellsPadding: const EdgeInsets.all(8),
    tableVerticalAlignment: TableCellVerticalAlignment.top,
    horizontalRuleDecoration: BoxDecoration(
      border: Border(top: BorderSide(color: colors.tint, width: 2)),
    ),
  );
}

/// A notice quoted in a code block. Its lines are cut for a page wider than a
/// phone, so they are joined again.
class _Notice extends MarkdownElementBuilder {
  @override
  Widget visitElementAfterWithContext(context, element, style, parentStyle) {
    final colors = AnaColors.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Text(
        element.textContent
            .trim()
            .replaceAll('-\n', '')
            .replaceAll(RegExp(r'(?<!\n)\n(?!\n)'), ' '),
        style: TextStyle(color: colors.ink, fontSize: 14, height: 1.5),
      ),
    );
  }
}
