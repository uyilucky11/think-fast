import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/gradient_background.dart';

/// The privacy policy, bundled with the app so it is always reachable (also
/// offline), as both app stores require. Host the same file
/// (`assets/legal/privacy_policy.md`) for the store listings.
class PrivacyPolicyScreen extends StatelessWidget {
  const PrivacyPolicyScreen({this.bundle, super.key});

  static const String assetPath = 'assets/legal/privacy_policy.md';

  /// Overridable for tests; defaults to the app's asset bundle.
  final AssetBundle? bundle;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Privacy policy'),
        backgroundColor: AppColors.background,
        leading: BackButton(
          onPressed: () =>
              context.canPop() ? context.pop() : context.go(AppRoutes.home),
        ),
      ),
      body: GradientBackground(
        child: SafeArea(
          child: FutureBuilder<String>(
            future: (bundle ?? DefaultAssetBundle.of(context)).loadString(
              assetPath,
            ),
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return const Center(
                  child: Text("The privacy policy couldn't be loaded."),
                );
              }
              final text = snapshot.data;
              if (text == null) {
                return const Center(child: CircularProgressIndicator());
              }
              return Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: AppSpacing.maxContentWidth,
                  ),
                  child: ListView(
                    key: const Key('privacy_policy_text'),
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    children: [for (final block in parse(text)) block],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  /// Renders the small Markdown subset the policy uses: `#`/`##` headings,
  /// `- ` bullets, `**bold**` and paragraphs.
  static List<Widget> parse(String markdown) {
    final widgets = <Widget>[];
    for (final raw in markdown.split('\n')) {
      final line = raw.trimRight();
      if (line.isEmpty) continue;
      if (line.startsWith('# ')) {
        widgets.add(_Block(line.substring(2), style: _Style.title));
      } else if (line.startsWith('## ')) {
        widgets.add(_Block(line.substring(3), style: _Style.heading));
      } else if (line.startsWith('- ')) {
        widgets.add(_Block(line.substring(2), style: _Style.bullet));
      } else {
        widgets.add(_Block(line, style: _Style.paragraph));
      }
    }
    return widgets;
  }
}

enum _Style { title, heading, bullet, paragraph }

class _Block extends StatelessWidget {
  const _Block(this.text, {required this.style});

  final String text;
  final _Style style;

  /// Splits `**bold**` runs into spans.
  List<TextSpan> _spans(TextStyle? base) {
    final parts = text.split('**');
    return [
      for (final (i, part) in parts.indexed)
        TextSpan(
          text: part,
          style: i.isOdd ? base?.copyWith(fontWeight: FontWeight.w800) : base,
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final base = switch (style) {
      _Style.title => theme.headlineSmall,
      _Style.heading => theme.titleMedium?.copyWith(
        color: AppColors.accent,
        fontWeight: FontWeight.w800,
      ),
      _ => theme.bodyMedium?.copyWith(height: 1.45),
    };
    final content = Text.rich(TextSpan(children: _spans(base)));
    return Padding(
      padding: EdgeInsets.only(
        top: style == _Style.heading ? AppSpacing.lg : 0,
        bottom: AppSpacing.sm,
      ),
      child: style == _Style.bullet
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('•  ', style: base),
                Expanded(child: content),
              ],
            )
          : content,
    );
  }
}
