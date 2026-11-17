import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:small_husn_muslim/features/mushaf/data/models.dart';
import 'package:small_husn_muslim/features/mushaf/data/mushaf_db.dart';
import 'package:small_husn_muslim/features/mushaf/data/repository.dart';

// Slice 2: the DAO answers every query the reader needs from a seeded
// database — no JSON parsing at query time. Seeded from the small
// `sample_db.json` fixture (surah 1, 7 ayahs, 25 words, page 001).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late MushafDb db;
  late Map<String, dynamic> words;

  setUpAll(() async {
    final doc = jsonDecode(
      await File('test/fixtures/sample_db.json').readAsString(),
    ) as Map<String, dynamic>;
    words = (doc['words'] as Map).cast<String, dynamic>();
    final database =
        await databaseFactory.openDatabase(inMemoryDatabasePath);
    db = MushafDb.fromDatabase(database);
    await db.seedFromDoc(doc, edition: 'sample', normalize: normalizeAr);
  });

  tearDownAll(() async {
    await db.close();
  });

  test('pages and page ayahs', () async {
    expect(await db.pages(), ['001']);
    expect((await db.ayahsOfPage('001')).length, 7);
    expect(await db.ayahText('1:1'), 'اِ۬لْحَمْدُ لِلهِ رَبِّ اِ۬لْعَٰلَمِينَ');
  });

  test('words of an ayah come back in order with details', () async {
    final list = await db.wordsOfAyah('1:1');
    expect(list.map((w) => w.text).toList(), [
      'اِ۬لْحَمْدُ',
      'لِلهِ',
      'رَبِّ',
      'اِ۬لْعَٰلَمِينَ',
    ]);
    expect(list.first.root, 'حمد');
    expect(list.first.meaningEn, 'All praises and thanks');
    expect(list.first.sarf, isNotEmpty);
    final one = await db.wordRow('1:1:1');
    expect(one?.ayahKey, '1:1');
    expect(await db.wordRow('9:9:9'), isNull);
  });

  test('std bridge resolves edition keys', () async {
    expect(await db.ayahKeysForStd('1:2'), ['1:1']);
    expect(await db.ayahKeysForStd('9:9'), isEmpty);
    expect(await db.stdPageOf('1:2'), 1);
  });

  test('concordance queries hit the indexes', () async {
    expect(await db.wordsWithRoot('حمد'), contains('1:1:1'));
    final w64 = words['1:6:4']! as Map;
    final root = w64['root'] as String?;
    if (root != null && root.isNotEmpty) {
      expect(await db.wordsWithRoot(root),
          containsAll(['1:6:4', '1:7:3']));
    }
    final norm = normalizeAr(w64['text'] as String);
    expect(await db.wordsWithNorm(norm), contains('1:6:4'));
    expect(await db.wordsWithRoot('جذرمستحيل'), isEmpty);
    expect(await db.wordsWithNorm(''), isEmpty);
  });

  test('global word order matches the JSON key order', () async {
    final keys = await db.orderedWordKeys();
    expect(keys.length, 25);
    expect(keys.first, '1:1:1');
    expect(keys.last, '1:7:5');
  });

  test('surah metadata', () async {
    expect(await db.surahName('1'), isNotEmpty);
    expect(await db.ayahCountOfSurah(1), 7);
    expect(await db.firstPageOfSurah(1), '001');
    expect(await db.countWords(), 25);
  });

  test('bulk maps for the paged store eager open', () async {
    expect((await db.surahsMap())['1'], isNotEmpty);
    expect(await db.stdPagesAll(), containsPair('1:2', 1));
    expect((await db.stdIndexAll())['1:2'], ['1:1']);
    expect(await db.ayahTextsAll(),
        containsPair('1:1', 'اِ۬لْحَمْدُ لِلهِ رَبِّ اِ۬لْعَٰلَمِينَ'));
    final pageAyahs = await db.pageAyahsAll();
    expect(pageAyahs.keys, ['001']);
    expect(pageAyahs['001']!.length, 7);
    final ayahWords = await db.wordKeysByAyahAll();
    expect(ayahWords['1:1'],
        ['1:1:1', '1:1:2', '1:1:3', '1:1:4']);
    expect(await db.wordPagesAll(), containsPair('1:1:1', '001'));
    expect((await db.insightsAll())['1'], hasLength(4));
    expect(await db.surahDetailAll(), isA<Map<String, SurahDetail>>());
  });
}
