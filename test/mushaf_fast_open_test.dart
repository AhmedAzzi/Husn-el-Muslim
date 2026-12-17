import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:small_husn_muslim/core/services/shared_prefs_cache.dart';
import 'package:small_husn_muslim/features/mushaf/controllers/ayah_search_controller.dart';
import 'package:small_husn_muslim/features/mushaf/controllers/mushaf_data_controller.dart';
import 'package:small_husn_muslim/features/mushaf/controllers/mushaf_settings_controller.dart';
import 'package:small_husn_muslim/features/mushaf/data/edition.dart';
import 'package:small_husn_muslim/features/mushaf/data/light_index.dart';
import 'package:small_husn_muslim/features/mushaf/data/models.dart';
import 'package:small_husn_muslim/features/mushaf/data/quran_store.dart';
import 'package:small_husn_muslim/features/mushaf/data/repository.dart';
import 'package:small_husn_muslim/features/mushaf/presentation/ayah_search_screen.dart';
import 'package:small_husn_muslim/features/mushaf/presentation/reader_page.dart';
import 'package:small_husn_muslim/features/mushaf/presentation/reader_sheets.dart';

// Fast-open regression: the reader paints from tap boxes (+ the ~3 MB
// light ayah index) without waiting on the 200+ MB word database, and
// offline search resolves from the light index with no repo loaded.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('light index', () {
    test('loads bundled warsh index with full page coverage', () async {
      final idx =
          await loadLightIndex(MushafEdition.warshAzraq);
      expect(idx, isNotNull);
      expect(idx!.pages, contains('001'));
      expect(idx.pages, contains('604'));
      expect(idx.pages.length, 604);
      expect(idx.firstPageOfSurah(1), '001');
      expect(idx.ayahCountOfSurah(1), greaterThan(0));
      expect(idx.surahName(1), isNotEmpty);
      expect(idx.ayahText('1:1'), isNotEmpty);
      expect(idx.pageOfStd('1:2'), isNotEmpty);
    });
  });

  group('search without the word database', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      SharedPrefsCache.init(await SharedPreferences.getInstance());
      initMushafControllers();
      Get.put(AyahSearchController());
    });

    tearDown(() {
      Get.reset();
    });

    test('text search hits from the light index, no repo seeded',
        () async {
      final ctl = Get.find<AyahSearchController>();
      await ctl.search('الحمد');
      expect(ctl.hasSearched.value, isTrue);
      expect(
          ctl.hits.any((h) => h.surah == 1 && h.ayah == 2), isTrue);
    });

    test('reference search resolves to a single hit, no repo seeded',
        () async {
      final ctl = Get.find<AyahSearchController>();
      await ctl.search('1:2');
      expect(ctl.hits, hasLength(1));
      expect(ctl.hits.first.surah, 1);
      expect(ctl.hits.first.ayah, 2);
      expect(ctl.hits.first.page, isNotEmpty);
    });
  });

  group('reader with boxes only (db still loading)', () {    late Map<String, PageBoxes> boxMap;

    setUpAll(() async {
      final braw = await File('assets/mushafs/warsh/data/page_boxes.json')
          .readAsString();
      final j = jsonDecode(braw) as Map<String, dynamic>;
      boxMap = {
        for (final e in (j['pages'] as Map).entries)
          '${e.key}': PageBoxes.fromJson(
              (e.value as Map).cast<String, dynamic>())
      };
    });

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      SharedPrefsCache.init(await SharedPreferences.getInstance());
      await SharedPrefsCache.instance.setBool(kMushafBetaNoticeKey, true);
      initMushafControllers();
      // Seed ONLY boxes: the full word database is "still loading".
      Get.find<MushafDataController>()
          .debugSeedForTests(boxesMap: {'001': boxMap['001']!});
      Get.find<MushafSettingsController>().currentPage.value = '001';
    });

    tearDown(() {
      Get.reset();
    });

    testWidgets('pages paint without the word database', (tester) async {
      await tester.pumpWidget(
        const GetMaterialApp(home: ReaderPage()),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.takeException(), isNull);
      // The page leaf renders from boxes alone — no endless spinner.
      expect(find.byType(PageImageView), findsWidgets);
    });

    testWidgets('search opens without the word database', (tester) async {
      await tester.pumpWidget(
        const GetMaterialApp(home: ReaderPage()),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.takeException(), isNull);

      await tester.tap(find.byIcon(Icons.search_outlined));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(AyahSearchScreen), findsOneWidget);
    });
  });

  group('ensureLoaded gate (tap regression)', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      SharedPrefsCache.init(await SharedPreferences.getInstance());
      initMushafControllers();
    });

    tearDown(() {
      Get.reset();
    });

    test('loads tap boxes even though fallback pages already paint',
        () async {
      final raw =
          await File('test/fixtures/sample_db.json').readAsString();
      final repo = QuranRepository.fromJson(
          jsonDecode(raw) as Map<String, dynamic>);
      final data = Get.find<MushafDataController>();
      // Store seeded (as if warmed at startup), boxes empty: fallback
      // pages paint instantly — but the boxes load must still kick off,
      // or nothing is ever tappable.
      data.debugSeedStore(MemoryQuranStore(repo));
      expect(data.boxes.isEmpty, isTrue);
      expect(
        data.fallbackPages(MushafEdition.warshAzraq),
        hasLength(604),
      );
      data.ensureLoaded();
      // NB: no direct ensureFastLoaded() call — the point is that
      // ensureLoaded() itself kicked the load. Poll for its arrival.
      for (var i = 0; i < 200 && data.boxes.isEmpty; i++) {
        await Future.delayed(const Duration(milliseconds: 100));
      }
      expect(data.boxes, isNotEmpty);
      expect(data.boxes.keys, contains('001'));
    });
  });
}
