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
import 'package:small_husn_muslim/features/mushaf/presentation/detail/word_level.dart';
import 'package:small_husn_muslim/features/mushaf/presentation/reader_page.dart';
import 'package:small_husn_muslim/features/mushaf/presentation/reader_sheets.dart';

import 'support/seed_pack_images.dart';

// Ported from quran_app `reader_flow_test.dart` (Riverpod → GetX):
// full user flow on the reported page — open page 020, tap the أم box
// by screen coordinates, the sheet shows أم (not nothing, not a
// neighbor).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late QuranRepository repo;
  late Map<String, PageBoxes> boxMap;

  setUpAll(() async {
    // Full word DB via File (not bundled since the quran.db cutover;
    // the repo-local JSON remains the builder/test source of truth).
    final raw = await File('assets/mushafs/warsh/data/quran_db.json')
        .readAsString();
    repo = QuranRepository.fromJson(
        jsonDecode(raw) as Map<String, dynamic>);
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
    // Beta notice is covered by mushaf_beta_dialog_test; keep it out
    // of this flow (it would sit above the reader and eat the tap).
    await SharedPrefsCache.instance.setBool(kMushafBetaNoticeKey, true);
    initMushafControllers();
    // Page scans are on-demand packs, not bundled assets: seed a fake
    // downloaded pack so FileImage decodes real JPEGs under test.
    await seedFakeWarshPack();
    final data = Get.find<MushafDataController>();
    // Seed ONLY the reported page (mirrors the source provider
    // override): with a single page the reader shows one leaf even on
    // landscape surfaces, so tap indexes stay exact.
    data.debugSeedForTests(repo: repo, boxesMap: {'020': boxMap['020']!});
    Get.find<MushafSettingsController>().currentPage.value = '020';
  });

  tearDown(() {
    Get.reset();
  });

  testWidgets('reader flow: tap أم on page 020 shows أم', (tester) async {
    final b = boxMap['020']!;
    await tester.pumpWidget(
      const MaterialApp(home: ReaderPage()),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    // Full-bleed reader: no page indicator pill; the page fills the view.
    expect(find.text('صفحة 020'), findsNothing);
    expect(find.byType(PageImageView), findsWidgets);

    // coordinate tap at the أم box center (fractions from page_boxes)
    final target = b.boxes.indexWhere((box) => box.key == '2:132:2');
    final taps = find.byType(WordBoxTap);
    final rect = tester.getRect(taps.at(target));
    await tester.tapAt(rect.center);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));

    // the detail sheet must show أم itself
    expect(find.byType(WordLevel), findsOneWidget);
    expect(find.text('أَمْ'), findsWidgets);
    expect(
        repo.db.words[repo.db.words.keys.firstWhere(
                (k) => repo.db.words[k]!.text == 'أَمْ' &&
                    k.startsWith('2:132:'))]!
            .key,
        '2:132:2');
  });
}
