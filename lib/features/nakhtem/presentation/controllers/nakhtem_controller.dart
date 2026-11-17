import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:get/get.dart';

import '../../../../core/logic/quran_index.dart';
import '../../../../core/platform/phone_experience_service.dart';
import '../../../mushaf/controllers/mushaf_data_controller.dart';
import '../../../mushaf/controllers/mushaf_settings_controller.dart';
import '../../../mushaf/data/edition.dart';
import '../../../mushaf/data/overlay_texts.dart';
import '../../../mushaf/data/repository.dart';
import '../../data/models/khatma_models.dart';
import '../../data/repositories/reciter_api_service.dart';
import '../../domain/services/khatma_service.dart';
import '../../domain/services/reading_service.dart';
import 'nakhtem_settings_controller.dart';

/// Main GetX controller for the khatma reading experience.
///
/// State split (critical distinction):
///   * [progress]      — canonical persisted position (single source of truth).
///   * [viewed]        — temporary ayah the user is browsing (Previous/Next).
///                       Never persisted; only an explicit Complete advances.
///
/// So pressing Next and leaving does NOT lose or advance the canonical
/// position; only [completeCurrent] advances it.
class NakhtemController extends GetxController {
  final KhatmaService _khatmaService = Get.find<KhatmaService>();
  final ReadingService _readingService = Get.find<ReadingService>();

  final khatma = Rxn<Khatma>();
  final progress = Rxn<ReadingProgress>();

  /// The temporary ayah currently being viewed (1-based global index).
  final viewed = Rxn<int>();

  final version = Rxn<String>();
  final editions = Rxn<List<String>>();
  final isLoading = false.obs;
  final error = Rxn<String>();

  /// Full Arabic text (and tajweed slices) of the viewed ayah.
  final ayahText = Rxn<String>();
  final ayahSlices = Rxn<List<KemSlicePublic>>();
  final isAyahLoading = false.obs;
  final ayahError = Rxn<String>();

  /// Timestamp when the currently viewed ayah was opened (for duration).
  DateTime? _viewedOpenedAt;

  @override
  void onInit() {
    super.onInit();
    refresh();
  }

  @override
  Future<void> refresh() async {
    isLoading.value = true;
    error.value = null;
    try {
      final k = await _khatmaService.active();
      khatma.value = k;
      if (k != null) {
        final p = await _readingService.load();
        progress.value = p;
        final pub = p ??
            ReadingProgress(
              khatmaId: k.id,
              currentGlobalAyah: k.currentGlobalAyah,
              versesRead: k.versesRead,
            );
        final loc = QuranIndex.instance.locationOf(pub.currentGlobalAyah);
        final meta =
            loc == null ? null : QuranIndex.instance.surahMeta(loc.surah);
        version.value = pub.currentGlobalAyah == 0
            ? ''
            : '${meta?.nameAr ?? ''} ${loc?.ayah ?? ''}';
        editions.value = QuranEdition.all.map((e) => e.id).toList();
        proceedTo(pub.currentGlobalAyah);
        // Reconcile a ✓ tapped while the engine was away, then refresh the
        // native unlock cache for the next genuine OFF → unlock cycle.
        await reconcilePendingCompletion();
      } else {
        progress.value = null;
        viewed.value = null;
        ayahText.value = null;
        await Get.find<PhoneExperienceService>()
            .cacheOverlayAyah(enabled: false);
      }
    } catch (e) {
      error.value = e.toString();
    } finally {
      isLoading.value = false;
    }
  }

  /// Move the *temporary* viewed ayah to [globalIndex] and load its text.
  /// Does not alter canonical progress.
  Future<void> proceedTo(int globalIndex) async {
    final loc = QuranIndex.instance.locationOf(globalIndex);
    if (loc == null) {
      ayahText.value = null;
      ayahError.value = 'invalid_ayah';
      return;
    }
    viewed.value = globalIndex;
    _viewedOpenedAt = DateTime.now();
    await _loadAyahLoc(loc.surah, loc.ayah);
  }

  /// Ayah text for the overlay path. Resolution order (all best-effort):
  ///   1. compact prebuilt tables (`overlay_texts.json`, ~2 MB — safe on
  ///      every device, never parses the 233 MB bundle);
  ///   2. full-database standard-key bridge (editions without the compact
  ///      asset, e.g. downloaded packs).
  /// Position is tracked in standard (Hafs) numbering ([QuranIndex]) while
  /// databases are keyed by edition numbering (Warsh), so a direct `s:a`
  /// lookup would show the wrong verse where numberings differ (e.g.
  /// Warsh Fatiha 1:1 is standard 1:2). Unmapped ayahs stay `missing_ayah`
  /// (never fabricated).
  Future<void> _loadAyahLoc(int surah, int ayah) async {
    isAyahLoading.value = true;
    ayahError.value = null;
    try {
      final text = await _overlayText('$surah:$ayah');
      if (text.isEmpty) {
        ayahError.value = 'missing_ayah';
        ayahText.value = null;
        ayahSlices.value = null;
        return;
      }
      ayahText.value = text;
      ayahSlices.value = null;
    } catch (e) {
      ayahError.value = e.toString();
      ayahText.value = null;
      ayahSlices.value = null;
    } finally {
      isAyahLoading.value = false;
    }
  }

  /// Current mushaf edition for text resolution (Warsh fallback when the
  /// settings controller is unavailable, e.g. tests).
  MushafEdition _overlayEdition() {
    try {
      if (Get.isRegistered<MushafSettingsController>()) {
        return Get.find<MushafSettingsController>().edition.value;
      }
    } catch (_) {}
    return MushafEdition.warshAzraq;
  }

  /// Body text for a standard ayah key: compact tables first, full-DB
  /// bridge as fallback. Never throws ('' on any failure).
  Future<String> _overlayText(String stdKey) async {
    try {
      final compact = await loadOverlayTexts(_overlayEdition());
      final hit = compact?.textFor(stdKey) ?? '';
      if (hit.isNotEmpty) return hit;
    } catch (e) {
      debugPrint('khatma overlay: compact texts failed for $stdKey: $e');
    }
    try {
      final repo = await _mushafRepo();
      return repo?.ayahTextForStd(stdKey) ?? '';
    } catch (e) {
      debugPrint('khatma overlay: bridge failed for $stdKey: $e');
      return '';
    }
  }

  /// Short gloss for a standard ayah key: compact tables first, `mar`
  /// entry of the full DB as fallback. Capped overlay-sized. Never
  /// throws ('' on any failure).
  Future<String> _overlayTafsir(
    String stdKey,
    List<String> warshKeys,
    QuranRepository? repo,
  ) async {
    try {
      final compact = await loadOverlayTexts(_overlayEdition());
      final hit = compact?.tafsirFor(stdKey) ?? '';
      if (hit.isNotEmpty) return capOverlayTafsir(hit);
    } catch (e) {
      debugPrint('khatma overlay: compact tafsir failed for $stdKey: $e');
    }
    try {
      if (repo != null) {
        for (final k in warshKeys) {
          final entry = repo.db.ayahs[k];
          final mar = entry?.tafsirs['mar'];
          if (mar != null && mar.isNotEmpty) {
            final gloss = cleanTafsir(mar.entries.first.value);
            if (gloss.isNotEmpty) return capOverlayTafsir(gloss);
          }
        }
      }
    } catch (e) {
      debugPrint('khatma overlay: bridge tafsir failed for $stdKey: $e');
    }
    return '';
  }

  /// Edition database for ayah text: the current mushaf edition when its
  /// controllers are registered, else null (graceful `missing_ayah`).
  /// Loads on demand and caches. Only reached when the compact tables
  /// are absent (downloaded pack editions).
  Future<QuranRepository?> _mushafRepo() async {
    try {
      if (!Get.isRegistered<MushafDataController>()) {
        debugPrint('khatma overlay: MushafDataController not registered');
        return null;
      }
      final data = Get.find<MushafDataController>();
      return await data.dbFor(_overlayEdition());
    } catch (e) {
      debugPrint('khatma overlay: full DB load failed: $e');
      return null;
    }
  }

  Future<void> previous() async {
    final cur = viewed.value ?? progress.value?.currentGlobalAyah ?? 1;
    if (cur <= 1) return;
    await proceedTo(cur - 1);
  }

  Future<void> next() async {
    final cur = viewed.value ?? progress.value?.currentGlobalAyah ?? 1;
    final nextIdx = cur + 1;
    final loc = QuranIndex.instance.locationOf(nextIdx);
    if (loc == null) return; // end of quran
    await proceedTo(nextIdx);
  }

  /// The ONLY action that completes the current ayah and advances the
  /// canonical position + khatma. Records a completed reading event.
  Future<bool> completeCurrent({String? source}) async {
    final elapsed = _viewedOpenedAt == null
        ? Duration.zero
        : DateTime.now().difference(_viewedOpenedAt!);
    final result = await _readingService.completeCurrent(
      source: source ?? 'reader',
      now: DateTime.now(),
      elapsed: elapsed,
    );
    await _khatmaService.active().then((k) => khatma.value = k);
    final p = result.progress;
    if (p == null) {
      error.value = 'no_active_khatma';
      return false;
    }
    progress.value = p;
    if (result.khatmaCompleted) {
      // Khatma finished.
      khatma.value = null;
      progress.value = null;
      viewed.value = null;
      ayahText.value = null;
      await syncOverlayCache();
      return true;
    }
    await proceedTo(p.currentGlobalAyah);
    await syncOverlayCache();
    return true;
  }

  /// "Later": postpone without advancing. Records a later event.
  Future<void> later({String? source}) async {
    await _readingService.markLater(source: source ?? 'reader');
    // Keep the same canonical + viewed ayah so the next open shows it again.
  }

  /// Complete the ayah currently displayed in the overlay (which may differ
  /// from the canonical position after prev/next browsing). Forward-only:
  /// re-reading an already-read ayah changes nothing.
  Future<bool> completeDisplayed(int globalAyah, {String? source}) async {
    final elapsed = _viewedOpenedAt == null
        ? Duration.zero
        : DateTime.now().difference(_viewedOpenedAt!);
    final result = await _readingService.completeAt(
      globalAyah: globalAyah,
      source: source ?? 'overlay',
      now: DateTime.now(),
      elapsed: elapsed,
    );
    await _khatmaService.active().then((k) => khatma.value = k);
    final p = result.progress;
    if (p == null) {
      error.value = 'no_active_khatma';
      return false;
    }
    progress.value = p;
    if (result.khatmaCompleted) {
      khatma.value = null;
      progress.value = null;
      viewed.value = null;
      ayahText.value = null;
      await syncOverlayCache();
      return true;
    }
    await proceedTo(p.currentGlobalAyah);
    await syncOverlayCache();
    return true;
  }

  /// Start a new khatma at [startingGlobalAyah] after onboarding.
  Future<bool> startKhatma({
    required int startingGlobalAyah,
    required String edition,
    String? name,
  }) async {
    final n = name ?? 'ختمة';
    try {
      final k = await _khatmaService.start(
        name: n,
        edition: edition,
        startingGlobalAyah: startingGlobalAyah,
      );
      khatma.value = k;
      final p = ReadingProgress(
        khatmaId: k.id,
        currentGlobalAyah: startingGlobalAyah,
        versesRead: 0,
      );
      await _readingService.saveProgress(p);
      progress.value = p;
      await proceedTo(startingGlobalAyah);
      await syncOverlayCache();
      return true;
    } catch (e) {
      error.value = e.toString();
      return false;
    }
  }

  int? get currentGlobalAyah => progress.value?.currentGlobalAyah;

  /// Moves the active khatma's current position to [globalIndex] (manual
  /// reposition from the home selectors — forward or backward).
  /// Persists both the khatma row and the canonical progress, reloads state
  /// and refreshes the overlay cache. Returns false when there is no active
  /// khatma or the index is out of range.
  Future<bool> moveTo(int globalIndex) async {
    try {
      final k = khatma.value;
      if (k == null) return false;
      if (QuranIndex.instance.locationOf(globalIndex) == null) return false;
      final updated = await _khatmaService.update(
        k.copyWith(currentGlobalAyah: globalIndex),
      );
      if (updated == null) return false;
      khatma.value = updated;
      final p = progress.value;
      if (p != null) {
        final moved = p.copyWith(currentGlobalAyah: globalIndex);
        await _readingService.saveProgress(moved);
        progress.value = moved;
      }
      await proceedTo(globalIndex);
      await syncOverlayCache();
      return true;
    } catch (e) {
      error.value = e.toString();
      return false;
    }
  }

  /// Resolved (surah, ayah) for the temporary viewed ayah.
  ({int surah, int ayah})? get viewedLocation {
    final idx = viewed.value;
    if (idx == null) return null;
    return QuranIndex.instance.locationOf(idx);
  }

  /// Pushes the *canonical* next ayah (the one to read) to the always-on-top
  /// system overlay, together with its neighbours so prev/next work inside
  /// the overlay. The in-app screens never display the ayah — it lives only
  /// in the overlay.
  ///
  /// Returns false when there is no khatma or the overlay permission is
  /// missing. When the overlay window itself is blocked (some OEM skins
  /// reject it even with the permission granted), falls back to a heads-up
  /// notification carrying the same ayah and reports success — the ayah
  /// still reaches the user ([usedNotificationFallback] tells the UI).
  Future<bool> publishAyahToOverlay() async {
    usedNotificationFallback.value = false;
    final idx =
        progress.value?.currentGlobalAyah ?? khatma.value?.currentGlobalAyah;
    if (idx == null || idx == 0) {
      debugPrint('khatma overlay: no active position');
      return false;
    }
    await proceedTo(idx); // ensure the text is loaded for this ayah
    final cur = await _ayahBundle(idx);
    if (cur == null) {
      debugPrint('khatma overlay: no bundle for global ayah $idx');
      return false;
    }
    final svc = Get.find<PhoneExperienceService>();
    final shown = await svc.showAyahOverlay(
      title: cur['title'] as String,
      body: cur['body'] as String,
      globalAyah: idx,
      surah: cur['surah'] as int,
      ayah: cur['ayah'] as int,
      meta: cur['meta'] as String,
      // Short Mukhtasar gloss (overlay-sized, capped); the native card
      // hides the section when empty (religious text is never fabricated).
      tafsir: cur['tafsir'] as String? ?? '',
      audioUrl: cur['audioUrl'] as String? ?? '',
      prev: await _ayahBundle(idx - 1),
      next: await _ayahBundle(idx + 1),
    );
    if (shown) return true;
    // Overlay window blocked on this device: fall back to notification.
    debugPrint('khatma overlay: window blocked, trying notification');
    try {
      final notified = await svc.showAyahNotification(
        title: cur['title'] as String,
        body: cur['body'] as String,
      );
      usedNotificationFallback.value = notified;
      return notified;
    } catch (e) {
      debugPrint('khatma overlay: notification fallback failed: $e');
      return false;
    }
  }

  /// True when the last [publishAyahToOverlay] reached the user through a
  /// notification because the overlay window was blocked on this device.
  final usedNotificationFallback = false.obs;

  /// Handles one of the native overlay buttons:
  ///   * `completed` (✓) — the displayed ayah was read → complete it (which
  ///     advances from there; forward-only, never moves backwards).
  ///   * `later` (◷ clock) — postpones → the SAME ayah is shown next time.
  Future<void> handleOverlayAction(
    String action, {
    int globalAyah = 0,
    int surah = 0,
    int ayah = 0,
  }) async {
    if (action == 'completed') {
      final cur = progress.value?.currentGlobalAyah ??
          khatma.value?.currentGlobalAyah ??
          0;
      if (globalAyah > 0 && cur > 0 && globalAyah > cur) {
        await completeDisplayed(globalAyah, source: 'overlay');
      } else if (globalAyah <= 0 || cur <= 0 || globalAyah == cur) {
        await completeCurrent(source: 'overlay');
      }
      // globalAyah < cur: re-read of an old ayah → nothing to advance.
    } else if (action == 'later') {
      await later(source: 'overlay');
    }
    await dismissOverlay();
  }

  /// Loads one ayah bundle (title/body/meta/tafsir/location) without touching
  /// the temporary viewed state. Returns null for out-of-range or missing
  /// ayahs. Text comes from the compact tables first (safe on every
  /// device), full-DB bridge as fallback. Tafsir is the short Mukhtasar
  /// gloss, capped overlay-sized; '' when unavailable — the native card
  /// hides the section then.
  Future<Map<String, Object?>?> _ayahBundle(int globalIndex) async {
    final loc = QuranIndex.instance.locationOf(globalIndex);
    if (loc == null) return null;
    try {
      final stdKey = '${loc.surah}:${loc.ayah}';
      // Body first: covers the keyless Basmala (1:1), so only a truly
      // empty text degrades to null.
      final body = await _overlayText(stdKey);
      if (body.isEmpty) {
        debugPrint('khatma overlay: empty body for $stdKey');
        return null;
      }
      final meta = QuranIndex.instance.surahMeta(loc.surah);
      final name = meta?.nameAr ?? '';
      // Tafsir section of the floating overlay (native hides it when empty).
      String tafsir = '';
      try {
        final compact = await loadOverlayTexts(_overlayEdition());
        tafsir = capOverlayTafsir(compact?.tafsirFor(stdKey) ?? '');
        if (tafsir.isEmpty) {
          final repo = await _mushafRepo();
          if (repo != null) {
            tafsir = await _overlayTafsir(
                stdKey, repo.ayahKeysForStd(stdKey), repo);
          }
        }
      } catch (e) {
        debugPrint('khatma overlay: tafsir failed for $stdKey: $e');
      }
      // Per-ayah streams for the native overlay play button, ordered
      // primary-first with mirror fallbacks and newline-joined into one
      // string ('' when no reciter is selected — native toasts instead of
      // failing silently). The native player tries each in order.
      // API reciters resolve their exact bitrate via audioCandidates,
      // because not every edition is served at every bitrate.
      List<String> urls = const [];
      try {
        final reciter =
            Get.find<NakhtemSettingsController>().selectedKhatmaReciter;
        final apiId = reciter?.apiIdentifier;
        if (reciter != null && apiId != null) {
          try {
            urls = await Get.find<ReciterApiService>().audioCandidates(
              identifier: apiId,
              globalAyah: globalIndex,
            );
          } catch (_) {
            urls = reciter.buildUrls(loc.surah, loc.ayah);
          }
        } else {
          urls = reciter?.buildUrls(loc.surah, loc.ayah) ?? const [];
        }
      } catch (_) {
        // best effort only
      }
      final audioUrl = urls.join('\n');
      return {
        'title': '$name ${loc.ayah}',
        'body': body,
        // Reference-style location line, e.g. "(نوح - 4 / 28)".
        'meta': '($name - ${loc.ayah} / ${meta?.ayahCount ?? ''})',
        'tafsir': tafsir,
        'audioUrl': audioUrl,
        'globalAyah': globalIndex,
        'surah': loc.surah,
        'ayah': loc.ayah,
      };
    } catch (_) {
      return null;
    }
  }

  /// Writes the canonical next ayah + its neighbours + the enabled flag to the
  /// native cache so the unlock receiver can draw the overlay while Dart is
  /// paused (screen off). Best effort — never throws.
  Future<void> syncOverlayCache() async {
    try {
      final svc = Get.find<PhoneExperienceService>();
      // Master kill-switch from settings: when the user disables the overlay,
      // the unlock receiver must never draw, so cache disabled + dismiss any
      // visible surface. Manual `publishAyahToOverlay` (explicit "start now")
      // still works on demand.
      final overlayOn = !Get.isRegistered<NakhtemSettingsController>() ||
          Get.find<NakhtemSettingsController>().settings.value.overlayEnabled;
      if (!overlayOn) {
        try {
          await svc.dismissAyahOverlay();
        } catch (_) {}
        await svc.cacheOverlayAyah(enabled: false);
        return;
      }
      // The overlay has no other toggle — it is enabled whenever a khatma is
      // active and [overlayEnabled] is on, so the unlock receiver can draw
      // the ayah.
      final idx = progress.value?.currentGlobalAyah ??
          khatma.value?.currentGlobalAyah ??
          0;
      if (idx <= 0 || khatma.value == null) {
        await svc.cacheOverlayAyah(enabled: false);
        return;
      }
      final cur = await _ayahBundle(idx);
      if (cur == null) {
        await svc.cacheOverlayAyah(enabled: false);
        return;
      }
      await svc.cacheOverlayAyah(
        enabled: true,
        title: cur['title'] as String,
        body: cur['body'] as String,
        meta: cur['meta'] as String,
        tafsir: cur['tafsir'] as String? ?? '',
        audioUrl: cur['audioUrl'] as String? ?? '',
        globalAyah: idx,
        surah: cur['surah'] as int,
        ayah: cur['ayah'] as int,
        prev: await _ayahBundle(idx - 1),
        next: await _ayahBundle(idx + 1),
      );
    } catch (_) {
      // best effort only
    }
  }

  /// Reconciles a ✓ tap that was persisted natively while the engine was dead
  /// or frozen, then refreshes the unlock cache. Safe to call on every resume
  /// and startup: it advances at most once, forward-only.
  Future<void> reconcilePendingCompletion() async {
    try {
      final svc = Get.find<PhoneExperienceService>();
      final pending = await svc.consumePendingCompletion();
      if (pending > 0 && khatma.value != null) {
        final cur = progress.value?.currentGlobalAyah ??
            khatma.value?.currentGlobalAyah ??
            0;
        if (cur > 0 && pending == cur) {
          await completeCurrent(source: 'overlay-pending');
          return;
        }
        if (cur > 0 && pending > cur) {
          await completeDisplayed(pending, source: 'overlay-pending');
          return;
        }
      }
      await syncOverlayCache();
    } catch (_) {
      // best effort only
    }
  }

  /// Dismisses any currently shown overlay.
  Future<void> dismissOverlay() async =>
      Get.find<PhoneExperienceService>().dismissAyahOverlay();

  /// Full reset: dismisses the overlay, wipes every khatma + reading event +
  /// saved position, then reloads (khatma/progress become null).
  /// Khatma *settings* (reciter, edition, display flags) are kept.
  Future<void> resetAllProgress() async {
    try {
      final svc = Get.find<PhoneExperienceService>();
      try {
        await svc.dismissAyahOverlay();
      } catch (_) {}
      try {
        await svc.cacheOverlayAyah(enabled: false);
      } catch (_) {}
    } catch (_) {}
    await _khatmaService.clearAll();
    await _readingService.clearAll();
    await refresh();
    await syncOverlayCache();
  }
}

/// Public-friendly slice used to render tajweed-colored ayah without leaking
/// the internal [Skeleton]-style types.
class KemSlicePublic {
  const KemSlicePublic({
    required this.start,
    required this.end,
    required this.cls,
  });
  final int start;
  final int end;
  final String cls;
}
