import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:small_husn_muslim/features/mushaf/data/mushaf_db.dart';
import 'package:small_husn_muslim/features/mushaf/data/quran_store.dart';
import 'package:small_husn_muslim/features/mushaf/data/repository.dart';

// Slice 4: QuranStore is the UI-facing sync contract. MemoryQuranStore
// (full-database fallback) and PagedQuranStore (SQLite window) must
// answer identically on the sample fixture.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late QuranRepository repo;
  late PagedQuranStore paged;

  setUpAll(() async {
    final doc = jsonDecode(
      await File('test/fixtures/sample_db.json').readAsString(),
    ) as Map<String, dynamic>;
    repo = QuranRepository.fromJson(doc);
    final database =
        await databaseFactory.openDatabase(inMemoryDatabasePath);
    final mdb = MushafDb.fromDatabase(database);
    await mdb.seedFromDoc(doc,
        edition: 'sample', normalize: normalizeAr);
    paged = PagedQuranStore(mdb);
    await paged.open();
    await paged.ensureWindow(['001']);
  });

  tearDownAll(() async {
    await paged.close();
  });

  void checkParity(String name, Object? Function(QuranStore s) read) {
    test(name, () {
      expect(read(paged), read(MemoryQuranStore(repo)));
    });
  }

  checkParity('pages', (s) => s.pages);
  checkParity('ayahs of page', (s) => s.ayahsOfPage('001'));
  checkParity('first page of surah', (s) => s.firstPageOfSurah(1));
  checkParity('ayah count of surah', (s) => s.ayahCountOfSurah(1));
  checkParity('surah name', (s) => s.surahName(1));
  checkParity('words of ayah', (s) => s.wordsOfAyah('1:1'));
  checkParity('word lookup', (s) => s.wordOf('1:1:1')?.text);
  checkParity('word root', (s) => s.wordOf('1:1:1')?.root);
  checkParity('ayah lookup page', (s) => s.ayahOf('1:1')?.page);
  checkParity('ayah text', (s) => s.ayahText('1:1'));
  checkParity('std bridge', (s) => s.ayahKeysForStd('1:2'));
  checkParity('std text', (s) => s.ayahTextForStd('1:2'));
  checkParity('page translation non-empty',
      (s) => s.pageTranslation('001').isNotEmpty);
  checkParity('prev/next edges',
      (s) => [s.prevKey('1:1:1'), s.nextKey('1:1:1'), s.nextKey('1:7:5')]);
  checkParity('word page', (s) => s.wordPage('1:1:1'));

  test('insights resolve', () {
    final ayah = repo.db.ayahs['1:1']!;
    expect(MemoryQuranStore(repo).insightsForAyah(ayah).length, 4);
    expect(paged.insightsForAyah(ayah).length, 4);
  });

  test('concordance is self-first on both', () async {
    final word = repo.db.words['1:1:1']!;
    final mem = await MemoryQuranStore(repo).concordanceOf(word);
    final sql = await paged.concordanceOf(word);
    expect(mem.first.key, '1:1:1');
    expect(sql.first.key, '1:1:1');
    expect(sql.first.ayahText, isNotEmpty);
    expect(sql.first.page, '001');
    final rep = repo.db.words['1:6:4']!;
    final sql2 = await paged.concordanceOf(rep);
    expect(sql2.map((h) => h.key), containsAll(['1:6:4', '1:7:3']));
  });

  test('unknown keys degrade to empty, never throw', () async {
    expect(paged.wordOf('9:9:9'), isNull);
    expect(paged.ayahOf('9:9'), isNull);
    expect(paged.ayahText('9:9'), '');
    expect(paged.ayahKeysForStd('9:9'), isEmpty);
    expect(paged.wordsOfAyah('9:9'), isEmpty);
    expect(paged.wordPage('9:9:9'), isNull);
  });
}
