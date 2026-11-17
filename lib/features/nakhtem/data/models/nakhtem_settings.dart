/// Product / app settings for the khatma ("ختمة") experience.
///
/// Only the settings the app actually reads are kept: the mushaf edition
/// (narration) and the selected reciter. Everything else (theme, language,
/// overlay/audio/display toggles, goals) either lives in Husn-el-Muslim's
/// global settings or was never consumed by any code, so it was removed.
///
/// Stored in the local key-value store so it survives restarts.
library;

import 'reciter_model.dart';

class NakhtemSettings {
  const NakhtemSettings({
    this.edition = 'hafs',
    this.mushafReciterId = '',
    this.khatmaReciterId = ReciterCatalog.defaultKhatmaReciterId,
    this.tafsirEnabled = true,
    this.translationEnabled = false,
    this.showDailySummary = true,
    this.overlayEnabled = true,
  });

  final String edition; // QuranEdition.id

  /// Legacy mushaf reciter slot, retained for the persisted
  /// `mushaf_reciter_id` key (migration-safe). No UI writes it anymore.
  final String mushafReciterId;

  /// Reciter for khatma overlay/floating-ayah audio.
  final String khatmaReciterId;

  /// Show the tafsir tab in word details and the tafsir section of the
  /// floating ayah overlay.
  final bool tafsirEnabled;

  /// Show the translation tab in word details.
  final bool translationEnabled;

  /// Show the end-of-day reading summary once per day on the khatma home.
  final bool showDailySummary;

  /// Master switch for the floating ayah overlay (unlock experience).
  /// When false, the native unlock receiver never draws the overlay and any
  /// visible overlay is dismissed. Defaults to true to preserve the previous
  /// always-on-when-active behaviour.
  final bool overlayEnabled;

  NakhtemSettings copyWith({
    String? edition,
    String? mushafReciterId,
    String? khatmaReciterId,
    bool? tafsirEnabled,
    bool? translationEnabled,
    bool? showDailySummary,
    bool? overlayEnabled,
  }) =>
      NakhtemSettings(
        edition: edition ?? this.edition,
        mushafReciterId: mushafReciterId ?? this.mushafReciterId,
        khatmaReciterId: khatmaReciterId ?? this.khatmaReciterId,
        tafsirEnabled: tafsirEnabled ?? this.tafsirEnabled,
        translationEnabled: translationEnabled ?? this.translationEnabled,
        showDailySummary: showDailySummary ?? this.showDailySummary,
        overlayEnabled: overlayEnabled ?? this.overlayEnabled,
      );

  Map<String, String> toKV() => {
        'edition': edition,
        'mushaf_reciter_id': mushafReciterId,
        'khatma_reciter_id': khatmaReciterId,
        'tafsir_enabled': tafsirEnabled.toString(),
        'translation_enabled': translationEnabled.toString(),
        'show_daily_summary': showDailySummary.toString(),
        'overlay_enabled': overlayEnabled.toString(),
      };

  static NakhtemSettings fromKV(Map<String, String> kv) {
    bool b(String k) => kv[k] == 'true';
    // Migrate the old shared `reciter_id` into both independent slots.
    final legacyReciter = kv['reciter_id'] ?? '';
    final storedKhatma = kv['khatma_reciter_id'] ?? legacyReciter;
    return NakhtemSettings(
      edition: kv['edition'] ?? 'hafs',
      mushafReciterId: kv['mushaf_reciter_id'] ?? legacyReciter,
      // Fresh installs and legacy rows with no choice default to
      // Yassin Al-Jazaery; an explicit stored choice is never overridden.
      khatmaReciterId: storedKhatma.isEmpty
          ? ReciterCatalog.defaultKhatmaReciterId
          : storedKhatma,
      tafsirEnabled:
          kv.containsKey('tafsir_enabled') ? b('tafsir_enabled') : true,
      translationEnabled: b('translation_enabled'),
      showDailySummary:
          kv.containsKey('show_daily_summary') ? b('show_daily_summary') : true,
      // Absence = legacy install where the overlay was always on.
      overlayEnabled:
          kv.containsKey('overlay_enabled') ? b('overlay_enabled') : true,
    );
  }
}
