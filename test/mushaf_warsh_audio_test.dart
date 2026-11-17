import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:small_husn_muslim/features/mushaf/controllers/mushaf_audio_controller.dart';
import 'package:small_husn_muslim/features/mushaf/data/repository.dart';
import 'package:small_husn_muslim/features/mushaf/data/warsh_reciters.dart';

// Ported from quran_app `warsh_audio_test.dart`: Warsh recitation
// system — catalog URLs, split-part queues, timings asset. Pure logic
// + bundled asset only — no network, no audio engine.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('WarshReciterCatalog', () {
    test('has 11 reciters with unique ids', () {
      expect(WarshReciterCatalog.all.length, 11);
      final ids = WarshReciterCatalog.all.map((r) => r.id).toSet();
      expect(ids.length, 11);
    });

    test('unknown and legacy Hafs ids fall back to yacine', () {
      expect(WarshReciterCatalog.byId(null).id, 'yacine');
      expect(WarshReciterCatalog.byId('nope').id, 'yacine');
      expect(WarshReciterCatalog.byId('Alafasy_128kbps').id, 'yacine');
      expect(WarshReciterCatalog.byId('warsh/warsh_yassin_al_jazaery_64kbps').id,
          'yacine');
    });

    test('yacine URLs follow the verified APK scheme + mirror', () {
      const r = WarshReciter(
        id: 'yacine',
        name: 'Yassin Al-Jazaery',
        arName: 'ياسين الجزائري',
        timesKey: 'yacine',
        owner: 'brmhmh',
        repo: 'yacineee',
        branch: 'upup',
      );
      expect(r.buildUrl(1, 1),
          'https://raw.githubusercontent.com/brmhmh/yacineee/upup/001001.mp3');
      expect(
        r.buildUrls(2, 255),
        [
          'https://raw.githubusercontent.com/brmhmh/yacineee/upup/002255.mp3',
          'https://cdn.jsdelivr.net/gh/brmhmh/yacineee@upup/002255.mp3',
        ],
      );
    });

    test('every catalog entry builds well-formed primary + mirror URLs', () {
      final pattern = RegExp(
          r'^https://(raw\.githubusercontent\.com/.+/.+/.+|cdn\.jsdelivr\.net/gh/.+/.+@.+)/\d{6,7}\.mp3$');
      for (final r in WarshReciterCatalog.all) {
        for (final u in r.buildUrls(114, 6)) {
          expect(u, matches(pattern), reason: '${r.id}: $u');
        }
        // Mirror must point at the same file on jsDelivr.
        final urls = r.buildUrls(1, 1);
        expect(urls[1],
            'https://cdn.jsdelivr.net/gh/${r.owner}/${r.repo}@${r.branch}/001001.mp3');
      }
    });

    test('split-part filenames match the APK regex', () {
      expect(WarshReciter.fileName(4, 44), '004044.mp3');
      expect(WarshReciter.fileName(4, 44, part: 2), '0040442.mp3');
      expect(WarshReciter.timingKey(20, 86, part: 2), '0200862');
      final apkPattern = RegExp(r'(\d{3})(\d{3})(\d?)\.mp3');
      for (final f in ['004044.mp3', '0040442.mp3', '114006.mp3']) {
        expect(apkPattern.hasMatch(f), isTrue, reason: f);
      }
    });
  });

  group('buildWarshQueue', () {
    test('fatiha yields 7 single-part items', () {
      final q = buildWarshQueue(
        ayahKeys: [for (var a = 1; a <= 7; a++) '1:$a'],
        durations: const {'001001': 16.953},
      );
      expect(q.length, 7);
      expect(q.every((e) => e.part == 1), isTrue);
      expect(q.first.ayahKey, '1:1');
    });

    test('split ayah emits both parts in order (data-driven)', () {
      final q = buildWarshQueue(
        ayahKeys: const ['4:43', '4:44', '4:45'],
        durations: const {'004044': 12.9, '0040442': 13.7},
      );
      expect(
        [for (final e in q) '${e.ayahKey}#${e.part}'],
        ['4:43#1', '4:44#1', '4:44#2', '4:45#1'],
      );
    });

    test('missing timings degrade to single parts (no crash)', () {
      final q = buildWarshQueue(
        ayahKeys: const ['4:44', '20:86'],
        durations: null,
      );
      expect(q.length, 2);
      expect(q.every((e) => e.part == 1), isTrue);
    });

    test('malformed keys are skipped', () {
      final q = buildWarshQueue(
        ayahKeys: const ['oops', '0:5', '2:0', '2:5'],
        durations: null,
      );
      expect([for (final e in q) e.ayahKey], ['2:5']);
    });

    test('QueueAya maps split parts to one highlight key', () {
      const a = QueueAya(4, 44, part: 2);
      expect(a.ayahKey, '4:44');
      final w = WarshQueueAya(24, 36, part: 2);
      expect(QueueAya.fromWarsh(w).ayahKey, '24:36');
      expect(QueueAya.fromWarsh(w).part, 2);
    });
  });

  group('warsh_timings.json asset', () {
    test('loads 12 reciter tables with Warsh numbering guards', () async {
      // Timings ship in the on-demand pack, not the APK: read the repo
      // source file (also what `loadTimings` falls back to in tests).
      final raw = await File(kWarshTimingsAsset).readAsString();
      final doc = jsonDecode(raw) as Map<String, dynamic>;
      final table = doc['durations'] as Map<String, dynamic>;
      expect(table.keys.length, 12);
      final yacine = table['yacine'] as Map<String, dynamic>;
      // Spot value straight from the APK table.
      expect((yacine['001001'] as num).toDouble(), closeTo(16.953, 0.001));
      // Warsh numbering: Baqara ends at 285, Tawba has 130.
      expect(yacine.containsKey('002285'), isTrue);
      expect(yacine.containsKey('002286'), isFalse);
      expect(yacine.containsKey('009130'), isTrue);
      // Split-ayah second halves present (drive part-2 queue items).
      for (final k in ['0040442', '0200862', '0240362', '0240422']) {
        expect(yacine.containsKey(k), isTrue, reason: k);
      }
      // Durations-only reciter still ships timings (future audio host).
      expect((table['ahmed_deban'] as Map).isNotEmpty, isTrue);
    });

    test('warshQueueTotal sums parts for fatiha', () async {
      final raw = await File(kWarshTimingsAsset).readAsString();
      final table =
          (jsonDecode(raw) as Map<String, dynamic>)['durations'] as Map;
      final yacine = {
        for (final e in (table['yacine'] as Map).entries)
          '${e.key}': (e.value as num).toDouble(),
      };
      final queue = buildWarshQueue(
        ayahKeys: [for (var a = 1; a <= 7; a++) '1:$a'],
        durations: yacine,
      );
      final total = warshQueueTotal(
        queue: [for (final q in queue) WarshQueueAya(q.surah, q.ayah)],
        durations: yacine,
      );
      expect(total, isNotNull);
      // Fatiha/yacine ≈ 45s of recitation; guards against empty/zero data.
      expect(total!.inSeconds, greaterThan(40));
      expect(total.inSeconds, lessThan(60));
    });
  });
}
