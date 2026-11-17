import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:small_husn_muslim/features/mushaf/data/edition.dart';
import 'package:small_husn_muslim/features/mushaf/data/edition_reciters.dart';
import 'package:small_husn_muslim/features/mushaf/data/models.dart';
import 'package:small_husn_muslim/features/mushaf/data/repository.dart';
import 'package:small_husn_muslim/features/mushaf/data/warsh_reciters.dart';

// Ported from quran_app `edition_test.dart`: multi-edition data
// contracts. All editions are on-demand packs — file-backed groups
// self-skip when the pack data is absent locally (they still run
// wherever packs are downloaded).
Future<String> _repoFile(String path) => File(path).readAsString();

/// Pack data dir for [id], or null when the edition was never
/// downloaded (all editions are on-demand; dev checkouts may still
/// carry the source files on disk).
Directory? _packDataDir(String id) {
  final bundled = Directory('assets/mushafs/$id/data');
  if (bundled.existsSync()) return bundled;
  return null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('edition assets', () {
    test('all three editions expose distinct asset paths', () {
      expect(MushafEdition.warshAzraq.dbAsset,
          'assets/mushafs/warsh/data/quran_db.json');
      expect(MushafEdition.hafs.dbAsset,
          'assets/mushafs/hafs/data/quran_db.json');
      expect(MushafEdition.warshAsbahani.dbAsset,
          'assets/mushafs/asbahani/data/quran_db.json');
      final ids =
          MushafEdition.values.map((e) => e.id).toSet();
      expect(ids, {'warsh', 'hafs', 'asbahani'});
      expect(MushafEditionInfo.fromId('hafs'), MushafEdition.hafs);
      expect(MushafEditionInfo.fromId('nope'),
          MushafEdition.warshAzraq);
    });

    test('quran text font differs by print, theme stays shared', () {
      expect(MushafEdition.hafs.quranFont, 'UthmanicHafs');
      expect(MushafEdition.warshAzraq.quranFont, 'UthmanicWarsh');
      expect(MushafEdition.warshAsbahani.quranFont, 'UthmanicWarsh');
    });
  });

  group('reciter catalogs', () {
    test('warsh catalog unchanged (11 reciters)', () {
      expect(WarshReciterCatalog.all.length, 11);
    });

    test('hafs catalog: 18 everyayah reciters with shaped URLs', () {
      expect(EditionReciters.hafs.length, 18);
      final ids =
          EditionReciters.hafs.map((r) => r.id).toSet();
      expect(ids.length, 18);
      for (final r in EditionReciters.hafs) {
        final urls = r.buildUrls(1, 1);
        expect(urls.length, 1);
        expect(urls.first,
            'https://everyayah.com/data/${r.subdir}/001001.mp3');
      }
    });

    test('asbahani catalog streams per-ayah audio (APK host)', () {
      expect(EditionReciters.asbahani.length, 1);
      final r = EditionReciters.asbahani.first;
      expect(r.timesKey, 'tawfik_khouzaii');
      final urls = r.buildUrls(1, 1);
      expect(urls.length, 2);
      expect(urls.first,
          'https://raw.githubusercontent.com/Iden09000/tawfik_khouzaii/master/001001.mp3');
      expect(urls.last,
          'https://cdn.jsdelivr.net/gh/Iden09000/tawfik_khouzaii@master/001001.mp3');
      // Split-ayah second half appends the part digit.
      expect(r.buildUrls(4, 44, part: 2).first.endsWith('0040442.mp3'),
          isTrue);
    });

    test('edition resolution falls back to edition defaults', () {
      expect(
          EditionReciters.ofId(MushafEdition.hafs, null).id, 'alafasy');
      expect(EditionReciters.ofId(MushafEdition.hafs, 'nope').id,
          'alafasy');
      expect(
          EditionReciters.ofId(MushafEdition.warshAzraq, 'yacine').id,
          'yacine');
      expect(
          EditionReciters.ofId(
                  MushafEdition.warshAsbahani, 'tawfik')
              .edition,
          MushafEdition.warshAsbahani);
    });
  });

  group('hafs tap data', () {
    late Map<String, PageBoxes> boxMap;
    late QuranRepository repo;
    var hasData = false;

    setUpAll(() async {
      final dir = _packDataDir('hafs');
      if (dir == null) return;
      final braw = await _repoFile('${dir.path}/page_boxes.json');
      final j = jsonDecode(braw) as Map<String, dynamic>;
      boxMap = {
        for (final e in (j['pages'] as Map).entries)
          '${e.key}': PageBoxes.fromJson(
              (e.value as Map).cast<String, dynamic>())
      };
      final raw = await _repoFile('${dir.path}/quran_db.json');
      repo = QuranRepository.fromJson(
          jsonDecode(raw) as Map<String, dynamic>);
      hasData = true;
    });

    test('all 604 pages present with box data', () {
      if (!hasData) return; // pack-only edition, not downloaded
      expect(boxMap.length, 604);
      for (final entry in boxMap.entries) {
        expect(entry.value.boxes, isNotEmpty, reason: 'page ${entry.key}');
      }
    });

    test('every box is inside the page and resolves to a word', () {
      if (!hasData) return; // pack-only edition, not downloaded
      var count = 0;
      for (final entry in boxMap.entries) {
        for (final b in entry.value.boxes) {
          expect(b.x >= 0 && b.y >= 0, isTrue, reason: b.key);
          expect(b.x + b.w <= 1.000001, isTrue, reason: b.key);
          expect(b.y + b.h <= 1.000001, isTrue, reason: b.key);
          expect(b.w > 0 && b.h > 0, isTrue, reason: b.key);
          final w = repo.db.words[b.key];
          expect(w, isNotNull, reason: b.key);
          expect(w!.text.trim().isNotEmpty, isTrue, reason: b.key);
          count++;
        }
      }
      expect(count, greaterThan(70000));
    });

    test('hafs numbering keeps the basmala as 1:1', () {
      if (!hasData) return; // pack-only edition, not downloaded
      expect(repo.db.words['1:1:1'], isNotNull);
      expect(repo.db.ayahs['1:1'], isNotNull);
      expect(repo.db.ayahs['1:1']!.page, '001');
    });

    test('hafs markers reference page ayahs with sane radii', () async {
      final dir = _packDataDir('hafs');
      if (dir == null || !hasData) {
        return; // pack-only edition, not downloaded
      }
      final mraw = await _repoFile('${dir.path}/page_markers.json');
      final mk = jsonDecode(mraw) as Map<String, dynamic>;
      expect(mk.length, 604);
      var n = 0;
      mk.forEach((page, list) {
        final ayahs =
            repo.ayahsOfPage(page).toSet();
        for (final e in (list as List)) {
          final m = (e as Map).cast<String, dynamic>();
          expect(ayahs.contains(m['a']), isTrue,
              reason: 'page $page marker ${m['a']}');
          expect((m['r'] as num) > 0.01 && (m['r'] as num) < 0.06,
              isTrue);
          expect(m['s'] == 0 || m['s'] == 1, isTrue);
          n++;
        }
      });
      expect(n, greaterThan(6000));
    });
  });

  group('asbahani tap data', () {
    late Map<String, PageBoxes> boxMap;
    late QuranRepository repo;
    var hasData = false;

    setUpAll(() async {
      final dir = _packDataDir('asbahani');
      if (dir == null) return;
      final braw = await _repoFile('${dir.path}/page_boxes.json');
      final j = jsonDecode(braw) as Map<String, dynamic>;
      boxMap = {
        for (final e in (j['pages'] as Map).entries)
          '${e.key}': PageBoxes.fromJson(
              (e.value as Map).cast<String, dynamic>())
      };
      final raw = await _repoFile('${dir.path}/quran_db.json');
      repo = QuranRepository.fromJson(
          jsonDecode(raw) as Map<String, dynamic>);
      hasData = true;
    });

    test('all 604 pages present; boxes resolve to words', () {
      if (!hasData) return; // pack-only edition, not downloaded
      expect(boxMap.length, 604);
      var count = 0;
      for (final entry in boxMap.entries) {
        expect(entry.value.boxes, isNotEmpty, reason: 'page ${entry.key}');
        for (final b in entry.value.boxes) {
          expect(b.x + b.w <= 1.000001, isTrue, reason: b.key);
          expect(b.y + b.h <= 1.000001, isTrue, reason: b.key);
          expect(repo.db.words[b.key], isNotNull, reason: b.key);
          count++;
        }
      }
      expect(count, greaterThan(70000));
    });

    test('asbahani markers reference page ayahs', () async {
      final dir = _packDataDir('asbahani');
      if (dir == null || !hasData) {
        return; // pack-only edition, not downloaded
      }
      final mraw = await _repoFile('${dir.path}/page_markers.json');
      final mk = jsonDecode(mraw) as Map<String, dynamic>;
      expect(mk.length, 604);
      mk.forEach((page, list) {
        final ayahs =
            repo.ayahsOfPage(page).toSet();
        for (final e in (list as List)) {
          final m = (e as Map).cast<String, dynamic>();
          expect(ayahs.contains(m['a']), isTrue,
              reason: 'page $page marker ${m['a']}');
        }
      });
    });
  });

  group('edition timings', () {
    test('hafs timings cover 18 reciters x 6236 ayahs', () async {
      final dir = _packDataDir('hafs');
      if (dir == null) return; // pack-only edition, not downloaded
      final raw = await _repoFile('${dir.path}/timings.json');
      final doc = jsonDecode(raw) as Map<String, dynamic>;
      final table = doc['durations'] as Map;
      expect(table.length, 18);
      table.forEach((k, v) {
        expect((v as Map).length, 6236, reason: '$k');
      });
    });

    test('asbahani timings carry the single reciter + splits', () async {
      final dir = _packDataDir('asbahani');
      if (dir == null) return; // pack-only edition, not downloaded
      final raw = await _repoFile('${dir.path}/timings.json');
      final doc = jsonDecode(raw) as Map<String, dynamic>;
      final table = doc['durations'] as Map;
      expect(table.keys, ['tawfik_khouzaii']);
      final rows = table['tawfik_khouzaii'] as Map;
      expect(rows.length, 6218);
      // The four APK-split long ayahs expose second-half rows.
      for (final k in ['0040442', '0200862', '0240362', '0240422']) {
        expect(rows.containsKey(k), isTrue, reason: k);
      }
    });

    test('warsh-style queue builder consumes edition timings', () {
      final hafs = {'001001': 5.0, '001002': 6.0};
      final q1 = buildWarshQueue(
          ayahKeys: ['1:1', '1:2'], durations: hafs);
      expect(q1.length, 2);
      final asb = {'004044': 5.0, '0040442': 4.0};
      final q2 = buildWarshQueue(
          ayahKeys: ['4:44'], durations: asb);
      expect(q2.length, 2);
      expect(q2.last.part, 2);
    });
  });
}
