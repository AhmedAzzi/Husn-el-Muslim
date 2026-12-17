import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:small_husn_muslim/core/services/shared_prefs_cache.dart';
import 'package:small_husn_muslim/features/mushaf/controllers/mushaf_data_controller.dart';
import 'package:small_husn_muslim/features/mushaf/controllers/mushaf_settings_controller.dart';
import 'package:small_husn_muslim/features/mushaf/data/markers.dart';
import 'package:small_husn_muslim/features/mushaf/data/models.dart';
import 'package:small_husn_muslim/features/mushaf/data/quran_store.dart';
import 'package:small_husn_muslim/features/mushaf/data/repository.dart';
import 'package:small_husn_muslim/features/mushaf/presentation/detail/detail_sheet.dart';
import 'package:small_husn_muslim/features/mushaf/presentation/reader_page.dart';

import 'support/seed_pack_images.dart';

// Ported from quran_app `page020_tap_test.dart` (Riverpod → GetX):
// end-to-end box taps on page 020 must select the exact word under the
// tap, never a neighbor, and never open on gaps/margins.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late QuranRepository repo;
  late PageBoxes boxes;

  setUpAll(() async {
    // Warm marker spots in real async time (asset futures never settle
    // inside widget-test fake async).
    await loadMarkers();
    // Full word DB via File (not bundled since the quran.db cutover).
    final raw = await File('assets/mushafs/warsh/data/quran_db.json')
        .readAsString();
    repo = QuranRepository.fromJson(
        jsonDecode(raw) as Map<String, dynamic>);
    final braw = await File('assets/mushafs/warsh/data/page_boxes.json')
        .readAsString();
    final j = jsonDecode(braw) as Map<String, dynamic>;
    boxes = PageBoxes.fromJson(
        ((j['pages'] as Map)['020'] as Map).cast<String, dynamic>());
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    SharedPrefsCache.init(await SharedPreferences.getInstance());
    initMushafControllers();
    // Page scans are on-demand packs, not bundled assets: seed a fake
    // downloaded pack so FileImage decodes real JPEGs under test.
    await seedFakeWarshPack();
    // Pre-seed the data snapshot so dialogs resolve synchronously.
    final data = Get.find<MushafDataController>();
    data.debugSeedForTests(repo: repo, boxesMap: {'020': boxes});
  });

  tearDown(() {
    Get.reset();
  });

  Future<void> pumpPage(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 400,
            child: PageImageView(
                store: MemoryQuranStore(repo), page: '020', boxes: boxes),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  MushafSettingsController mushafSettings() =>
      Get.find<MushafSettingsController>();

  testWidgets('tapping كنتم selects كنتم, not أم', (tester) async {
    final target =
        boxes.boxes.indexWhere((b) => b.key == '2:132:3');
    expect(target, greaterThanOrEqualTo(0));
    // sanity: records hold the right texts
    expect(repo.db.words['2:132:2']!.text, 'أَمْ');
    expect(repo.db.words['2:132:3']!.text, 'كُنتُمْ');

    await pumpPage(tester);
    final taps = find.byType(WordBoxTap);
    expect(taps.evaluate().length, boxes.boxes.length);
    // coordinate tap at the كنتم box center (finger-tap path,
    // including the nearest-box resolution layer)
    final rect = tester.getRect(taps.at(target));
    await tester.tapAt(rect.center);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    final selected = mushafSettings().selectedWord.value;
    expect(selected, '2:132:3');
    expect(repo.db.words[selected]!.text, 'كُنتُمْ');
  });

  testWidgets('tapping the left margin opens nothing', (tester) async {
    await pumpPage(tester);
    // left-margin spot: outside every word box (verified against the
    // box data), where an ayah-end marker / ornament sits. Strict
    // tap detection must not resolve it to a neighboring word.
    final pageRect = tester.getRect(find.byType(PageImageView));
    await tester.tapAt(Offset(
      pageRect.left + pageRect.width * 0.015,
      pageRect.top + pageRect.height * 0.06,
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    // No word is selected and no details dialog opens.
    expect(mushafSettings().selectedWord.value, isNull);
    expect(find.byType(DetailSheet), findsNothing);
    // ...and no word box is highlighted either.
    for (final w in tester.widgetList<WordBoxTap>(find.byType(WordBoxTap))) {
      expect(w.isSelected, isFalse);
    }
  });

  testWidgets('tapping a verified gap opens nothing', (tester) async {
    await pumpPage(tester);
    // bottom-center spot, verified against the box data to sit outside
    // every word box with wide clearance: strict detection leaves it
    // unresolved — no neighbor word may claim it.
    final pageRect = tester.getRect(find.byType(PageImageView));
    await tester.tapAt(Offset(
      pageRect.left + pageRect.width * 0.5,
      pageRect.top + pageRect.height * 0.995,
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(mushafSettings().selectedWord.value, isNull);
    expect(find.byType(DetailSheet), findsNothing);
  });

  testWidgets('tapping an ayah marker opens the ayah tab', (tester) async {
    await pumpPage(tester);
    // Measured marker spot for 2:131 (page_markers.json, verified to
    // touch its ayah-end word): tap dead-center, well inside radius.
    final pageRect = tester.getRect(find.byType(PageImageView));
    await tester.tapAt(Offset(
      pageRect.left + pageRect.width * 0.6713,
      pageRect.top + pageRect.height * 0.6732,
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    // Sheet opens on the ayah tab with the ayah's first word as context.
    // (Subtitle shows the ayah number only — 'الآية 131'.)
    expect(find.byType(DetailSheet), findsOneWidget);
    expect(find.textContaining('الآية 131'), findsOneWidget);
    expect(mushafSettings().selectedWord.value,
        repo.wordsOfAyah('2:131').first);
    // ...and the gold circle paints on the marker itself, not a word.
    final marker = mushafSettings().selectedMarker.value;
    expect(marker, isNotNull);
    expect(marker!.page, '020');
    expect(marker.ayahKey, '2:131');
    expect(find.byType(MarkerHighlight), findsOneWidget);
    for (final w in tester.widgetList<WordBoxTap>(find.byType(WordBoxTap))) {
      expect(w.isSelected, isFalse);
    }
  });
}
