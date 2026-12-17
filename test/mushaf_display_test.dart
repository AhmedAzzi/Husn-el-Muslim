import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:small_husn_muslim/core/services/shared_prefs_cache.dart';
import 'package:small_husn_muslim/features/mushaf/controllers/mushaf_settings_controller.dart';
import 'package:small_husn_muslim/features/mushaf/mushaf_theme.dart';
import 'package:small_husn_muslim/features/mushaf/presentation/mushaf_settings_screen.dart';
import 'package:small_husn_muslim/l10n/app_localizations.dart';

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

  test('display defaults are light paper with no dim', () {
    final ctl = Get.find<MushafSettingsController>();
    expect(ctl.themeMode.value, MushafThemeMode.light);
    expect(ctl.dimOpacity.value, 0.0);
  });

  test('theme mode persists across restart', () async {
    final ctl = Get.find<MushafSettingsController>();
    await ctl.setThemeMode(MushafThemeMode.dark);
    expect(
      SharedPrefsCache.instance.getString('mushaf_theme_mode'),
      'dark',
    );

    Get.reset();
    Get.put(MushafSettingsController(), permanent: true);
    expect(
      Get.find<MushafSettingsController>().themeMode.value,
      MushafThemeMode.dark,
    );
    Get.reset();
  });

  test('legacy sepia stored value falls back to light', () async {
    SharedPreferences.setMockInitialValues({'mushaf_theme_mode': 'sepia'});
    SharedPrefsCache.init(await SharedPreferences.getInstance());
    Get.reset();
    Get.put(MushafSettingsController(), permanent: true);
    expect(
      Get.find<MushafSettingsController>().themeMode.value,
      MushafThemeMode.light,
    );
    Get.reset();
  });

  test('dim clamps to 0..max and persists', () async {
    final ctl = Get.find<MushafSettingsController>();
    await ctl.setDim(5.0);
    expect(ctl.dimOpacity.value, MushafSettingsController.maxDim);
    await ctl.setDim(-1.0);
    expect(ctl.dimOpacity.value, 0.0);
    await ctl.setDim(0.3);
    expect(ctl.dimOpacity.value, closeTo(0.3, 1e-9));
    expect(
      SharedPrefsCache.instance.getDouble('mushaf_dim'),
      closeTo(0.3, 1e-9),
    );

    Get.reset();
    Get.put(MushafSettingsController(), permanent: true);
    expect(
      Get.find<MushafSettingsController>().dimOpacity.value,
      closeTo(0.3, 1e-9),
    );
    Get.reset();
  });

  testWidgets('mushaf settings screen shows display section', (tester) async {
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

    await tester.scrollUntilVisible(
      find.text('مظهر المصحف').first,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('مظهر المصحف'), findsWidgets);
    for (final label in ['فاتح', 'ليلي', 'تخفيف السطوع']) {
      await tester.scrollUntilVisible(
        find.text(label).first,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text(label), findsWidgets);
    }
    expect(find.byType(Slider), findsOneWidget);
  });

  testWidgets('tapping night theme persists it', (tester) async {
    await tester.pumpWidget(
      GetMaterialApp(
        locale: const Locale('ar'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const MushafSettingsScreen(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('ليلي').first,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('ليلي').first);
    await tester.pumpAndSettle();
    expect(
      Get.find<MushafSettingsController>().themeMode.value,
      MushafThemeMode.dark,
    );
    expect(
      SharedPrefsCache.instance.getString('mushaf_theme_mode'),
      'dark',
    );
  });
}
