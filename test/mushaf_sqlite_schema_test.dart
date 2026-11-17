import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:small_husn_muslim/features/mushaf/data/mushaf_db_schema.dart';
import 'package:small_husn_muslim/features/mushaf/data/repository.dart';

// Slice 1: SQLite row codecs are pure functions over the v2 worddb JSON
// maps (no database needed). The builder tool and the DAO share them,
// so the on-disk rows stay byte-identical to the JSON source.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Map<String, dynamic> doc;
  late Map<String, dynamic> words;
  late Map<String, dynamic> ayahs;

  setUpAll(() async {
    doc = jsonDecode(
      await File('test/fixtures/sample_db.json').readAsString(),
    ) as Map<String, dynamic>;
    words = (doc['words'] as Map).cast<String, dynamic>();
    ayahs = (doc['ayahs'] as Map).cast<String, dynamic>();
  });

  test('schema version and tables', () {
    expect(kMushafDbVersion, 1);
    final ddl = kMushafDbSchema.join('\n');
    for (final t in [
      'CREATE TABLE meta',
      'CREATE TABLE surahs',
      'CREATE TABLE ayahs',
      'CREATE TABLE words',
      'CREATE TABLE ayah_std',
      'CREATE TABLE std_pages',
      'CREATE TABLE page_insights',
      'CREATE TABLE surah_detail',
    ]) {
      expect(ddl, contains(t));
    }
    expect(ddl, contains('idx_words_ayah'));
    expect(ddl, contains('idx_words_root'));
    expect(ddl, contains('idx_ayahs_page'));
  });

  test('word row keeps query columns out of the payload', () {
    final j = words['1:1:1'] as Map<String, dynamic>;
    final row = encodeWordRow('1:1:1', j, normalizeAr(j['text'] as String));
    expect(row['key'], '1:1:1');
    expect(row['surah'], 1);
    expect(row['ayah_app'], 1);
    expect(row['pos'], 1);
    expect(row['text'], 'اِ۬لْحَمْدُ');
    expect(row['norm_text'], isNot(contains('ْ')));
    expect(row['root'], 'حمد');
    expect(row['page'], '001');
    expect(row['ayah_key'], '1:1');
    expect(row['is_ornament'], 0);
    expect(jsonDecode(row['std_refs'] as String), ['1:2:1']);
    final payload =
        jsonDecode(row['payload_json'] as String) as Map<String, dynamic>;
    expect(payload['meaning_en'], 'All praises and thanks');
    expect(payload['sarf'], isNotEmpty);
    // Promoted columns must not duplicate inside the payload.
    for (final k in [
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
    ]) {
      expect(payload.containsKey(k), isFalse, reason: k);
    }
  });

  test('ayah row joins display text and keeps prose as JSON', () {
    final j = ayahs['1:1'] as Map<String, dynamic>;
    final row = encodeAyahRow('1:1', j);
    expect(row['key'], '1:1');
    expect(row['surah'], 1);
    expect(row['page'], '001');
    expect(row['word_count'], 4);
    expect(row['edition_only'], 0);
    expect(row['words_text'], 'اِ۬لْحَمْدُ لِلهِ رَبِّ اِ۬لْعَٰلَمِينَ');
    expect(jsonDecode(row['std_keys'] as String), ['1:2']);
    final tafsirs =
        jsonDecode(row['tafsirs_json'] as String) as Map<String, dynamic>;
    expect(tafsirs.keys, contains('moy'));
    final extras =
        jsonDecode(row['extras_json'] as String) as Map<String, dynamic>;
    expect((extras['1:2'] as Map).keys, contains('tajweed'));
  });

  test('std bridge rows pair every std key with its edition ayah', () {
    final rows = ayahStdRows('1:1', ['1:2']);
    expect(rows, [
      {'std_key': '1:2', 'ayah_key': '1:1'}
    ]);
    expect(ayahStdRows('9:99', const []), isEmpty);
  });

  test('missing optional sections encode to empty lists', () {
    String norm(String s) => s;
    expect(encodeWordsSection(null, norm, isOrnament: false), isEmpty);
    expect(encodeWordsSection(null, norm, isOrnament: true), isEmpty);
  });
}
