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

// Regression for the Fatiha marker report: tapping ayah-end marker 1:1
// resolved to the adjacent word 1:2:1 (اَ۬لرَّحْمَٰنِ) via a nearest-word
// fallback. The reader must use strict hit-testing only:
// word boxes first (inside-test), then marker radius, never nearest-word.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late QuranRepository repo;
  late PageBoxes boxes;

  setUpAll(() async {
    await loadMarkers();
    final raw = await File('assets/mushafs/warsh/data/quran_db.json')
        .readAsString();
    repo = QuranRepository.fromJson(
        jsonDecode(raw) as Map<String, dynamic>);
    final braw = await File('assets/mushafs/warsh/data/page_boxes.json')
        .readAsString();
    final j = jsonDecode(braw) as Map<String, dynamic>;
    boxes = PageBoxes.fromJson(
        ((j['pages'] as Map)['001'] as Map).cast<String, dynamic>());
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    SharedPrefsCache.init(await SharedPreferences.getInstance());
    initMushafControllers();
    // Page scans are on-demand packs, not bundled assets: seed a fake
    // downloaded pack so FileImage decodes real JPEGs under test.
    await seedFakeWarshPack();
    final data = Get.find<MushafDataController>();
    data.debugSeedForTests(repo: repo, boxesMap: {'001': boxes});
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
                store: MemoryQuranStore(repo), page: '001', boxes: boxes),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  MushafSettingsController mushafSettings() =>
      Get.find<MushafSettingsController>();

  bool insideAnyBox(double fx, double fy) {
    for (final b in boxes.boxes) {
      if (fx >= b.x &&
          fx <= b.x + b.w &&
          fy >= b.y &&
          fy <= b.y + b.h) {
        return true;
      }
    }
    return false;
  }

  testWidgets('tapping الحمد selects الحمد', (tester) async {
    final target = boxes.boxes.indexWhere((b) => b.key == '1:1:1');
    expect(target, greaterThanOrEqualTo(0));
    expect(repo.db.words['1:1:1']!.text, 'اِ۬لْحَمْدُ');

    await pumpPage(tester);
    final taps = find.byType(WordBoxTap);
    expect(taps.evaluate().length, boxes.boxes.length);
    final rect = tester.getRect(taps.at(target));
    await tester.tapAt(rect.center);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(mushafSettings().selectedWord.value, '1:1:1');
    expect(mushafSettings().selectedMarker.value, isNull);
  });

  testWidgets('tapping marker 1:1 opens ayah 1:1, not adjacent word',
      (tester) async {
    // Sanity: the adjacent word that a nearest-box fallback would pick.
    expect(repo.db.words['1:2:1']!.text, 'اَ۬لرَّحْمَٰنِ');
    expect(repo.wordsOfAyah('1:1').first, '1:1:1');
    // Marker 1:1 sits in the gap between 1:1:4 and 1:2:1: strict
    // word hit-testing must NOT claim it.
    expect(insideAnyBox(0.3542, 0.3664), isFalse);

    await pumpPage(tester);
    final pageRect = tester.getRect(find.byType(PageImageView));
    await tester.tapAt(Offset(
      pageRect.left + pageRect.width * 0.3542,
      pageRect.top + pageRect.height * 0.3664,
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byType(DetailSheet), findsOneWidget);
    // Ayah context is the marker's own ayah, opened on the ayah tab.
    expect(mushafSettings().selectedWord.value, '1:1:1');
    expect(repo.db.words[mushafSettings().selectedWord.value]!.text,
        isNot('اَ۬لرَّحْمَٰنِ'));
    expect(repo.ayahText('1:1'), contains('اِ۬لْحَمْدُ'));
    final marker = mushafSettings().selectedMarker.value;
    expect(marker, isNotNull);
    expect(marker!.page, '001');
    expect(marker.ayahKey, '1:1');
    expect(find.byType(MarkerHighlight), findsOneWidget);
  });

  testWidgets('tapping a gap opens nothing', (tester) async {
    // Top-center header area: verified outside every word box and
    // outside every marker radius on page 001.
    expect(insideAnyBox(0.5, 0.06), isFalse);
    await pumpPage(tester);
    final pageRect = tester.getRect(find.byType(PageImageView));
    await tester.tapAt(Offset(
      pageRect.left + pageRect.width * 0.5,
      pageRect.top + pageRect.height * 0.06,
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(mushafSettings().selectedWord.value, isNull);
    expect(mushafSettings().selectedMarker.value, isNull);
    expect(find.byType(DetailSheet), findsNothing);
  });

  testWidgets('tapping the left margin opens nothing', (tester) async {
    expect(insideAnyBox(0.015, 0.06), isFalse);
    await pumpPage(tester);
    final pageRect = tester.getRect(find.byType(PageImageView));
    await tester.tapAt(Offset(
      pageRect.left + pageRect.width * 0.015,
      pageRect.top + pageRect.height * 0.06,
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(mushafSettings().selectedWord.value, isNull);
    expect(mushafSettings().selectedMarker.value, isNull);
    expect(find.byType(DetailSheet), findsNothing);
  });
}
