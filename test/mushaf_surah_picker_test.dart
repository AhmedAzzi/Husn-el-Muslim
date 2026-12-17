import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:small_husn_muslim/core/services/shared_prefs_cache.dart';
import 'package:small_husn_muslim/features/mushaf/controllers/mushaf_data_controller.dart';
import 'package:small_husn_muslim/features/mushaf/controllers/mushaf_settings_controller.dart';
import 'package:small_husn_muslim/features/mushaf/data/models.dart';
import 'package:small_husn_muslim/features/mushaf/data/repository.dart';
import 'package:small_husn_muslim/features/mushaf/presentation/reader_page.dart';
import 'package:small_husn_muslim/features/mushaf/presentation/reader_sheets.dart';

// Ported from quran_app `surah_picker_test.dart` (Riverpod → GetX;
// sample DB via test fixture file): repository page resolution + sheet
// jump flow.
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
    // Beta notice is covered by mushaf_beta_dialog_test; keep it out
    // of this flow (it would sit above the reader and eat taps).
    await SharedPrefsCache.instance.setBool(kMushafBetaNoticeKey, true);
    initMushafControllers();
    final data = Get.find<MushafDataController>();
    data.debugSeedForTests(repo: repo, boxesMap: {'001': boxes});
  });

  tearDown(() {
    Get.reset();
  });

  test('firstPageOfSurah resolves from the ayah map', () {
    expect(repo.firstPageOfSurah(1), '001');
    expect(repo.firstPageOfSurah(114), isNull);
    expect(repo.ayahCountOfSurah(1), 7);
    expect(repo.surahName(1).isNotEmpty, isTrue);
  });

  testWidgets('tapping a surah jumps to its first page', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: ReaderPage()),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    await tester.tap(find.byIcon(Icons.format_list_numbered_outlined));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('اختر السورة'), findsOneWidget);

    // Only surah 1 exists in the sample DB.
    await tester.tap(find.text(repo.surahName(1)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('اختر السورة'), findsNothing);
    expect(Get.find<MushafSettingsController>().currentPage.value, '001');
  });
}
