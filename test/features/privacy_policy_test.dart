import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:think_fast/features/settings/presentation/privacy_policy_screen.dart';

void main() {
  final policy = File(PrivacyPolicyScreen.assetPath).readAsStringSync();

  test('the bundled policy covers what both stores ask about', () {
    for (final topic in [
      'Google AdMob',
      'advertising identifier',
      'Delete account',
      'Remove Ads',
      'App Check',
      'Leaderboards',
      'Children',
    ]) {
      expect(policy, contains(topic), reason: topic);
    }
  });

  testWidgets('renders headings, bullets and bold text', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: Column(children: PrivacyPolicyScreen.parse(policy)),
          ),
        ),
      ),
    );
    expect(find.text('THINK FAST Privacy Policy'), findsOneWidget);
    expect(find.text('Your choices'), findsOneWidget);
    expect(find.text('•  '), findsWidgets);
    expect(find.textContaining('**'), findsNothing);
  });
}
