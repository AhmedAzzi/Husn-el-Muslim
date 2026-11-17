import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../../../core/services/shared_prefs_cache.dart';
import '../data/edition.dart';
import '../mushaf_theme.dart';
import '../data/edition_reciters.dart';
import '../data/markers.dart';
import 'edition_pack_controller.dart';
import 'hd_pages_controller.dart';
import 'mushaf_audio_controller.dart';
import 'mushaf_bookmark_controller.dart';
import 'mushaf_data_controller.dart';

/// Reader selection state, ported from quran_app's Riverpod providers
/// (`currentEditionProvider`, `selectedReciterProvider`,
/// `currentPageProvider`, `selectedWordProvider`, `selectedMarkerProvider`,
/// `pageZoomedProvider`, `fullScreenProvider`) into one GetX controller.
///
/// Persistence uses Husn's [SharedPrefsCache] (same values the Hive
/// `settings` box held: edition id, reciter id).
class MushafSettingsController extends GetxController {
  static const _editionKey = 'mushaf_edition';
  static const _reciterKey = 'mushaf_reciter_id';
  static const _themeKey = 'mushaf_theme_mode';
  static const _dimKey = 'mushaf_dim';
  static const _lastPagePrefix = 'mushaf_last_page_';
  static const _legacyLastPageKey = 'mushaf_last_page';

  /// Max black-overlay opacity for the brightness reducer (70%).
  static const maxDim = 0.7;

  /// Currently selected mushaf edition (riwaya/print).
  final edition = MushafEdition.warshAzraq.obs;

  /// Selected reciter id for the current edition.
  final reciterId = RxString(EditionReciters.defaultId(MushafEdition.warshAzraq));

  /// Currently visible mushaf page ("001").
  final currentPage = RxnString();

  /// Currently selected word key ("surah:appAyah:wordPos").
  final selectedWord = RxnString();

  /// Currently tapped ayah-end marker spot (gold circle context).
  /// Null whenever the last tap hit a word or nothing at all.
  final selectedMarker = Rxn<AyahMarker?>();

  /// True while the visible page is pinch-zoomed (PageView swipe off).
  final pageZoomed = false.obs;

  /// Full-screen reading mode (app bar + drawer hidden; the Android
  /// status + navigation bars stay visible).
  final fullScreen = false.obs;

  /// Reader display theme (light / dark). Independent of the
  /// app-wide dark mode; defaults to light paper.
  final themeMode = MushafThemeMode.light.obs;

  /// Brightness reducer: black overlay opacity over the page (0..[maxDim]).
  /// 0 = full brightness. Purely visual, never touches system brightness.
  final dimOpacity = 0.0.obs;

  MushafReciter get reciter =>
      EditionReciters.ofId(edition.value, reciterId.value);

  @override
  void onInit() {
    super.onInit();
    _load();
    // Persist every visible-page change so a restart resumes where the
    // reader left off (e.g. page 020, not 001). Cheap: one string write
    // per page turn.
    ever<String?>(currentPage, _persistCurrentPage);
  }

  static String pageKeyFor(MushafEdition ed) => '$_lastPagePrefix${ed.id}';

  static bool isValidPage(String? page) {
    if (page == null || page.length != 3) return false;
    final n = int.tryParse(page);
    return n != null && n >= 1 && n <= 604;
  }

  String? _readStoredPage(MushafEdition ed) {
    try {
      final prefs = SharedPrefsCache.instance;
      final stored = prefs.getString(pageKeyFor(ed)) ??
          (ed == MushafEdition.warshAzraq
              ? prefs.getString(_legacyLastPageKey)
              : null);
      return isValidPage(stored) ? stored : null;
    } catch (_) {
      return null;
    }
  }

  void _persistCurrentPage(String? page) {
    if (!isValidPage(page)) return;
    try {
      SharedPrefsCache.instance.setString(pageKeyFor(edition.value), page!);
    } catch (_) {}
  }

  void _load() {
    try {
      final prefs = SharedPrefsCache.instance;
      final storedEdition =
          MushafEditionInfo.fromId(prefs.getString(_editionKey));
      edition.value = storedEdition;
      final storedReciter = prefs.getString(_reciterKey);
      reciterId.value = (storedReciter == null || storedReciter.isEmpty)
          ? EditionReciters.defaultId(storedEdition)
          : storedReciter;
      currentPage.value = _readStoredPage(storedEdition);
      themeMode.value = MushafThemeMode.fromId(prefs.getString(_themeKey));
      dimOpacity.value = _clampDim(prefs.getDouble(_dimKey) ?? 0.0);
    } catch (_) {
      // Keep defaults when storage is unavailable (tests).
    }
  }

  Future<void> selectReciter(String id) async {
    reciterId.value = id;
    try {
      await SharedPrefsCache.instance.setString(_reciterKey, id);
    } catch (_) {}
  }

  static double _clampDim(double v) => v.clamp(0.0, maxDim).toDouble();

  /// Switches the reader display theme and persists it.
  Future<void> setThemeMode(MushafThemeMode mode) async {
    if (themeMode.value == mode) return;
    themeMode.value = mode;
    try {
      await SharedPrefsCache.instance.setString(_themeKey, mode.id);
    } catch (_) {}
  }

  /// Sets the brightness-reducer overlay opacity (clamped 0..[maxDim]).
  Future<void> setDim(double value) async {
    final clamped = _clampDim(value);
    dimOpacity.value = clamped;
    try {
      await SharedPrefsCache.instance.setDouble(_dimKey, clamped);
    } catch (_) {}
  }

  /// Switches the reader to [ed]: stops recitation (queues belong to the
  /// old edition), clears selection, persists, reloads data and warms
  /// markers. Only call for fully downloaded editions.
  Future<void> selectEdition(MushafEdition ed) async {
    if (edition.value == ed) return;
    try {
      if (Get.isRegistered<MushafAudioController>()) {
        await Get.find<MushafAudioController>().stop();
      }
    } catch (_) {}
    selectedWord.value = null;
    selectedMarker.value = null;
    pageZoomed.value = false;
    edition.value = ed;
    // Resume the new edition where it was left off (null = fresh 001).
    currentPage.value = _readStoredPage(ed);
    // Unknown ids from another edition fall back to the edition default.
    reciterId.value = EditionReciters.ofId(ed, reciterId.value).id;
    try {
      final prefs = SharedPrefsCache.instance;
      await prefs.setString(_editionKey, ed.id);
      await prefs.setString(_reciterKey, reciterId.value);
    } catch (_) {}
    try {
      if (Get.isRegistered<MushafDataController>()) {
        await Get.find<MushafDataController>().loadEdition(ed);
      }
    } catch (_) {}
    try {
      await loadMarkers(ed);
    } catch (_) {}
  }

  /// Whether [ed] can be opened right now (its pack is downloaded).
  bool isEditionReady(MushafEdition ed) {
    try {
      if (Get.isRegistered<EditionPackController>()) {
        return Get.find<EditionPackController>().isReady(ed);
      }
    } catch (_) {}
    return false;
  }

  void setFullScreen(bool full) {
    fullScreen.value = full;
    try {
      // Full-screen hides only the app chrome (app bar, drawer): the
      // Android status + navigation bars stay visible (edge-to-edge),
      // unlike immersive mode which hides them. Icons follow the page
      // paper (dark icons on light, light icons on night); exiting
      // restores the light icons matching the app bars.
      final darkPage = themeMode.value.isDark;
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle(
        statusBarIconBrightness:
            full ? (darkPage ? Brightness.light : Brightness.dark) : Brightness.light,
        systemNavigationBarIconBrightness:
            full ? (darkPage ? Brightness.light : Brightness.dark) : Brightness.light,
      ));
    } catch (_) {}
  }

  static MushafSettingsController get to => Get.find<MushafSettingsController>();
}

/// Registers the mushaf controllers. Call once from `main()` after
/// [SharedPrefsCache.init].
void initMushafControllers() {
  if (!Get.isRegistered<MushafSettingsController>()) {
    Get.put(MushafSettingsController(), permanent: true);
  }
  if (!Get.isRegistered<MushafDataController>()) {
    Get.put(MushafDataController(), permanent: true);
  }
  if (!Get.isRegistered<MushafBookmarkController>()) {
    Get.put(MushafBookmarkController(), permanent: true);
  }
  if (!Get.isRegistered<MushafAudioController>()) {
    Get.put(MushafAudioController(), permanent: true);
  }
  if (!Get.isRegistered<HdPagesController>()) {
    Get.put(HdPagesController(), permanent: true);
  }
  if (!Get.isRegistered<EditionPackController>()) {
    Get.put(EditionPackController(), permanent: true);
  }
}
