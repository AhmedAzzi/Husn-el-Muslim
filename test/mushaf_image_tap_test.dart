import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:small_husn_muslim/core/services/shared_prefs_cache.dart';
import 'package:small_husn_muslim/features/mushaf/controllers/mushaf_settings_controller.dart';
import 'package:small_husn_muslim/features/mushaf/data/models.dart';
import 'package:small_husn_muslim/features/mushaf/data/quran_store.dart';
import 'package:small_husn_muslim/features/mushaf/data/repository.dart';
import 'package:small_husn_muslim/features/mushaf/presentation/reader_page.dart';

import 'support/seed_pack_images.dart';

// Ported from quran_app `image_tap_test.dart` (Riverpod → GetX;
// sample DB via test fixture file).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late QuranRepository repo;
  late PageBoxes boxes;

  setUpAll(() async {
    final raw = await File('test/fixtures/sample_db.json').readAsString();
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
  });

  tearDown(() {
    Get.reset();
  });

  testWidgets('tapping an image box selects its word key',
      (WidgetTester tester) async {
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
    // one highlight per word box
    expect(
        find.byType(WordBoxTap), findsNWidgets(boxes.boxes.length));
    // tap by screen coordinates at the first box center, exactly
    // like a finger tap on the page image
    final rect =
        tester.getRect(find.byType(WordBoxTap).first);
    await tester.tapAt(rect.center);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    final selected = Get.find<MushafSettingsController>().selectedWord.value;
    expect(selected, boxes.boxes.first.key);
  });
}
