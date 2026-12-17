import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:small_husn_muslim/app.dart';
import 'package:small_husn_muslim/l10n/app_localizations.dart';

// The app UI is Arabic-only; forceRtl keeps the unconditional RTL wrapper.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('forceRtl keeps RTL under the Arabic locale', (tester) async {
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('ar'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: forceRtl,
      home: Builder(
        builder: (ctx) => Text(Directionality.of(ctx).toString()),
      ),
    ));
    expect(find.text('TextDirection.rtl'), findsOneWidget);
  });

  testWidgets('forceRtl preserves the child', (tester) async {
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('ar'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: forceRtl,
      home: const Text('child-marker'),
    ));
    expect(find.text('child-marker'), findsOneWidget);
    expect(find.byType(Directionality), findsWidgets);
  });
}
