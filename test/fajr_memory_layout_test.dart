import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:small_husn_muslim/core/services/shared_prefs_cache.dart';
import 'package:small_husn_muslim/features/fajr_challenge/presentation/fajr_challenge_screen.dart';
import 'package:small_husn_muslim/features/prayer_times/controllers/prayer_times_logic.dart';
import 'package:small_husn_muslim/l10n/app_localizations.dart';

/// Memory board fits without scrolling at every difficulty, even on a
/// small phone: tiles size to the remaining space, so every tile is laid
/// out with its center inside the viewport (nothing clipped, no scroll).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({'internal_offsets_v2': true});
    SharedPrefsCache.init(await SharedPreferences.getInstance());
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('xyz.luan/audioplayers.global'),
            (call) async => null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('xyz.luan/audioplayers'), (call) async {
      switch (call.method) {
        case 'create':
          return 'test-player';
        case 'getCurrentPosition':
        case 'getDuration':
          return 0;
        default:
          return null;
      }
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('xyz.luan/audioplayers.global'), null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('xyz.luan/audioplayers'), null);
    Get.reset();
  });

  Future<void> pumpMemory(
    WidgetTester tester,
    String difficulty,
    Size surface,
  ) async {
    SharedPreferences.setMockInitialValues({
      'internal_offsets_v2': true,
      'fajrChallengeType': 'memory',
      'fajrChallengeDifficulty': difficulty,
    });
    SharedPrefsCache.init(await SharedPreferences.getInstance());
    await PrayerTimesLogic().loadNotificationPreference();
    tester.view.physicalSize = surface;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(GetMaterialApp(
      locale: const Locale('ar'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: const FajrChallengeScreen(preview: true),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull);
  }

  const surface = Size(320, 568);
  for (final entry in [('easy', 8), ('medium', 12), ('hard', 16)]) {
    final difficulty = entry.$1;
    final tiles = entry.$2;
    testWidgets(
        'memory $difficulty shows all $tiles tiles inside 320x568'
        ' with no scroll', (tester) async {
      await pumpMemory(tester, difficulty, surface);
      // All tiles laid out (fresh board shows '؟' on every tile).
      final faces = find.text('؟');
      expect(faces, findsNWidgets(tiles));
      // Every tile center sits inside the viewport: nothing is clipped
      // off-screen, so no scrolling is needed to reach any tile.
      for (var i = 0; i < tiles; i++) {
        final center = tester.getCenter(faces.at(i));
        expect(center.dx, inInclusiveRange(0.0, surface.width));
        expect(center.dy, inInclusiveRange(0.0, surface.height));
      }
      expect(tester.takeException(), isNull);
      PrayerTimesLogic().onClose();
    });
  }
}
