/*
 * Warsh reciter catalog + queue builder, traced from the Warsh APK
 * (`com.matarmohamed.quran` v1.6.79) rather than guessed.
 *
 * Verified findings (see report):
 * - Per-ayah MP3s at `https://raw.githubusercontent.com/{owner}/{repo}/`
 *   `{branch}/{SSSAAA}.mp3` — every entry below probed live (HTTP 206,
 *   audio/mpeg). `SSSAAA` is zero-padded **Warsh** numbering (002286
 *   correctly 404s; 009130 exists).
 * - Mirror: the same GitHub path via jsDelivr
 *   (`https://cdn.jsdelivr.net/gh/{owner}/{repo}@{branch}/{file}`).
 * - Long ayahs (4:44, 20:86, 24:36, 24:42) are split in two sequential
 *   files (`SSSAAA.mp3` + `SSSAAA2.mp3`); the APK parses them with
 *   `(\d{3})(\d{3})(\d?)\.mp3`. Part discovery is data-driven through the
 *   bundled `warsh_timings.json` (a `SSSAAA2` row means "emit part 2") —
 *   no ayah is hardcoded here.
 * - `ahmed_deban` has durations in the APK's `times` table but no
 *   discoverable audio host (absent from the APK strings, both GitHub
 *   orgs, and both R2 buckets) — so it is documented but has no entry;
 *   adding it later is one entry, zero code changes.
 */

/// One reciter's audio configuration. All URL construction flows from
/// these fields; players never hardcode a reciter.
class WarshReciter {
  const WarshReciter({
    required this.id,
    required this.name,
    required this.arName,
    required this.timesKey,
    required this.owner,
    required this.repo,
    required this.branch,
  });

  /// Stable id persisted in settings (also the offline cache folder).
  final String id;
  final String name;
  final String arName;

  /// Suffix of the APK `times` column (`aya_duration_<timesKey>`).
  final String timesKey;

  final String owner;
  final String repo;
  final String branch;

  static const rawBase = 'https://raw.githubusercontent.com';
  static const cdnBase = 'https://cdn.jsdelivr.net/gh';

  String titleFor(String lang) => lang == 'ar' ? arName : name;

  /// `SSSAAA.mp3`, or `SSSAAA2.mp3` for the second half of a split ayah.
  static String fileName(int surah, int ayah, {int part = 1}) {
    final base = '${surah.toString().padLeft(3, '0')}'
        '${ayah.toString().padLeft(3, '0')}';
    return part <= 1 ? '$base.mp3' : '$base$part.mp3';
  }

  /// `SSSAAA` key used by `warsh_timings.json` (with part suffix).
  static String timingKey(int surah, int ayah, {int part = 1}) {
    final base = '${surah.toString().padLeft(3, '0')}'
        '${ayah.toString().padLeft(3, '0')}';
    return part <= 1 ? base : '$base$part';
  }

  String buildUrl(int surah, int ayah, {int part = 1}) =>
      '$rawBase/$owner/$repo/$branch/${fileName(surah, ayah, part: part)}';

  /// Ordered stream candidates: primary (raw.githubusercontent) first,
  /// then the jsDelivr mirror of the same file.
  List<String> buildUrls(int surah, int ayah, {int part = 1}) {
    final file = fileName(surah, ayah, part: part);
    return [
      '$rawBase/$owner/$repo/$branch/$file',
      '$cdnBase/$owner/$repo@$branch/$file',
    ];
  }
}

class WarshReciterCatalog {
  static const List<WarshReciter> all = [
    WarshReciter(
      id: 'yacine',
      name: 'Yassin Al-Jazaery',
      arName: 'ياسين الجزائري',
      timesKey: 'yacine',
      owner: 'brmhmh',
      repo: 'yacineee',
      branch: 'upup',
    ),
    WarshReciter(
      id: 'hosary',
      name: 'Mahmoud Khalil Al-Husary (Warsh)',
      arName: 'محمود خليل الحصري (ورش)',
      timesKey: '7osari_warch',
      owner: 'brmhmh',
      repo: 'alhosary-warsh',
      branch: 'master',
    ),
    WarshReciter(
      id: 'baset',
      name: 'Abdul Basit Abdul Samad (Warsh)',
      arName: 'عبد الباسط عبد الصمد (ورش)',
      timesKey: 'abd_lbaset_warch',
      owner: 'brmhmh',
      repo: 'abd-albasset-warsh',
      branch: 'master',
    ),
    WarshReciter(
      id: 'dosary',
      name: 'Ibrahim Al-Dosary (Warsh)',
      arName: 'إبراهيم الدوسري (ورش)',
      timesKey: 'ibrahim_dosary',
      owner: 'brmhmh',
      repo: 'ibraheem-aldosry',
      branch: 'master',
    ),
    WarshReciter(
      id: 'laayoun',
      name: 'Laayoun El Kouchi (Warsh)',
      arName: 'العيون الكوشي (ورش)',
      timesKey: 'laayoun_lkouchi',
      owner: 'Iden09000',
      repo: 'Laayoun_lkouchi',
      branch: 'master',
    ),
    WarshReciter(
      id: 'gharbi',
      name: 'Mustapha Gharbi (Warsh)',
      arName: 'مصطفى الغربي (ورش)',
      timesKey: 'mustapha_gharbi',
      owner: 'Iden09000',
      repo: 'Mustapha_Gharbi',
      branch: 'main',
    ),
    WarshReciter(
      id: 'omar',
      name: 'Omar Al-Qazabiri (Warsh)',
      arName: 'عمر القزابري (ورش)',
      timesKey: 'omar_l9azabiri',
      owner: 'Iden09000',
      repo: 'Omar_l9azabiri',
      branch: 'master',
    ),
    WarshReciter(
      id: 'taha',
      name: 'Taha Ben Omar (Warsh)',
      arName: 'طه بن عمر (ورش)',
      timesKey: 'taha_ben_omar',
      owner: 'Iden09000',
      repo: 'Taha-Ben-Omar',
      branch: 'master',
    ),
    WarshReciter(
      id: 'saber',
      name: 'Saber Abdelhakam (Warsh)',
      arName: 'صابر عبد الحكم (ورش)',
      timesKey: 'saber_abdalhakam',
      owner: 'brmhmh',
      repo: 'Saber_abdelhakam',
      branch: 'main',
    ),
    WarshReciter(
      id: 'bilal',
      name: 'Bilal Ainaoui (Warsh)',
      arName: 'بلال عيناوي (ورش)',
      timesKey: 'Bilal_Ainaoui',
      owner: 'Iden09000',
      repo: 'Bilal_Ainaoui',
      branch: 'main',
    ),
    WarshReciter(
      id: 'sayed',
      name: 'Mohamed Sayed (Warsh)',
      arName: 'محمد سيد (ورش)',
      timesKey: 'Mohamed_Sayed',
      owner: 'Iden09000',
      repo: 'Mohamed_Sayed',
      branch: 'main',
    ),
  ];

  /// Unknown / legacy ids (e.g. the old Hafs everyayah ids) fall back to
  /// yacine so stored settings keep resolving to Warsh audio.
  static WarshReciter byId(String? id) {
    for (final r in all) {
      if (r.id == id) return r;
    }
    return all.first;
  }
}

/// One playable unit inside a recitation queue: an ayah plus, for the
/// APK-split long ayahs, which half (`part`: 1 or 2). Both parts map to
/// the same ayah for highlighting and page-follow.
class WarshQueueAya {
  const WarshQueueAya(this.surah, this.ayah, {this.part = 1});
  final int surah;
  final int ayah;
  final int part;

  String get ayahKey => '$surah:$ayah';
  String fileName(WarshReciter r) =>
      WarshReciter.fileName(surah, ayah, part: part);
}

/// Expands ordered ayah keys (`'s:a'`, Warsh numbering) into queue items,
/// emitting a second part exactly when the reciter's timings data has a
/// `SSSAAA2` row for the ayah (the APK's split-ayah signal). With
/// `durations == null` (timings asset not loaded) every ayah yields one
/// part — safe degraded mode that only skips second halves.
List<WarshQueueAya> buildWarshQueue({
  required List<String> ayahKeys,
  required Map<String, double>? durations,
}) {
  final out = <WarshQueueAya>[];
  for (final key in ayahKeys) {
    final seg = key.split(':');
    if (seg.length != 2) continue;
    final surah = int.tryParse(seg[0]) ?? 0;
    final ayah = int.tryParse(seg[1]) ?? 0;
    if (surah <= 0 || ayah <= 0) continue;
    out.add(WarshQueueAya(surah, ayah, part: 1));
    if (durations != null &&
        durations.containsKey(WarshReciter.timingKey(surah, ayah, part: 2))) {
      out.add(WarshQueueAya(surah, ayah, part: 2));
    }
  }
  return out;
}

/// Sums the APK per-ayah durations over a queue (null when timings are
/// unavailable). Used for the "total recitation time" display.
Duration? warshQueueTotal({
  required List<WarshQueueAya> queue,
  required Map<String, double>? durations,
}) {
  if (durations == null) return null;
  var seconds = 0.0;
  for (final q in queue) {
    final d = durations[WarshReciter.timingKey(q.surah, q.ayah, part: q.part)];
    if (d == null) return null;
    seconds += d;
  }
  return Duration(milliseconds: (seconds * 1000).round());
}
