import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications_platform_interface/flutter_local_notifications_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:small_husn_muslim/core/services/shared_prefs_cache.dart';
import 'package:small_husn_muslim/features/prayer_times/controllers/prayer_times_logic.dart';
import 'package:small_husn_muslim/features/prayer_times/data/mosque_api.dart';
import 'package:small_husn_muslim/features/prayer_times/data/prayer_time.dart';
import 'package:small_husn_muslim/features/prayer_times/presentation/prayer_times_screen.dart';
import 'package:small_husn_muslim/l10n/app_localizations.dart';import 'support/fake_android_notifications.dart';

// Regression: a long mosque name in the source tag pill overflowed the
// Row by 119px on narrow screens. The tag text must ellipsize instead.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const prayerChannel =
      MethodChannel('com.ahmed.hisnelmuslim/prayer_notification');
  const audioChannel = MethodChannel('xyz.luan/audioplayers.global');
  const audioPlayersChannel = MethodChannel('xyz.luan/audioplayers');
  const geoChannel = MethodChannel('flutter.baseflow.com/geolocator');

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'lat': 35.9474044,
      'lon': 0.1106258,
      'internal_offsets_v2': true,
    });
    SharedPrefsCache.init(await SharedPreferences.getInstance());
    FlutterLocalNotificationsPlatform.instance = FakeAndroidNotifications();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(prayerChannel, (call) async {
      if (call.method == 'canScheduleExactAlarms') return true;
      // Anything else (incl. isChallengeActive) must NOT auto-open
      // the challenge screen mid-test.
      return false;
    });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(audioChannel, (call) async => null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(audioPlayersChannel, (call) async {
      if (call.method == 'create') return 'test-player-id';
      return null;
    });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(geoChannel, (call) async {
      if (call.method == 'checkPermission') return 1;
      return null;
    });
    Get.put(PrayerTimesLogic());
  });

  tearDown(() {
    Get.reset();
    PrayerTimesLogic().stopNotificationUpdates();
  });

  testWidgets('long mosque name ellipsizes without overflow at 320px',
      (tester) async {
    tester.view.physicalSize = const Size(320, 568);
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
        home: const PrayerTimesScreen(),
      ),
    );
    // Fixed pumps: the screen runs live timers (clock/updates), so
    // pumpAndSettle would never settle.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    // Drive the success branch directly with fake times (full location
    // load is covered elsewhere; here only the tag pill layout matters).
    final logic = Get.find<PrayerTimesLogic>();
    for (var i = 0;
        i < 40 && logic.prayerTimes == null;
        i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    if (logic.prayerTimes == null) {
      final base = DateTime.now();
      logic.prayerTimes = [
        for (final entry in [
          ('Fajr', 4),
          ('Sunrise', 6),
          ('Dhuhr', 12),
          ('Asr', 15),
          ('Maghrib', 18),
          ('Isha', 20),
        ])
          PrayerTime(
            name: entry.$1,
            time: DateTime(base.year, base.month, base.day, entry.$2),
            time24h: '${entry.$2}:00',
          ),
      ];
    }
    logic.isLoadingLocation = false;
    logic.isLoadingPrayerTimes = false;
    logic.hijriDate = 'test-hijri';
    logic.gregorianDate = 'test-date';
    // Switch to mosque source with the reported long name.
    logic.prayerTimeSource = PrayerTimeSource.mosque;
    logic.selectedMosque = const MosquePoint(
      slug: 'masjidunuur',
      name: 'MASJIDUNUUR ISLAMIC CENTER .مسجد النور',
      city: 'Test City',
      latitude: 35.9,
      longitude: 0.1,
    );
    // Fixed pumps: the screen runs live timers (clock/updates), so
    // pumpAndSettle would never settle.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    // Stop the 60s update timer: FakeAsync fails teardown while it pends.
    PrayerTimesLogic().stopNotificationUpdates();
    expect(
      find.text('MASJIDUNUUR ISLAMIC CENTER .مسجد النور'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
