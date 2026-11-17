# Husn el-Muslim (حصن المسلم)

Open-source Flutter Islamic app: daily adhkar, accurate prayer times with native alarms, Fajr wake-up challenge, Warsh mushaf reader with khatma tracking, electronic masbaha, dua, ruqyah, qibla compass, and nearby mosque finder.

- **Package:** `small_husn_muslim`
- **Version:** 1.4.0+2
- **Stack:** Flutter 3.41.x / Dart 3.11, GetX, SharedPreferences + sqflite
- **Locales:** Arabic (default, RTL forced app-wide), English, French
- **Platforms:** Android (primary, native alarm layer in Kotlin), iOS, plus Linux/Windows/macOS via sqflite FFI

## Features

| Section | What it does |
|---|---|
| Adhkar (الأذكار) | Hisn el-Muslim adhkar from `assets/hisnmuslim.json`, custom dhikr, morning/evening reminders |
| Mushaf (القرآن) | Warsh ʿan Nāfiʿ page reader (page images + tap-to-ayah overlay, search, audio timings), Hafs font fallback |
| Khatma (الختمة) | Khatma progress tracker with ayah overlay lifecycle (`nakhtem/`) |
| Mawaqit (المواقيت) | Prayer times via hand-rolled `PrayerCalculationEngine` over the `adhan` package (madhab, custom angles, per-prayer offsets, device-zone midnight) |
| Native alarms | Exact Android alarms via `AlarmScheduler` → `PrayerAlarmReceiver` (deterministic IDs: Fajr 9001, prayers 9002–9010, Suhoor/Pre-Fajr/Bedtime/Pre/Post 9101–9105), full-volume adhan, Fajr challenge integration |
| Fajr challenge | Wake-up challenge that can't be bypassed by swiping from Recents; logs under `fajr_log_*` |
| Tasbih (المسبحة) | Electronic masbaha with counter background and click sound |
| Dua / Ruqyah / Names | Dua collection, ruqyah, Asmaʾ Allah al-Husna |
| Qibla | Compass-based qibla finder (`sensors_plus` + `geolocator`) |
| Mosque map | Nearby mosque finder (`flutter_map` + bundled `assets/mosques/`) |
| Todo / Tasks | Prayer-linked todo tasks + native widget (replaced the old tracking system) |
| Settings | Theme (dark default), language, home-screen choice, notification/overlay prefs |

## Getting started

Requirements: Flutter 3.41.x SDK.

```sh
flutter pub get
flutter run
```

Regenerate after editing localizations or mushaf data:

```sh
flutter gen-l10n          # after any lib/l10n/*.arb edit
dart tool/build_mushaf_overlay_texts.dart  # after any warsh quran_db.json change
dart run tool/build_mushaf_db.dart          # rebuilds quran.db (large, untracked ~245MB artifact)
```

Verify before finishing work:

```sh
flutter analyze
flutter test
flutter test test/<name>_test.dart   # single suite, e.g. test/plural_strings_test.dart
flutter build apk --debug            # validates Kotlin + resources compile
```

No CI, no task runner. Lint is `package:flutter_lints/flutter.yaml` via `analysis_options.yaml`.

## Architecture

```text
lib/
  main.dart          # staged startup: runApp immediately, heavy init post-first-frame
  app.dart           # MyApp (GetMaterialApp, ar default, dark default, forced RTL)
  core/              # services, storage (AppDatabase), platform channels, theme, navigation
  features/          # alarms, prayer_times, fajr_challenge, quran (mushaf), nakhtem,
                     # azkar, dua, ruqyah, asmaa_allah, masbaha, qibla, todo, tasks,
                     # dashboard, onboarding, settings, overlays, book
  l10n/              # app_ar/en/fr.arb source + generated app_localizations*.dart
android/app/src/main/kotlin/com/ahmed/hisnelmuslim/
  AlarmScheduler.kt, PrayerAlarmReceiver.kt, ...  # single native scheduling layer
assets/
  hisnmuslim.json, book_structured.json, mosques/  # mushaf editions are on-demand packs (quran-seg-tool packs release), not bundled
```

- **Startup** (`lib/main.dart`): `runApp` renders onboarding immediately; `PrayerTimesLogic` is `Get.put` permanent from frame one; heavy init (SharedPrefs, Quran DB, notifications, Workmanager, prayer data) runs in `_initializeAppAsync` post-first-frame.
- **Prayer math:** use `PrayerCalculationEngine`; don't call `adhan` directly.
- **Native alarms:** `AlarmScheduler` is the only scheduling layer; always cancel-before-schedule. `PrayerAlarmReceiver` is `exported=false` — shell broadcasts are blocked by design, don't "fix" that.
- **Persistence:** SharedPreferences only (+ week-JSON cache). Keys are migration-safe — never rename/remove legacy keys (`fajrChallengeEnabled`, `fajr_log_*`, `ptrack_*`); `clearAll()` wipes logs but preserves settings. New opt-in features default OFF (`?? false`).
- **State:** GetX (`Get.put` / `GetMaterialApp`), no other state library.

## Localization

- Source of truth: `lib/l10n/app_{ar,en,fr}.arb`. Never hand-edit generated `app_localizations*.dart`.
- Plurals must use `{count}` interpolation — never a literal `#` (`gen-l10n` emits `pluralLogic`, which never substitutes `#`). Guarded by `test/plural_strings_test.dart`.
- Religious source text (Quran/Hadith/adhkar/dua bodies) stays Arabic — never machine-translate it.
- `context.loc` must be null-safe with Arabic fallback; in controllers without context use `lookupAppLocalizations(Locale(...))`.
- After any ARB edit run `flutter gen-l10n` (also runs on `flutter pub get` per `l10n.yaml`).

## Testing

~116 tests, all green. Quirks copied from existing tests:

- `SharedPreferences.setMockInitialValues({})` in `setUp`; code reading prefs via `SharedPrefsCache` also needs `SharedPrefsCache.init(await SharedPreferences.getInstance())`.
- `PrayerTimesLogic` creates an `AudioPlayer` — mock `xyz.luan/audioplayers` + `xyz.luan/audioplayers.global` channels (see `test/settings_build_crash_test.dart`) or `dispose()` crashes on `getCurrentPosition`.
- Notification tests must use `test/support/fake_android_notifications.dart` (`FlutterLocalNotificationsPlatform.instance = fake`).
- DB code on Windows/Linux/test host needs `sqfliteFfiInit(); databaseFactory = databaseFactoryFfi;` (same guard as `main.dart`).

## Permissions (Android)

Location (prayer times, qibla, mosques), exact alarms + WakeLock (prayer/Fajr alarms), notifications, foreground service (adhan playback), overlay (dhikr reminder). See `android/app/src/main/AndroidManifest.xml`.
