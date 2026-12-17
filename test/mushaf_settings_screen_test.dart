import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:small_husn_muslim/core/services/shared_prefs_cache.dart';
import 'package:small_husn_muslim/features/mushaf/controllers/mushaf_settings_controller.dart';
import 'package:small_husn_muslim/features/mushaf/presentation/mushaf_settings_screen.dart';
import 'package:small_husn_muslim/l10n/app_localizations.dart';

// Smoke test for the Husn-integrated mushaf settings page (folded-in
// quran_app settings: edition, reciter, HD pages, offline audio).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    SharedPrefsCache.init(await SharedPreferences.getInstance());
    initMushafControllers();
  });

  tearDown(() {
    Get.reset();
  });

  testWidgets('mushaf settings screen builds all sections', (tester) async {
    await tester.pumpWidget(
      GetMaterialApp(
        locale: const Locale('ar'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const MushafSettingsScreen(),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    for (final label in [
      'الرواية',
      'التلاوة',
      'صفحات عالية الدقة',
      'الصوتيات المحفوظة',
    ]) {
      await tester.scrollUntilVisible(
        find.text(label).first,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text(label), findsWidgets);
    }
    // Current edition + reciter tiles resolve.
    expect(find.textContaining('ورش عن نافع'), findsWidgets);
    expect(find.textContaining('ياسين الجزائري'), findsWidgets);
  });
}
