// Offline word-database models (format quran-edition-worddb v2).
// Every shared field is nullable: unmatched/edition-only words carry
// nulls instead of fabricated meanings.

import 'dart:convert';

String? _s(Map<String, dynamic> m, String k) => m[k] as String?;
int? _i(Map<String, dynamic> m, String k) {
  final v = m[k];
  if (v is num) return v.toInt();
  return null;
}

double _d(Map<String, dynamic> m, String k) {
  final v = m[k];
  if (v is num) return v.toDouble();
  return 0.0;
}

Map<String, String> _ss(Map<String, dynamic> m, String k) {
  final v = m[k];
  if (v is Map) return v.map((a, b) => MapEntry('$a', '$b'));
  return {};
}

class WordAlign {
  final String status;
  final double confidence;
  final String method;
  const WordAlign(
      {required this.status, required this.confidence, required this.method});
  factory WordAlign.fromJson(Map<String, dynamic> j) => WordAlign(
        status: (j['status'] ?? 'unmatched') as String,
        confidence: _d(j, 'confidence'),
        method: (j['method'] ?? 'none') as String,
      );
}

class WordEntry {
  final String key;
  final int surah;
  final int ayahApp;
  final int wordPos;
  final String text;
  final List<String> stdRefs;
  final String? stdText;
  final String? meaningEn;
  final String? transliteration;
  final String? audioUrl;
  final String? root;
  final String? meaningAr;
  final String? sarf;
  final String? irab;
  final String? rasm;
  final String? qeraat;
  final int? occCount;
  final int? occSurahs;
  final int? occAyahs;
  final String? page;
  final String ayahKey;
  final WordAlign align;

  const WordEntry({
    required this.key,
    required this.surah,
    required this.ayahApp,
    required this.wordPos,
    required this.text,
    required this.stdRefs,
    required this.ayahKey,
    required this.align,
    this.stdText,
    this.meaningEn,
    this.transliteration,
    this.audioUrl,
    this.root,
    this.meaningAr,
    this.sarf,
    this.irab,
    this.rasm,
    this.qeraat,
    this.occCount,
    this.occSurahs,
    this.occAyahs,
    this.page,
  });

  factory WordEntry.fromJson(String key, Map<String, dynamic> j) {
    final refs = j['std_refs'];
    return WordEntry(
      key: key,
      surah: _i(j, 'surah') ?? 0,
      ayahApp: _i(j, 'ayah_app') ?? 0,
      wordPos: _i(j, 'word_pos') ?? 0,
      text: (j['text'] ?? '') as String,
      stdRefs: refs is List ? refs.map((e) => '$e').toList() : const [],
      ayahKey: (j['ayah_key'] ?? '') as String,
      align: WordAlign.fromJson(
          (j['align'] as Map?)?.cast<String, dynamic>() ?? {}),
      stdText: _s(j, 'std_text'),
      meaningEn: _s(j, 'meaning_en'),
      transliteration: _s(j, 'transliteration'),
      audioUrl: _s(j, 'audio_url'),
      root: _s(j, 'root'),
      meaningAr: _s(j, 'meaning_ar'),
      sarf: _s(j, 'sarf'),
      irab: _s(j, 'irab'),
      rasm: _s(j, 'rasm'),
      qeraat: _s(j, 'qeraat'),
      occCount: _i(j, 'occ_count'),
      occSurahs: _i(j, 'occ_surahs'),
      occAyahs: _i(j, 'occ_ayahs'),
      page: _s(j, 'page'),
    );
  }

  /// Rebuilds a word from a `words` table row (see `mushaf_db_schema.dart`):
  /// promoted query columns come from the row, the rest from
  /// `payload_json`. Round-trips [WordEntry.fromJson] through
  /// [encodeWordRow] losslessly for every model field.
  factory WordEntry.fromDbRow(Map<String, Object?> r) {
    final payload =
        (jsonDecode(r['payload_json'] as String? ?? '{}') as Map)
            .cast<String, dynamic>();
    String? ps(String k) => payload[k] as String?;
    int? pi(String k) {
      final v = payload[k];
      return v is num ? v.toInt() : null;
    }

    final refs = r['std_refs'];
    final alignMap = payload['align'];
    return WordEntry(
      key: r['key'] as String? ?? '',
      surah: (r['surah'] as num?)?.toInt() ?? 0,
      ayahApp: (r['ayah_app'] as num?)?.toInt() ?? 0,
      wordPos: (r['pos'] as num?)?.toInt() ?? 0,
      text: r['text'] as String? ?? '',
      stdRefs: refs is String
          ? (jsonDecode(refs) as List).map((e) => '$e').toList()
          : const [],
      ayahKey: r['ayah_key'] as String? ?? '',
      align: alignMap is Map
          ? WordAlign.fromJson(alignMap.cast<String, dynamic>())
          : const WordAlign(
              status: 'unmatched', confidence: 0, method: 'none'),
      stdText: ps('std_text'),
      meaningEn: ps('meaning_en'),
      transliteration: ps('transliteration'),
      audioUrl: ps('audio_url'),
      root: r['root'] as String?,
      meaningAr: ps('meaning_ar'),
      sarf: ps('sarf'),
      irab: ps('irab'),
      rasm: ps('rasm'),
      qeraat: ps('qeraat'),
      occCount: pi('occ_count'),
      occSurahs: pi('occ_surahs'),
      occAyahs: pi('occ_ayahs'),
      page: r['page'] as String?,
    );
  }

  /// Rebuilds a word shell from a narrow `words` table row (no
  /// `payload_json`): everything the reader needs before a detail sheet
  /// opens (text, root, position, page). Detail fields stay null until
  /// [fromDbRow] replaces the shell.
  factory WordEntry.fromDbShellRow(Map<String, Object?> r) {
    final refs = r['std_refs'];
    return WordEntry(
      key: r['key'] as String? ?? '',
      surah: (r['surah'] as num?)?.toInt() ?? 0,
      ayahApp: (r['ayah_app'] as num?)?.toInt() ?? 0,
      wordPos: (r['pos'] as num?)?.toInt() ?? 0,
      text: r['text'] as String? ?? '',
      stdRefs: refs is String
          ? (jsonDecode(refs) as List).map((e) => '$e').toList()
          : const [],
      ayahKey: r['ayah_key'] as String? ?? '',
      align:
          const WordAlign(status: 'unmatched', confidence: 0, method: 'none'),
      root: r['root'] as String?,
      page: r['page'] as String?,
    );
  }
}

class AyahEntry {
  final String key;
  final int surah;
  final int ayahApp;
  final List<String> stdKeys;
  final bool editionOnly;
  final Map<String, Map<String, String>> extras;
  final String? surahName;
  final String? page;
  final int wordCount;
  final List<String> words;
  final Map<String, Map<String, String>> tafsirs;

  const AyahEntry({
    required this.key,
    required this.surah,
    required this.ayahApp,
    required this.stdKeys,
    required this.editionOnly,
    required this.extras,
    required this.wordCount,
    required this.words,
    required this.tafsirs,
    this.surahName,
    this.page,
  });

  static Map<String, Map<String, String>> _nested(
      Map<String, dynamic> j, String k) {
    final v = j[k];
    if (v is! Map) return {};
    final out = <String, Map<String, String>>{};
    v.forEach((a, b) {
      if (b is Map) out['$a'] = b.map((c, d) => MapEntry('$c', '$d'));
    });
    return out;
  }

  factory AyahEntry.fromJson(String key, Map<String, dynamic> j) {
    final sk = j['std_keys'];
    final w = j['words'];
    return AyahEntry(
      key: key,
      surah: _i(j, 'surah') ?? 0,
      ayahApp: _i(j, 'ayah_app') ?? 0,
      stdKeys: sk is List ? sk.map((e) => '$e').toList() : const [],
      editionOnly: (j['edition_only'] ?? false) as bool,
      extras: _nested(j, 'extras'),
      wordCount: _i(j, 'word_count') ?? 0,
      words: w is List ? w.map((e) => '$e').toList() : const [],
      tafsirs: _nested(j, 'tafsirs'),
      surahName: _s(j, 'surah_name'),
      page: _s(j, 'page'),
    );
  }

  static Map<String, Map<String, String>> _nestedJson(Object? raw) {
    if (raw is! String || raw.isEmpty) return {};
    final v = jsonDecode(raw);
    if (v is! Map) return {};
    final out = <String, Map<String, String>>{};
    v.forEach((a, b) {
      if (b is Map) out['$a'] = b.map((c, d) => MapEntry('$c', '$d'));
    });
    return out;
  }

  /// Rebuilds an ayah from an `ayahs` table row (see
  /// `mushaf_db_schema.dart`). Display words round-trip through the
  /// space-joined `words_text` column.
  factory AyahEntry.fromDbRow(Map<String, Object?> r) {
    final texts = r['words_text'] as String? ?? '';
    final stdKeys = r['std_keys'];
    return AyahEntry(
      key: r['key'] as String? ?? '',
      surah: (r['surah'] as num?)?.toInt() ?? 0,
      ayahApp: (r['ayah_app'] as num?)?.toInt() ?? 0,
      stdKeys: stdKeys is String
          ? (jsonDecode(stdKeys) as List).map((e) => '$e').toList()
          : const [],
      editionOnly: (r['edition_only'] as num?)?.toInt() == 1,
      extras: _nestedJson(r['extras_json']),
      wordCount: (r['word_count'] as num?)?.toInt() ?? 0,
      words: texts.isEmpty
          ? const []
          : texts.split(' ').where((w) => w.isNotEmpty).toList(),
      tafsirs: _nestedJson(r['tafsirs_json']),
      surahName: r['surah_name'] as String?,
      page: r['page'] as String?,
    );
  }
}

class SurahDetail {
  final String? namesInfo;
  final String? nuzoolInfo;
  final String? fadael;
  final String? ayahCount0;
  final String? ayahCount1;
  final String? goals;
  final Map<String, dynamic> stats;
  const SurahDetail({
    this.namesInfo,
    this.nuzoolInfo,
    this.fadael,
    this.ayahCount0,
    this.ayahCount1,
    this.goals,
    this.stats = const {},
  });
  factory SurahDetail.fromJson(Map<String, dynamic> j) => SurahDetail(
        namesInfo: _s(j, 'names_info'),
        nuzoolInfo: _s(j, 'nuzool_info'),
        fadael: _s(j, 'fadael'),
        ayahCount0: _s(j, 'ayah_count_0'),
        ayahCount1: _s(j, 'ayah_count_1'),
        goals: _s(j, 'goals'),
        stats: (j['stats'] as Map?)?.cast<String, dynamic>() ?? const {},
      );
}

// Tap box from build_page_boxes.py (fractions of image size, top-left).
class BoxEntry {
  final String key;
  final double x;
  final double y;
  final double w;
  final double h;
  final bool flagged;
  const BoxEntry({
    required this.key,
    required this.x,
    required this.y,
    required this.w,
    required this.h,
    required this.flagged,
  });
  factory BoxEntry.fromJson(Map<String, dynamic> j) => BoxEntry(
        key: (j['key'] ?? '') as String,
        x: (j['x'] as num?)?.toDouble() ?? 0,
        y: (j['y'] as num?)?.toDouble() ?? 0,
        w: (j['w'] as num?)?.toDouble() ?? 0,
        h: (j['h'] as num?)?.toDouble() ?? 0,
        flagged: (j['flagged'] ?? false) as bool,
      );
}

class PageBoxes {
  final String image;
  final double w;
  final double h;
  final String qa;
  final List<BoxEntry> boxes;
  const PageBoxes({
    required this.image,
    required this.w,
    required this.h,
    required this.qa,
    required this.boxes,
  });
  factory PageBoxes.fromJson(Map<String, dynamic> j) {
    final b = j['boxes'];
    return PageBoxes(
      image: (j['image'] ?? '') as String,
      w: (j['w'] as num?)?.toDouble() ?? 1,
      h: (j['h'] as num?)?.toDouble() ?? 1,
      qa: (j['qa'] ?? 'review') as String,
      boxes: b is List
          ? b
              .whereType<Map>()
              .map((e) => BoxEntry.fromJson(e.cast<String, dynamic>()))
              .toList()
          : const [],
    );
  }
}

class QuranDb {
  final Map<String, String> surahs;
  final Map<String, AyahEntry> ayahs;
  final Map<String, WordEntry> words;

  /// Non-word liturgical marks (Rub al-Hizb ۞, ...), same key scheme as
  /// words but outside the word index: positional consumers iterate
  /// [words] only, so taps/meanings can never shift after an ornament.
  final Map<String, WordEntry> ornaments;
  final Map<String, SurahDetail> surahDetail;
  final Map<String, List<String>> pageInsights;
  final Map<String, int> stdPages;

  const QuranDb({
    required this.surahs,
    required this.ayahs,
    required this.words,
    this.ornaments = const {},
    required this.surahDetail,
    required this.pageInsights,
    required this.stdPages,
  });

  factory QuranDb.fromJson(Map<String, dynamic> j) {
    Map<String, T> parseSection<T>(
        String k, T Function(String, Map<String, dynamic>) f) {
      final v = j[k];
      if (v is! Map) return {};
      final out = <String, T>{};
      v.forEach((a, b) {
        if (b is Map) out['$a'] = f('$a', b.cast<String, dynamic>());
      });
      return out;
    }

    final pi = <String, List<String>>{};
    final piv = j['page_insights'];
    if (piv is Map) {
      piv.forEach((a, b) {
        if (b is List) pi['$a'] = b.map((e) => '$e').toList();
      });
    }
    final sp = <String, int>{};
    final spv = j['std_pages'];
    if (spv is Map) {
      spv.forEach((a, b) {
        if (b is num) sp['$a'] = b.toInt();
      });
    }
    return QuranDb(
      surahs: _ss(j, 'surahs'),
      ayahs: parseSection('ayahs', AyahEntry.fromJson),
      words: parseSection('words', WordEntry.fromJson),
      ornaments: parseSection('ornaments', WordEntry.fromJson),
      surahDetail: parseSection('surah_detail',
          (k, v) => SurahDetail.fromJson(v)),
      pageInsights: pi,
      stdPages: sp,
    );
  }
}

