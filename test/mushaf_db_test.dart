import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:small_husn_muslim/features/mushaf/data/models.dart';
import 'package:small_husn_muslim/features/mushaf/data/repository.dart';

/// Ported from quran_app `db_test.dart`. The small `sample_db.json`
/// fixture lives in `test/fixtures/` (read via [File], never bundled);
/// the Warsh box contract loads the on-demand pack file (or the
/// repo-local source file in tests).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late QuranRepository repo;

  setUpAll(() async {
    final raw = await File('test/fixtures/sample_db.json').readAsString();
    repo = QuranRepository.fromJson(
        jsonDecode(raw) as Map<String, dynamic>);
  });

  test('sample db parses: 25 words, 7 ayahs', () {
    expect(repo.db.words.length, 25);
    expect(repo.db.ayahs.length, 7);
  });

  test('arabic normalizer mirrors python', () {
    expect(normalizeAr('فِے'), normalizeAr('فِي'));
    expect(normalizeAr('اِ۬لْحَمْدُ'), normalizeAr('الْحَمْدُ'));
  });

  test('concordance returns self-first hits', () {
    final w = repo.db.words['1:1:1']!;
    final hits = repo.occurrencesOf(w);
    expect(hits.first, '1:1:1');
    // sample holds surah 1 only: عليهم occurs twice (1:6:4, 1:7:3)
    final rep = repo.db.words['1:6:4']!;
    final hits2 = repo.occurrencesOf(rep);
    expect(hits2, ['1:6:4', '1:7:3']);
  });

  test('page insights resolve via std pages', () {
    final ayah = repo.db.ayahs['1:1']!;
    final insights = repo.insightsForAyah(ayah);
    expect(insights.length, 4);
  });

  test('page translation joins ayah translations', () {
    final t = repo.pageTranslation('001');
    expect(t.isNotEmpty, true);
  });

  test('word navigation walks global order', () {
    expect(repo.prevKey('1:1:1'), isNull);
    expect(repo.nextKey('1:1:1'), '1:1:2');
    expect(repo.nextKey('1:7:5'), isNull);
  });

  test('std pages map resolves', () {
    expect(repo.db.stdPages['1:2'], 1);
  });

  test('page boxes load and align to word keys', () async {
    final raw = await File('assets/mushafs/warsh/data/page_boxes.json')
        .readAsString();
    final j = jsonDecode(raw) as Map<String, dynamic>;
    final p = j['pages'] as Map<String, dynamic>;
    expect(p.containsKey('001'), true);
    final boxes = PageBoxes.fromJson(
        (p['001'] as Map).cast<String, dynamic>());
    expect(boxes.qa, 'ok');
    expect(boxes.boxes.length, 25);
    for (final b in boxes.boxes) {
      expect(b.x, inInclusiveRange(0, 1));
      expect(b.y, inInclusiveRange(0, 1));
      expect(b.w, greaterThan(0));
      expect(b.h, greaterThan(0));
      expect(b.x + b.w, lessThanOrEqualTo(1.001));
      expect(b.y + b.h, lessThanOrEqualTo(1.001));
      expect(repo.db.words.containsKey(b.key), true,
          reason: 'box key ${b.key} missing from word db');
    }
  });
}
