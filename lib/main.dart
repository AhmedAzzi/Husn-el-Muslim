import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:workmanager/workmanager.dart';

import 'package:small_husn_muslim/app.dart';
import 'package:small_husn_muslim/core/config/app_config.dart';
import 'package:small_husn_muslim/core/navigation/main_destinations.dart';
import 'package:small_husn_muslim/core/navigation/main_shell.dart';
import 'package:small_husn_muslim/core/services/notification_service.dart';
import 'package:small_husn_muslim/core/services/shared_prefs_cache.dart';
import 'package:small_husn_muslim/core/storage/app_database.dart';
import 'package:small_husn_muslim/core/platform/phone_experience_service.dart';
import 'package:small_husn_muslim/features/prayer_times/controllers/prayer_times_logic.dart';
import 'package:small_husn_muslim/features/overlays/presentation/dhikr_reminder_helper.dart';
import 'package:small_husn_muslim/features/mushaf/controllers/mushaf_data_controller.dart';
import 'package:small_husn_muslim/features/mushaf/controllers/mushaf_settings_controller.dart';
import 'package:small_husn_muslim/features/mushaf/data/edition.dart';
import 'package:small_husn_muslim/features/mushaf/data/light_index.dart';
import 'package:small_husn_muslim/features/mushaf/data/markers.dart';
import 'package:small_husn_muslim/features/nakhtem/presentation/controllers/ayah_overlay_lifecycle.dart';
import 'package:small_husn_muslim/features/nakhtem/presentation/controllers/nakhtem_providers.dart';
import 'package:small_husn_muslim/features/todo/controllers/todo_controller.dart';

@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    try {
      // Initialize notification service first
      await NotificationService().init();

      // Initialize logic and trigger data load
      // This will use the cached location and recalculate prayer times
      final logic = PrayerTimesLogic();
      await logic.ensureDataLoaded();

      // Schedule adhkar notifications
      logic.scheduleAdhkarNotifications();

      return true;
    } catch (e) {
      return false;
    }
  });
}

Future<void> main() async {
  final stopwatch = Stopwatch()..start();
  WidgetsFlutterBinding.ensureInitialized();

  // Intl date symbols for the Arabic-only UI. Required before any
  // DateFormat.withLocale call (todo tiles/sheets, pickers) — otherwise
  // non-English locales throw LocaleDataException. In-memory data, ~ms.
  await Future.wait([
    initializeDateFormatting('ar'),
  ]);

  // 2. Initialize PrayerTimesLogic immediately so that the first screen (Onboarding)
  // can find it without waiting for the post-frame callback.
  Get.put(PrayerTimesLogic(), permanent: true);

  // Run the app IMMEDIATELY with onboarding as the default first screen.
  // After SharedPrefs load, we'll either stay on onboarding or switch to home.
  runApp(const MyApp(
    initialHomeScreen: homeScreenAzkar,
    isDarkMode: true,
    showOnboarding: true,
  ));
  // Defers all heavy initialization until after the first frame has rendered
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (kDebugMode) {
      print('⏱ First frame rendered in ${stopwatch.elapsedMilliseconds}ms');
    }
    _initializeAppAsync(stopwatch);
  });
}

Future<void> _initializeAppAsync(Stopwatch stopwatch) async {
  // 1. Load SharedPreferences once and cache it globally
  final prefs = await SharedPreferences.getInstance();
  SharedPrefsCache.init(prefs);
  if (kDebugMode) {
    print('⏱ SharedPrefs loaded in ${stopwatch.elapsedMilliseconds}ms');
  }

  // 1b. Khatma dependencies (khatma tracker + overlay).
  // sqflite only ships a factory on Android/iOS/macOS; on Windows/Linux
  // (and flutter test) route it through the ffi implementation.
  if (!kIsWeb && (Platform.isWindows || Platform.isLinux)) {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  }
  try {
    final database = await AppDatabase.open();
    TodoController.findOrCreate(database);
    initNakhtemDependencies(database, makeNakhtemSettingsController(database));
    initMushafControllers();
    // Warm the ayah-marker spots before the first frame so taps resolve
    // synchronously from launch (best-effort: misses degrade to silence).
    // The light ayah index (~3 MB) warms alongside so search works
    // instantly even before the reader's fast path runs.
    try {
      final ed = Get.isRegistered<MushafSettingsController>()
          ? Get.find<MushafSettingsController>().edition.value
          : MushafEdition.warshAzraq;
      await Future.wait([loadMarkers(ed), loadLightIndex(ed)]);
      // Warm the word-data store in the background (downloaded pack
      // SQLite, if present): fire-and-forget, so the reader usually
      // finds taps and details ready on first visit.
      try {
        if (Get.isRegistered<MushafDataController>()) {
          unawaited(Get.find<MushafDataController>().ensureStoreLoaded());
        }
      } catch (_) {}
    } catch (_) {}
    final overlayObserver = AyahOverlayLifecycleObserver();
    if (Get.isRegistered<PhoneExperienceService>()) {
      overlayObserver.wire(Get.find<PhoneExperienceService>());
    } else {
      overlayObserver.wire(PhoneExperienceService());
    }
    WidgetsBinding.instance.addObserver(overlayObserver);
  } catch (e) {
    if (kDebugMode) print('⚠ Khatma init failed: $e');
  }

  // 2. We already put the Logic in main() so the UI can build safely.
  // We just find it here to continue initialization.
  final logic = Get.find<PrayerTimesLogic>();

  // 2. Check onboarding status and apply theme/home preferences
  final onboardingComplete = prefs.getBool('onboarding_complete') ?? false;
  final savedHomeScreen = prefs.getString('home_screen') ?? homeScreenAzkar;
  final savedIsDarkMode = prefs.getBool('dark_mode') ?? true;
  // Arabic-only UI: the legacy `app_language` value (if any) is ignored and
  // the locale always stays Arabic. The stored key is left untouched
  // (migration-safe: never rename/remove legacy keys).
  Get.updateLocale(const Locale('ar'));

  if (!savedIsDarkMode) {
    Get.changeThemeMode(ThemeMode.light);
  }

  if (onboardingComplete) {
    // Onboarding already done — replace the placeholder onboarding frame
    // with the single MainShell route, selecting the user's preferred
    // home section. Section state lives in the shell's IndexedStack.
    Get.offAll(
      () => MainShell(
        initialDestination: MainDestinationX.fromHomeScreenKey(savedHomeScreen),
      ),
    );
  }
  // If onboarding is NOT complete, the OnboardingScreen is already showing
  // from the initial runApp call — no navigation needed.

  // 3. Initialize background services in parallel
  await Future.wait([
    NotificationService().init().then((_) {
      if (kDebugMode) {
        print(
            '⏱ NotificationService initialized in ${stopwatch.elapsedMilliseconds}ms');
      }
    }),
    DhikrReminderHelper().init().then((_) {
      if (kDebugMode) {
        print(
            '⏱ DhikrReminderHelper initialized in ${stopwatch.elapsedMilliseconds}ms');
      }
    }),
    _initWorkmanager().then((_) {
      if (kDebugMode) {
        print(
            '⏱ Workmanager initialized in ${stopwatch.elapsedMilliseconds}ms');
      }
    }),
  ]);

  // 4. Ensure prayer data is loaded
  await logic.ensureDataLoaded();

  if (kDebugMode) {
    print(
        '⏱ Total initialization completed in ${stopwatch.elapsedMilliseconds}ms');
  }
}

Future<void> _initWorkmanager() async {
  Workmanager().initialize(
    callbackDispatcher,
  );

  Workmanager().registerPeriodicTask(
    "daily_prayer_calculation",
    "calculate_prayer_times_task",
    frequency: const Duration(hours: 12), // Run every 12 hours to be safe
    existingWorkPolicy: ExistingPeriodicWorkPolicy.update,
    constraints: Constraints(
      networkType: NetworkType
          .connected, // Need internet for potentially fetching location if cache is old
    ),
  );
}
