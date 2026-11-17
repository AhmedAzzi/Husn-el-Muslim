import 'package:flutter/services.dart';
import 'package:flutter_local_notifications_platform_interface/flutter_local_notifications_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:small_husn_muslim/core/services/shared_prefs_cache.dart';
import 'package:small_husn_muslim/features/prayer_times/controllers/prayer_times_logic.dart';
import 'package:small_husn_muslim/features/prayer_times/data/prayer_time.dart';

import 'support/fake_android_notifications.dart';

// Heavy-sleeper snooze: one interval, re-rings every X minutes until the
// challenge is solved (native ping-pong), replacing the two fixed slots.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // (method, trigger_at) pairs sent over the native alarm channel.
  final sent = <({String method, int ts})>[];

  // Mocks mirror adhkar_reminders_test.dart: prefs loading recalculates
  // times, touching native channels (alarms/audio/location). NOTE: mocks
  // stay installed for the whole file (no tearDown-nulling): pending
  // native calls may resolve after a test body completes.
  const prayerChannel =
      MethodChannel('com.ahmed.hisnelmuslim/prayer_notification');
  const audioChannel = MethodChannel('xyz.luan/audioplayers.global');
  const audioPlayersChannel = MethodChannel('xyz.luan/audioplayers');
  const geoChannel = MethodChannel('flutter.baseflow.com/geolocator');

  Future<Object?> alarmHandler(MethodCall call) async {
    if (call.method == 'scheduleFajrExtra1Alarm' ||
        call.method == 'scheduleFajrExtra2Alarm') {
      final args = (call.arguments as Map?)?.cast<String, dynamic>() ?? {};
      sent.add((
        method: call.method,
        ts: (args['trigger_at'] as num?)?.toInt() ?? -1
      ));
      return true;
    }
    if (call.method == 'canScheduleExactAlarms') return true;
    return true;
  }

  setUp(() async {
    sent.clear();
    SharedPreferences.setMockInitialValues({'internal_offsets_v2': true});
    SharedPrefsCache.init(await SharedPreferences.getInstance());
    // NotificationService.cancelNotification routes through the plugin;
    // the fake keeps that path quiet under test.
    FlutterLocalNotificationsPlatform.instance = FakeAndroidNotifications();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(prayerChannel, alarmHandler);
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
  });

  tearDown(() {
    PrayerTimesLogic().stopNotificationUpdates();
  });

  PrayerTime fajrAt(DateTime t) =>
      PrayerTime(name: 'Fajr', time: t, time24h: '04:55');

  group('snoozeHeadTrigger (pure)', () {
    test('fires Fajr + X the same morning', () {
      final fajr = DateTime(2026, 10, 10, 4, 55);
      final now = DateTime(2026, 10, 10, 4, 0);
      expect(
        PrayerTimesLogic.snoozeHeadTrigger(
            fajrTime: fajr, minutes: 10, now: now),
        DateTime(2026, 10, 10, 5, 5).millisecondsSinceEpoch,
      );
    });

    test('rolls to tomorrow when already past', () {
      final fajr = DateTime(2026, 10, 10, 4, 55);
      final now = DateTime(2026, 10, 10, 12, 0);
      expect(
        PrayerTimesLogic.snoozeHeadTrigger(
            fajrTime: fajr, minutes: 10, now: now),
        DateTime(2026, 10, 11, 5, 5).millisecondsSinceEpoch,
      );
    });

    test('clamps the interval to 1..60', () {
      final fajr = DateTime(2026, 10, 10, 4, 55);
      final now = DateTime(2026, 10, 10, 4, 0);
      expect(
        PrayerTimesLogic.snoozeHeadTrigger(
            fajrTime: fajr, minutes: 0, now: now),
        DateTime(2026, 10, 10, 4, 56).millisecondsSinceEpoch,
      );
      expect(
        PrayerTimesLogic.snoozeHeadTrigger(
            fajrTime: fajr, minutes: 999, now: now),
        DateTime(2026, 10, 10, 5, 55).millisecondsSinceEpoch,
      );
    });
  });

  group('migration from fixed slots', () {
    test('legacy enabled slot migrates (keeps its interval)', () async {
      SharedPreferences.setMockInitialValues({
        'internal_offsets_v2': true,
        'fajrExtra1Enabled': true,
        'fajrExtra1Minutes': 7,
        'fajrExtra2Enabled': false,
      });
      SharedPrefsCache.init(await SharedPreferences.getInstance());
      final logic = PrayerTimesLogic();
      await logic.loadNotificationPreference();
      expect(logic.fajrSnoozeEnabled, isTrue);
      expect(logic.fajrSnoozeMinutes, 7);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('fajrSnoozeEnabled'), isTrue);
      expect(prefs.getInt('fajrSnoozeMinutes'), 7);
    });

    test('legacy all-off migrates to snooze off', () async {
      SharedPreferences.setMockInitialValues({
        'internal_offsets_v2': true,
        'fajrExtra1Enabled': false,
        'fajrExtra2Enabled': false,
      });
      SharedPrefsCache.init(await SharedPreferences.getInstance());
      final logic = PrayerTimesLogic();
      await logic.loadNotificationPreference();
      expect(logic.fajrSnoozeEnabled, isFalse);
    });

    test('fresh installs default to snooze OFF (opt-in)', () async {
      SharedPreferences.setMockInitialValues({'internal_offsets_v2': true});
      SharedPrefsCache.init(await SharedPreferences.getInstance());
      final logic = PrayerTimesLogic();
      await logic.loadNotificationPreference();
      expect(logic.fajrSnoozeEnabled, isFalse);
      expect(logic.fajrSnoozeMinutes, 10);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('fajrSnoozeEnabled'), isFalse);
    });
  });

  group('scheduling', () {
    test('enabled snooze schedules the head on slot 1', () async {
      final logic = PrayerTimesLogic();
      await logic.loadNotificationPreference();
      final fajr = DateTime.now().add(const Duration(hours: 2));
      logic.prayerTimes = [fajrAt(fajr)];
      await logic.saveNotificationPreference(
        true,
        <String, bool>{},
        false,
        morningAdhkarValue: false,
        eveningAdhkarValue: false,
        wakeupAdhkarValue: false,
        sleepAdhkarValue: false,
        fridayKahfValue: false,
        fajrChallengeValue: true,
        fajrSnoozeValue: true,
        fajrSnoozeInterval: 15,
      );
      final head = sent.lastWhere((e) => e.method == 'scheduleFajrExtra1Alarm');
      expect(
        head.ts,
        fajr.add(const Duration(minutes: 15)).millisecondsSinceEpoch,
      );
      expect(logic.fajrSnoozeArmed, isTrue);
    });

    test('live chain is hands-off on re-sync', () async {
      final logic = PrayerTimesLogic();
      await logic.loadNotificationPreference();
      final fajr = DateTime.now().add(const Duration(hours: 2));
      logic.prayerTimes = [fajrAt(fajr)];
      await logic.saveNotificationPreference(
        true,
        <String, bool>{},
        false,
        morningAdhkarValue: false,
        eveningAdhkarValue: false,
        wakeupAdhkarValue: false,
        sleepAdhkarValue: false,
        fridayKahfValue: false,
        fajrChallengeValue: true,
        fajrSnoozeValue: true,
        fajrSnoozeInterval: 15,
      );
      final count = sent.length;
      // Same state re-sync sends nothing new (diffed). Mutable map:
      // GetX aliases it into the RxMap, so const would poison later
      // publishes with an unmodifiable backing map.
      await logic.saveNotificationPreference(true, <String, bool>{}, false);
      expect(sent.length, count);
    });

    test('disabling cancels both slots and disarms', () async {
      final logic = PrayerTimesLogic();
      await logic.loadNotificationPreference();
      final fajr = DateTime.now().add(const Duration(hours: 2));
      logic.prayerTimes = [fajrAt(fajr)];
      await logic.saveNotificationPreference(
        true,
        <String, bool>{},
        false,
        morningAdhkarValue: false,
        eveningAdhkarValue: false,
        wakeupAdhkarValue: false,
        sleepAdhkarValue: false,
        fridayKahfValue: false,
        fajrChallengeValue: true,
        fajrSnoozeValue: true,
        fajrSnoozeInterval: 15,
      );
      expect(logic.fajrSnoozeArmed, isTrue);
      sent.clear();
      await logic.saveNotificationPreference(
        true,
        <String, bool>{},
        false,
        morningAdhkarValue: false,
        eveningAdhkarValue: false,
        wakeupAdhkarValue: false,
        sleepAdhkarValue: false,
        fridayKahfValue: false,
        fajrSnoozeValue: false,
      );
      expect(logic.fajrSnoozeArmed, isFalse);
      expect(
        sent.where((e) => e.ts == 0).map((e) => e.method).toSet(),
        {'scheduleFajrExtra1Alarm', 'scheduleFajrExtra2Alarm'},
      );
    });

    test('disarmFajrSnooze cancels and keeps today disarmed', () async {
      final logic = PrayerTimesLogic();
      await logic.loadNotificationPreference();
      final fajr = DateTime.now().add(const Duration(hours: 2));
      logic.prayerTimes = [fajrAt(fajr)];
      await logic.saveNotificationPreference(
        true,
        <String, bool>{},
        false,
        morningAdhkarValue: false,
        eveningAdhkarValue: false,
        wakeupAdhkarValue: false,
        sleepAdhkarValue: false,
        fridayKahfValue: false,
        fajrChallengeValue: true,
        fajrSnoozeValue: true,
        fajrSnoozeInterval: 15,
      );
      sent.clear();
      await logic.disarmFajrSnooze();
      expect(logic.fajrSnoozeArmed, isFalse);
      // The live head is cancelled (slot 2 was already at 0 from the
      // prior cancel, so the diff correctly skips resending it).
      expect(
        sent.where((e) => e.ts == 0).map((e) => e.method),
        contains('scheduleFajrExtra1Alarm'),
      );
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('fajrSnoozeArmed'), isFalse);
    });
  });
}
