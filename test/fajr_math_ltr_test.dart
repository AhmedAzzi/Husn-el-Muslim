import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:small_husn_muslim/core/services/shared_prefs_cache.dart';
import 'package:small_husn_muslim/features/fajr_challenge/presentation/fajr_challenge_screen.dart';
import 'package:small_husn_muslim/features/prayer_times/controllers/prayer_times_logic.dart';
import 'package:small_husn_muslim/l10n/app_localizations.dart';

/// Math equations render left-to-right even though the app UI is RTL:
/// without an explicit LTR wrapper the Arabic question mark reorders
/// the operands (bidi).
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

  testWidgets('math equation and answer field are LTR in the RTL UI',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'internal_offsets_v2': true,
      'fajrChallengeType': 'math',
      'fajrChallengeDifficulty': 'medium',
    });
    SharedPrefsCache.init(await SharedPreferences.getInstance());
    await PrayerTimesLogic().loadNotificationPreference();
    // Pin the mode directly: this test targets LTR layout, not the
    // prefs-loading path (covered by the memory layout tests).
    PrayerTimesLogic()
      ..fajrChallengeType = 'math'
      ..fajrChallengeDifficulty = 'medium';
    tester.view.physicalSize = const Size(412, 915);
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
    // The generated equation (contains × or ÷) sits under LTR direction.
    // Note: parenthesization matters — `??` binds looser than `||`, so
    // each contains() needs its own `?? false`.
    final equation = find.byWidgetPredicate(
      (w) =>
          w is Text &&
          ((w.data?.contains('×') ?? false) ||
              (w.data?.contains('÷') ?? false)),
    );
    expect(equation, findsOneWidget);
    final equationDir = tester.widget<Directionality>(
      find
          .ancestor(of: equation, matching: find.byType(Directionality))
          .first,
    );
    expect(equationDir.textDirection, TextDirection.ltr);

    // The numeric answer field is LTR too.
    final field = find.byType(TextField);
    expect(field, findsOneWidget);
    final fieldDir = tester.widget<Directionality>(
      find.ancestor(of: field, matching: find.byType(Directionality)).first,
    );
    expect(fieldDir.textDirection, TextDirection.ltr);
    expect(tester.takeException(), isNull);
    PrayerTimesLogic().onClose();
  });
}
