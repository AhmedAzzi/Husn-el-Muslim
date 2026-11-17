import 'dart:convert';

import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'models.dart';
import 'mushaf_db_schema.dart';

/// Query layer over one edition's `quran.db` (see `mushaf_db_schema.dart`
/// and `tool/build_mushaf_db.dart`).
///
/// All reader queries are indexed point/range lookups — the full word
/// database is never materialized in memory. Write access exists only
/// for the offline builder ([seedFromDoc]); the app opens its copy
/// read-only.
class MushafDb {
  MushafDb.fromDatabase(this._db);

  final Database _db;

  static Future<MushafDb> openFile(String path,
      {bool readOnly = false, DatabaseFactory? factory}) async {
    final db = await (factory ?? databaseFactory).openDatabase(
      path,
      // NB: no version stamp on read-only opens — sqflite applies it
      // with a `PRAGMA user_version` write, which a read-only database
      // rejects. Bundled copies carry the version in the filename.
      options: OpenDatabaseOptions(
        version: readOnly ? null : kMushafDbVersion,
        readOnly: readOnly,
      ),
    );
    return MushafDb.fromDatabase(db);
  }

  Future<void> close() => _db.close();

  /// Builds every table from a v2 worddb JSON document. Used by the
  /// offline builder tool and by tests seeding the small fixture.
  Future<void> seedFromDoc(
    Map<String, dynamic> doc, {
    required String edition,
    required String Function(String) normalize,
  }) async {
    for (final ddl in kMushafDbSchema) {
      await _db.execute(ddl);
    }
    await _db.transaction((txn) async {
      final meta = doc['meta'];
      await txn.insert('meta', {
        'key': 'format',
        'value': meta is Map ? '${meta['format']}' : 'quran-edition-worddb',
      });
      await txn.insert('meta', {'key': 'edition', 'value': edition});
      final surahs = doc['surahs'];
      if (surahs is Map) {
        for (final e in surahs.entries) {
          await txn.insert('surahs', {'id': '${e.key}', 'name': '${e.value}'});
        }
      }
      var batch = txn.batch();
      var pending = 0;
      Future<void> flush() async {
        if (pending == 0) return;
        await batch.commit(noResult: true);
        batch = txn.batch();
        pending = 0;
      }

      final ayahs = doc['ayahs'];
      if (ayahs is Map) {
        for (final e in ayahs.entries) {
          if (e.value is! Map) continue;
          final key = '${e.key}';
          final j = (e.value as Map).cast<String, dynamic>();
          batch.insert('ayahs', encodeAyahRow(key, j));
          final sk = j['std_keys'];
          if (sk is List) {
            for (final s in sk) {
              batch.insert('ayah_std',
                  {'std_key': '$s', 'ayah_key': key});
            }
          }
          if (++pending >= 500) await flush();
        }
      }
      for (final section in ['words', 'ornaments']) {
        final map = doc[section];
        if (map is! Map) continue;
        final orn = section == 'ornaments';
        for (final e in map.entries) {
          if (e.value is! Map) continue;
          final j = (e.value as Map).cast<String, dynamic>();
          batch.insert(
            'words',
            encodeWordRow(
              '${e.key}',
              j,
              normalize((j['text'] ?? '') as String),
              isOrnament: orn,
            ),
          );
          if (++pending >= 500) await flush();
        }
      }
      final stdPages = doc['std_pages'];
      if (stdPages is Map) {
        for (final e in stdPages.entries) {
          if (e.value is! num) continue;
          batch.insert('std_pages',
              {'std_key': '${e.key}', 'page': (e.value as num).toInt()});
          if (++pending >= 500) await flush();
        }
      }
      final insights = doc['page_insights'];
      if (insights is Map) {
        for (final e in insights.entries) {
          if (e.value is! List) continue;
          batch.insert('page_insights', {
            'page': '${e.key}',
            'bullets_json':
                jsonEncode((e.value as List).map((b) => '$b').toList()),
          });
          if (++pending >= 500) await flush();
        }
      }
      final detail = doc['surah_detail'];
      if (detail is Map) {
        for (final e in detail.entries) {
          if (e.value is! Map) continue;
          batch.insert('surah_detail',
              {'surah': '${e.key}', 'json': jsonEncode(e.value)});
          if (++pending >= 500) await flush();
        }
      }
      await flush();
    });
  }

  static const _wordOrder = 'surah ASC, ayah_app ASC, pos ASC';

  Future<List<String>> pages() async {
    final rows = await _db.query(
      'ayahs',
      columns: ['DISTINCT page AS page'],
      where: 'page IS NOT NULL',
      orderBy: 'page ASC',
    );
    return [for (final r in rows) r['page'] as String];
  }

  Future<List<String>> ayahsOfPage(String page) async {
    final rows = await _db.query(
      'ayahs',
      columns: ['key'],
      where: 'page = ?',
      whereArgs: [page],
      orderBy: 'surah ASC, ayah_app ASC',
    );
    return [for (final r in rows) r['key'] as String];
  }

  Future<String> ayahText(String ayahKey) async {
    final rows = await _db.query(
      'ayahs',
      columns: ['words_text'],
      where: 'key = ?',
      whereArgs: [ayahKey],
      limit: 1,
    );
    if (rows.isEmpty) return '';
    return rows.first['words_text'] as String? ?? '';
  }

  Future<AyahEntry?> ayahRow(String ayahKey) async {
    final rows = await _db.query(
      'ayahs',
      where: 'key = ?',
      whereArgs: [ayahKey],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return AyahEntry.fromDbRow(rows.first);
  }

  Future<List<WordEntry>> wordsOfAyah(String ayahKey) async {
    final rows = await _db.query(
      'words',
      where: 'ayah_key = ? AND is_ornament = 0',
      whereArgs: [ayahKey],
      orderBy: 'pos ASC',
    );
    return [for (final r in rows) WordEntry.fromDbRow(r)];
  }

  /// One batched window read: every non-ornament word shell on [page] in
  /// reading order, WITHOUT the heavy `payload_json` column (meanings,
  /// sarf, irab decode only when a detail sheet opens via [wordRow]).
  /// A page holds ~150 words; one narrow query replaces ~10 per-ayah
  /// full-row queries plus ~500 KB of JSON decoding per page turn.
  Future<List<WordEntry>> wordShellsOfPage(String page) async {
    final rows = await _db.query(
      'words',
      columns: [
        'key',
        'ayah_key',
        'surah',
        'ayah_app',
        'pos',
        'text',
        'norm_text',
        'root',
        'page',
        'std_refs',
      ],
      where: 'page = ? AND is_ornament = 0',
      whereArgs: [page],
      orderBy: 'surah ASC, ayah_app ASC, pos ASC',
    );
    return [for (final r in rows) WordEntry.fromDbShellRow(r)];
  }

  /// One batched window read: every full ayah row on [page] (tafsirs and
  /// extras included — a page holds ~10 ayahs, so the JSON stays small).
  /// Ayah-level views (tafsir tab, page translation) work the moment the
  /// page is windowed; only word payloads stay lazy.
  Future<List<AyahEntry>> ayahRowsOfPage(String page) async {
    final rows = await _db.query(
      'ayahs',
      where: 'page = ?',
      whereArgs: [page],
      orderBy: 'surah ASC, ayah_app ASC',
    );
    return [for (final r in rows) AyahEntry.fromDbRow(r)];
  }

  /// Word keys of one ayah in reading order (narrow: no payload decode).
  /// Feeds arrow-walk neighbor lookups without windowing whole pages.
  Future<List<String>> wordKeysOfAyah(String ayahKey) async {
    final rows = await _db.query(
      'words',
      columns: ['key'],
      where: 'ayah_key = ? AND is_ornament = 0',
      whereArgs: [ayahKey],
      orderBy: 'pos ASC',
    );
    return [for (final r in rows) r['key'] as String];
  }

  /// Edition page holding one word (point lookup for arrow-walk targets
  /// and concordance rows — never a full-table scan).
  Future<String?> wordPageOf(String key) async {
    final rows = await _db.query(
      'words',
      columns: ['page'],
      where: 'key = ? AND is_ornament = 0',
      whereArgs: [key],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final p = rows.first['page'];
    return p is String && p.isNotEmpty ? p : null;
  }

  /// Edition pages for many words at once (concordance tiles resolve
  /// their page without the old 80k-row `wordPagesAll` eager map).
  Future<Map<String, String>> wordPagesOf(Iterable<String> keys) async {
    final list = keys.toList();
    if (list.isEmpty) return const {};
    final out = <String, String>{};
    // Chunked `IN` queries: one round trip per ~500 keys.
    for (var i = 0; i < list.length; i += 500) {
      final chunk = list.skip(i).take(500).toList();
      final marks = List.filled(chunk.length, '?').join(',');
      final rows = await _db.query(
        'words',
        columns: ['key', 'page'],
        where: 'key IN ($marks) AND is_ornament = 0',
        whereArgs: chunk,
      );
      for (final r in rows) {
        final p = r['page'];
        if (p is String && p.isNotEmpty) out['${r['key']}'] = p;
      }
    }
    return out;
  }

  Future<WordEntry?> wordRow(String key) async {
    final rows = await _db.query(
      'words',
      where: 'key = ? AND is_ornament = 0',
      whereArgs: [key],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return WordEntry.fromDbRow(rows.first);
  }

  Future<List<String>> ayahKeysForStd(String stdKey) async {
    final rows = await _db.rawQuery(
      '''
      SELECT s.ayah_key AS ayah_key FROM ayah_std s
      JOIN ayahs a ON a.key = s.ayah_key
      WHERE s.std_key = ? ORDER BY a.surah ASC, a.ayah_app ASC
      ''',
      [stdKey],
    );
    return [for (final r in rows) r['ayah_key'] as String];
  }

  Future<List<String>> wordsWithRoot(String root) async {
    if (root.isEmpty) return const [];
    final rows = await _db.query(
      'words',
      columns: ['key'],
      where: 'root = ? AND is_ornament = 0',
      whereArgs: [root],
      orderBy: _wordOrder,
    );
    return [for (final r in rows) r['key'] as String];
  }

  Future<List<String>> wordsWithNorm(String norm) async {
    if (norm.isEmpty) return const [];
    final rows = await _db.query(
      'words',
      columns: ['key'],
      where: 'norm_text = ? AND is_ornament = 0',
      whereArgs: [norm],
      orderBy: _wordOrder,
    );
    return [for (final r in rows) r['key'] as String];
  }

  Future<List<String>> orderedWordKeys() async {
    final rows = await _db.query(
      'words',
      columns: ['key'],
      where: 'is_ornament = 0',
      orderBy: _wordOrder,
    );
    return [for (final r in rows) r['key'] as String];
  }

  Future<String> surahName(String surah) async {
    final rows = await _db.query(
      'surahs',
      columns: ['name'],
      where: 'id = ?',
      whereArgs: [surah],
      limit: 1,
    );
    if (rows.isEmpty) return 'سورة $surah';
    return rows.first['name'] as String? ?? 'سورة $surah';
  }

  /// Compact global maps for the paged store's eager open.
  Future<Map<String, String>> surahsMap() async {
    final rows =
        await _db.query('surahs', columns: ['id', 'name']);
    return {for (final r in rows) '${r['id']}': '${r['name']}'};
  }

  Future<Map<String, int>> stdPagesAll() async {
    final rows =
        await _db.query('std_pages', columns: ['std_key', 'page']);
    return {
      for (final r in rows)
        '${r['std_key']}': (r['page'] as num).toInt(),
    };
  }

  Future<Map<String, List<String>>> insightsAll() async {    final rows = await _db.query(
        'page_insights', columns: ['page', 'bullets_json']);
    return {
      for (final r in rows)
        '${r['page']}':
            ((jsonDecode(r['bullets_json'] as String) as List)
                .map((e) => '$e')
                .toList()),
    };
  }

  Future<Map<String, SurahDetail>> surahDetailAll() async {
    final rows =
        await _db.query('surah_detail', columns: ['surah', 'json']);
    return {
      for (final r in rows)
        '${r['surah']}': SurahDetail.fromJson(
            (jsonDecode(r['json'] as String) as Map)
                .cast<String, dynamic>()),
    };
  }

  Future<Map<String, List<String>>> stdIndexAll() async {
    final rows = await _db.rawQuery(
      '''
      SELECT s.std_key AS std_key, s.ayah_key AS ayah_key,
             a.surah AS surah, a.ayah_app AS ayah_app
      FROM ayah_std s JOIN ayahs a ON a.key = s.ayah_key
      ORDER BY s.std_key ASC, a.surah ASC, a.ayah_app ASC
      ''',
    );
    final out = <String, List<String>>{};
    for (final r in rows) {
      out.putIfAbsent('${r['std_key']}', () => []).add('${r['ayah_key']}');
    }
    return out;
  }

  Future<Map<String, String>> ayahTextsAll() async {
    final rows =
        await _db.query('ayahs', columns: ['key', 'words_text']);
    return {
      for (final r in rows)
        '${r['key']}': (r['words_text'] as String? ?? ''),
    };
  }

  Future<Map<String, List<String>>> pageAyahsAll() async {
    final rows = await _db.query(
      'ayahs',
      columns: ['key', 'page', 'surah', 'ayah_app'],
      where: 'page IS NOT NULL',
      orderBy: 'page ASC, surah ASC, ayah_app ASC',
    );
    final out = <String, List<String>>{};
    for (final r in rows) {
      out.putIfAbsent('${r['page']}', () => []).add('${r['key']}');
    }
    return out;
  }

  Future<Map<String, List<String>>> wordKeysByAyahAll() async {
    final rows = await _db.query(
      'words',
      columns: ['key', 'ayah_key', 'pos'],
      where: 'is_ornament = 0',
      orderBy: 'ayah_key ASC, pos ASC',
    );
    final out = <String, List<String>>{};
    for (final r in rows) {
      out.putIfAbsent('${r['ayah_key']}', () => []).add('${r['key']}');
    }
    return out;
  }

  Future<Map<String, String>> wordPagesAll() async {
    final rows = await _db.query(
      'words',
      columns: ['key', 'page'],
      where: 'is_ornament = 0 AND page IS NOT NULL',
    );
    return {for (final r in rows) '${r['key']}': '${r['page']}'};
  }

  Future<int> ayahCountOfSurah(int surah) async {
    final rows = await _db.rawQuery(
      'SELECT COUNT(*) AS n FROM ayahs WHERE surah = ?',
      [surah],
    );
    return (rows.first['n'] as num?)?.toInt() ?? 0;
  }

  Future<String?> firstPageOfSurah(int surah) async {
    final rows = await _db.rawQuery(
      'SELECT MIN(page) AS p FROM ayahs WHERE surah = ?',
      [surah],
    );
    return rows.first['p'] as String?;
  }

  Future<int?> stdPageOf(String stdKey) async {
    final rows = await _db.query(
      'std_pages',
      columns: ['page'],
      where: 'std_key = ?',
      whereArgs: [stdKey],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return (rows.first['page'] as num?)?.toInt();
  }

  Future<List<String>> insightsForPage(String page) async {
    final rows = await _db.query(
      'page_insights',
      columns: ['bullets_json'],
      where: 'page = ?',
      whereArgs: [page],
      limit: 1,
    );
    if (rows.isEmpty) return const [];
    final raw = rows.first['bullets_json'];
    if (raw is! String) return const [];
    return (jsonDecode(raw) as List).map((e) => '$e').toList();
  }

  Future<Map<String, dynamic>?> surahDetail(String surah) async {
    final rows = await _db.query(
      'surah_detail',
      columns: ['json'],
      where: 'surah = ?',
      whereArgs: [surah],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final raw = rows.first['json'];
    if (raw is! String) return null;
    return (jsonDecode(raw) as Map).cast<String, dynamic>();
  }

  Future<int> countWords() async {
    final rows = await _db.rawQuery(
      'SELECT COUNT(*) AS n FROM words WHERE is_ornament = 0',
    );
    return (rows.first['n'] as num?)?.toInt() ?? 0;
  }
}
