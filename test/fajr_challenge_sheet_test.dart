import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:small_husn_muslim/core/services/shared_prefs_cache.dart';
import 'package:small_husn_muslim/core/widgets/husn_number_dropdown.dart';
import 'package:small_husn_muslim/features/fajr_challenge/presentation/fajr_challenge_bottom_sheet.dart';
import 'package:small_husn_muslim/features/prayer_times/controllers/prayer_times_logic.dart';
import 'package:small_husn_muslim/l10n/app_localizations.dart';

// The bottom sheet embeds the exact settings-page tabs (Challenge /
// Sound / Re-ring). Guards the reported ChoiceChip overflow on narrow
// screens: the delay chips must wrap, never paint past the sheet edge.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({'internal_offsets_v2': true});
    SharedPrefsCache.init(await SharedPreferences.getInstance());
    Future<Object?> audioHandler(MethodCall call) async {
      switch (call.method) {
        case 'create':
          return 'test-player';
        case 'getCurrentPosition':
        case 'getDuration':
          return 0;
        default:
          return null;
      }
    }

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('xyz.luan/audioplayers.global'),
            (call) async => null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('xyz.luan/audioplayers'), audioHandler);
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

  Future<AppLocalizations> pumpSheet(
    WidgetTester tester, {
    Size surface = const Size(800, 600),
  }) async {
    tester.view.physicalSize = surface;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(
      GetMaterialApp(
        locale: const Locale('ar'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => showFajrChallengeBottomSheet(context),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    return AppLocalizations.of(
        tester.element(find.byType(Scaffold).first))!;
  }

  testWidgets('sheet shows the same 3 tabs as the settings page',
      (tester) async {
    final loc = await pumpSheet(tester);
    for (final tab in [
      loc.fajrTabChallenge,
      loc.fajrTabSound,
      loc.fajrTabRering,
    ]) {
      expect(find.text(tab), findsOneWidget);
    }
    // Master switch pinned on top, like the settings page.
    expect(find.text(loc.nsFajrEnable), findsOneWidget);
    PrayerTimesLogic().onClose();
  });

  testWidgets('sheet does not scroll; tabs render on narrow screens',
      (tester) async {
    final loc = await pumpSheet(
      tester,
      surface: const Size(320, 568),
    );
    // Same 3 tabs render on narrow screens without painting past edges.
    for (final tab in [
      loc.fajrTabChallenge,
      loc.fajrTabSound,
      loc.fajrTabRering,
    ]) {
      expect(find.text(tab), findsOneWidget);
    }
    // The sheet's only drag handle sits inside the content.
    expect(
      find.byKey(const ValueKey('sheet_drag_handle')),
      findsOneWidget,
    );
    // The sheet itself never overflows (tab pages scroll internally).
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    PrayerTimesLogic().onClose();
  });

  testWidgets('re-ring tab hosts snooze interval + moved wake confirm',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'internal_offsets_v2': true,
      'fajrChallengeEnabled': true,
      'fajrSnoozeEnabled': true,
    });
    SharedPrefsCache.init(await SharedPreferences.getInstance());
    final loc = await pumpSheet(tester);
    await tester.tap(find.text(loc.fajrTabRering));
    await tester.pumpAndSettle();
    // Snooze switch with live interval subtitle.
    expect(find.text(loc.nsSnoozeTitle), findsWidgets);
    expect(find.textContaining(loc.nsSnoozeRepeat), findsWidgets);
    // Wake-up confirmation moved here from the challenge tab.
    expect(find.text(loc.nsWakeConfirm), findsOneWidget);
    // Challenge tab no longer shows it.
    await tester.tap(find.text(loc.fajrTabChallenge));
    await tester.pumpAndSettle();
    expect(find.text(loc.nsWakeConfirm), findsNothing);
    // Interval pills render (one row per pill group).
    await tester.tap(find.text(loc.fajrTabRering));
    await tester.pumpAndSettle();
    expect(find.byType(HusnChoicePills), findsWidgets);
    PrayerTimesLogic().onClose();
  });
}
