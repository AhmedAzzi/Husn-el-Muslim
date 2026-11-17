import 'dart:convert';

/// SQLite storage for mushaf word databases (all editions).
///
/// The 200+ MB `quran_db.json` can never be parsed on-device again:
/// `tool/build_mushaf_db.dart` converts it once per edition into
/// `quran.db` with this schema, and the app queries pages/ayahs/words
/// lazily through [MushafDb]. Row codecs here are shared by the builder
/// and the DAO/tests so on-disk rows stay identical to the JSON source.
///
/// Column split: fields the reader queries by (`key`, `surah`,
/// `ayah_app`, `pos`, `text`, `norm_text`, `root`, `page`, `ayah_key`)
/// are real columns with indexes; everything else rides in
/// `payload_json` / `tafsirs_json` / `extras_json`.
const int kMushafDbVersion = 1;

const List<String> kMushafDbSchema = [
  'CREATE TABLE meta(key TEXT PRIMARY KEY, value TEXT)',
  'CREATE TABLE surahs(id TEXT PRIMARY KEY, name TEXT NOT NULL)',
  '''
  CREATE TABLE ayahs(
    key TEXT PRIMARY KEY,
    surah INTEGER NOT NULL,
    ayah_app INTEGER NOT NULL,
    page TEXT,
    std_keys TEXT NOT NULL DEFAULT '[]',
    words_text TEXT NOT NULL DEFAULT '',
    word_count INTEGER NOT NULL DEFAULT 0,
    surah_name TEXT,
    edition_only INTEGER NOT NULL DEFAULT 0,
    tafsirs_json TEXT NOT NULL DEFAULT '{}',
    extras_json TEXT NOT NULL DEFAULT '{}'
  )
  ''',
  '''
  CREATE TABLE words(
    key TEXT PRIMARY KEY,
    ayah_key TEXT NOT NULL,
    surah INTEGER NOT NULL,
    ayah_app INTEGER NOT NULL,
    pos INTEGER NOT NULL,
    text TEXT NOT NULL,
    norm_text TEXT NOT NULL DEFAULT '',
    root TEXT,
    page TEXT,
    std_refs TEXT NOT NULL DEFAULT '[]',
    is_ornament INTEGER NOT NULL DEFAULT 0,
    payload_json TEXT NOT NULL DEFAULT '{}'
  )
  ''',
  '''
  CREATE TABLE ayah_std(
    std_key TEXT NOT NULL,
    ayah_key TEXT NOT NULL,
    PRIMARY KEY (std_key, ayah_key)
  )
  ''',
  'CREATE TABLE std_pages(std_key TEXT PRIMARY KEY, page INTEGER NOT NULL)',
  'CREATE TABLE page_insights(page TEXT PRIMARY KEY, bullets_json TEXT NOT NULL DEFAULT \'[]\')',
  'CREATE TABLE surah_detail(surah TEXT PRIMARY KEY, json TEXT NOT NULL DEFAULT \'{}\')',
  'CREATE INDEX idx_words_ayah ON words(ayah_key)',
  'CREATE INDEX idx_words_page ON words(page)',
  'CREATE INDEX idx_words_root ON words(root)',
  'CREATE INDEX idx_words_norm ON words(norm_text)',
  'CREATE INDEX idx_ayahs_page ON ayahs(page)',
  'CREATE INDEX idx_ayahs_surah ON ayahs(surah)',
  'CREATE INDEX idx_ayah_std_key ON ayah_std(std_key)',
];

int _asInt(Object? v) => v is num ? v.toInt() : 0;

String? _asString(Object? v) =>
    v is String && v.isNotEmpty ? v : null;

/// Word-database row. [normText] is precomputed by the caller with
/// [normalizeAr] (repository.dart) so the builder pays it once.
Map<String, Object?> encodeWordRow(
  String key,
  Map<String, dynamic> j,
  String normText, {
  bool isOrnament = false,
}) {
  const promoted = {
    'key',
    'edition',
    'surah',
    'ayah_app',
    'word_pos',
    'text',
    'root',
    'page',
    'ayah_key',
    'std_refs',
  };
  final refs = j['std_refs'];
  final payload = <String, dynamic>{};
  j.forEach((k, v) {
    if (!promoted.contains(k)) payload[k] = v;
  });
  return {
    'key': key,
    'ayah_key': (j['ayah_key'] ?? '') as String,
    'surah': _asInt(j['surah']),
    'ayah_app': _asInt(j['ayah_app']),
    'pos': _asInt(j['word_pos']),
    'text': (j['text'] ?? '') as String,
    'norm_text': normText,
    'root': _asString(j['root']),
    'page': _asString(j['page']),
    'std_refs': jsonEncode(
      refs is List ? refs.map((e) => '$e').toList() : const [],
    ),
    'is_ornament': isOrnament ? 1 : 0,
    'payload_json': jsonEncode(payload),
  };
}

/// Encodes a whole `words`/`ornaments` JSON section (null-safe: sample
/// fixtures omit ornaments).
List<Map<String, Object?>> encodeWordsSection(
  Map<dynamic, dynamic>? section,
  String Function(String) normalize, {
  bool isOrnament = false,
}) {
  if (section == null) return const [];
  final out = <Map<String, Object?>>[];
  section.forEach((k, v) {
    if (v is Map) {
      final j = v.cast<String, dynamic>();
      out.add(encodeWordRow(
        '$k',
        j,
        normalize((j['text'] ?? '') as String),
        isOrnament: isOrnament,
      ));
    }
  });
  return out;
}

Map<String, Object?> encodeAyahRow(String key, Map<String, dynamic> j) {
  final sk = j['std_keys'];
  final w = j['words'];
  final words = w is List ? w.map((e) => '$e').toList() : const <String>[];
  return {
    'key': key,
    'surah': _asInt(j['surah']),
    'ayah_app': _asInt(j['ayah_app']),
    'page': _asString(j['page']),
    'std_keys': jsonEncode(
      sk is List ? sk.map((e) => '$e').toList() : const [],
    ),
    'words_text': words.join(' '),
    'word_count': _asInt(j['word_count']),
    'surah_name': _asString(j['surah_name']),
    'edition_only': (j['edition_only'] ?? false) == true ? 1 : 0,
    'tafsirs_json': jsonEncode(j['tafsirs'] ?? {}),
    'extras_json': jsonEncode(j['extras'] ?? {}),
  };
}

/// Standard-numbering bridge rows for one edition ayah.
List<Map<String, Object?>> ayahStdRows(String ayahKey, List<String> stdKeys) =>
  [
    for (final s in stdKeys) {'std_key': s, 'ayah_key': ayahKey},
  ];
