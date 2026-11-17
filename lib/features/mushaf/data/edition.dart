/// Mushaf edition (riwaya/print) selector, ported from quran_app
/// `data/edition.dart` (Riverpod store split out into
/// [MushafSettingsController]).
///
/// One app, one shared theme — every edition reuses the same reader engine,
/// tap-box concept and styling; only the page images, word data, markers,
/// timings and reciters differ per edition. All editions share one asset
/// layout: `assets/mushafs/<id>/{pages,data}/` when bundled, or
/// `<docs>/editions/<id>/{pages,data}/` when downloaded.
///
/// * warshAzraq — Warsh 'an Nafi' (Azraq) (`warsh.zip`, on-demand pack).
/// * hafs — Hafs 'an 'Asim (`hafs.zip`, on-demand pack).
/// * warshAsbahani — Warsh 'an Nafi' (Asbahani)
///   (`asbahani.zip`, on-demand pack).
enum MushafEdition { warshAzraq, hafs, warshAsbahani }

/// Pack download hosts (one zip per edition): release
/// assets on the quran-seg-tool repo, tag `packs` — rebuilt automatically
/// on every push touching the segmentation sources (SQLite word
/// database + light index files; the legacy JSON layout stays
/// readable by already-downloaded installs, see [isPackReadyDir]).
const String kPackZipWarsh =
    'https://github.com/AhmedAzzi/quran-seg-tool/releases/download/packs/warsh.zip';

/// Same release's `hafs.zip` asset.
const String kPackZipHafs =
    'https://github.com/AhmedAzzi/quran-seg-tool/releases/download/packs/hafs.zip';

/// Same release's `asbahani.zip` asset.
const String kPackZipAsbahani =
    'https://github.com/AhmedAzzi/quran-seg-tool/releases/download/packs/asbahani.zip';

String? _packBaseOrNull(String v) =>
    v.trim().isEmpty ? null : v.trim();

extension MushafEditionInfo on MushafEdition {
  /// Stable id persisted in settings.
  String get id => switch (this) {
        MushafEdition.warshAzraq => 'warsh',
        MushafEdition.hafs => 'hafs',
        MushafEdition.warshAsbahani => 'asbahani',
      };

  /// Arabic display name (app bar + switcher).
  String get arName => switch (this) {
        MushafEdition.warshAzraq => 'ورش عن نافع — الأزرق',
        MushafEdition.hafs => 'حفص عن عاصم',
        MushafEdition.warshAsbahani => 'ورش عن نافع — الأصبهاني',
      };

  /// One-word label for tight spaces (reader app bar title).
  /// The picker sheet and tooltips keep the full [arName].
  String get shortName => switch (this) {
        MushafEdition.warshAzraq => 'الأزرق',
        MushafEdition.hafs => 'حفص',
        MushafEdition.warshAsbahani => 'الأصبهاني',
      };

  /// Short audio subtitle used in recitation sheets.
  String get audioLabel => switch (this) {
        MushafEdition.warshAzraq => 'رواية ورش',
        MushafEdition.hafs => 'رواية حفص',
        MushafEdition.warshAsbahani => 'رواية ورش (الأصبهاني)',
      };

  String get dbAsset => 'assets/mushafs/$id/data/quran_db.json';

  /// True for editions shipped inside the app install.
  /// All editions are currently on-demand packs (see `EditionPacks`):
  /// nothing ships in the APK, keeping installs small.
  bool get bundled => false;

  /// One zip per edition (GitHub Release asset, ~120 MB): the 4 data
  /// files plus `pages/001.jpg` … `pages/604.jpg` at the zip root.
  /// Null until the release URLs are configured below.
  String? get packZipUrl => switch (this) {
        MushafEdition.warshAzraq => _packBaseOrNull(kPackZipWarsh),
        MushafEdition.hafs => _packBaseOrNull(kPackZipHafs),
        MushafEdition.warshAsbahani => _packBaseOrNull(kPackZipAsbahani),
      };

  String get boxesAsset => 'assets/mushafs/$id/data/page_boxes.json';

  String get markersAsset =>
      'assets/mushafs/$id/data/page_markers.json';

  String get timingsAsset => 'assets/mushafs/$id/data/timings.json';

  /// Quran text font for detail sheets (page images need no font).
  /// Hafs words render in a Hafs typeface; both Warsh prints share the
  /// Warsh typeface. Theme (colors, dark mode) is identical for all.
  String get quranFont => switch (this) {
        MushafEdition.hafs => 'UthmanicHafs',
        MushafEdition.warshAzraq || MushafEdition.warshAsbahani =>
          'UthmanicWarsh',
      };

  static MushafEdition fromId(String? id) {
    for (final e in MushafEdition.values) {
      if (e.id == id) return e;
    }
    return MushafEdition.warshAzraq;
  }
}
