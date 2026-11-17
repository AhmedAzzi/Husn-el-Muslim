import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:small_husn_muslim/core/platform/phone_experience_service.dart';
import 'package:small_husn_muslim/core/services/shared_prefs_cache.dart';
import 'package:small_husn_muslim/core/storage/app_database.dart';
import 'package:small_husn_muslim/features/nakhtem/data/repositories/khatma_repository.dart';
import 'package:small_husn_muslim/features/nakhtem/data/repositories/reading_repository.dart';
import 'package:small_husn_muslim/features/nakhtem/domain/services/khatma_service.dart';
import 'package:small_husn_muslim/features/nakhtem/domain/services/reading_service.dart';
import 'package:small_husn_muslim/features/nakhtem/presentation/controllers/nakhtem_controller.dart';

// Overlay robustness across devices: when an OEM skin blocks the overlay
// window even with the permission granted, publishing must fall back to
// a heads-up notification carrying the same ayah instead of failing.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late AppDatabase db;
  late NakhtemController ctl;
  late Map<String, dynamic> lastNotification;
  late bool overlayBlocked;

  Future<Object?> phoneHandler(MethodCall call) async {
    switch (call.method) {
      case 'showAyahOverlay':
        return !overlayBlocked;
      case 'showAyahNotification':
        lastNotification = {
          'title': call.arguments['title'],
          'body': call.arguments['body'],
        };
        return true;
      default:
        return true;
    }
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    SharedPrefsCache.init(await SharedPreferences.getInstance());
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('khatmah/phone_experience'),
      phoneHandler,
    );
    overlayBlocked = false;
    lastNotification = {};
    db = await AppDatabase.open(overridePath: inMemoryDatabasePath);
    final khatmaRepo = KhatmaRepository(db);
    final readingRepo = ReadingRepository(db);
    Get.put(KhatmaService(khatmaRepo));
    Get.put(ReadingService(
      readingRepo: readingRepo,
      khatmaRepo: khatmaRepo,
    ));
    Get.put(PhoneExperienceService());
    ctl = Get.put(NakhtemController());
    // Fresh khatma at the very first ayah (Basmala, keyless in Warsh).
    await ctl.startKhatma(startingGlobalAyah: 1, edition: 'hafs');
  });

  tearDown(() async {
    Get.reset();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('khatmah/phone_experience'),
      null,
    );
    await db.close();
  });

  test('overlay success path reports no fallback', () async {
    overlayBlocked = false;
    final shown = await ctl.publishAyahToOverlay();
    expect(shown, isTrue);
    expect(ctl.usedNotificationFallback.value, isFalse);
    expect(lastNotification, isEmpty);
  });

  test('blocked overlay falls back to notification with the ayah', () async {
    overlayBlocked = true;
    final shown = await ctl.publishAyahToOverlay();
    expect(shown, isTrue);
    expect(ctl.usedNotificationFallback.value, isTrue);
    expect(lastNotification['title'], contains('1'));
    expect(lastNotification['body'], contains('بِسْمِ'));
  });

  test('blocked overlay and blocked notification still report failure',
      () async {
    overlayBlocked = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('khatmah/phone_experience'),
      (call) async => false,
    );
    final shown = await ctl.publishAyahToOverlay();
    expect(shown, isFalse);
  });
}
