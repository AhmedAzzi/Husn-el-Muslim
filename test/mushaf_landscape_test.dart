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

/// Landscape shows the two-page spread at natural aspect inside a scroll
/// view (never squeezed to fit); portrait keeps the full-bleed fit with
/// no scrolling.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late QuranRepository repo;

  setUpAll(() async {
    final raw = await File('test/fixtures/sample_db.json').readAsString();
    repo = QuranRepository.fromJson(
        jsonDecode(raw) as Map<String, dynamic>);
  });

  setUp(() async {
    // Beta notice pre-dismissed so no modal barrier covers the page.
    SharedPreferences.setMockInitialValues({
      'mushaf_beta_notice_dismissed': true,
    });
    SharedPrefsCache.init(await SharedPreferences.getInstance());
    initMushafControllers();
    // Tall 1:2 page boxes: leaves must render twice as tall as wide
    // (natural aspect), never squeezed into the viewport.
    Get.find<MushafDataController>().debugSeedForTests(
      repo: repo,
      boxesMap: {
        for (final p in repo.pages)
          p: PageBoxes(image: 'x', w: 100, h: 200, qa: 'review', boxes: []),
      },
    );
  });

  tearDown(() {
    Get.reset();
  });

  Future<void> pumpReader(WidgetTester tester, Size surface) async {
    tester.view.physicalSize = surface;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(
      const MaterialApp(home: ReaderPage()),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.takeException(), isNull);
  }

  testWidgets('portrait has no scroll view', (tester) async {
    await pumpReader(tester, const Size(400, 800));
    expect(find.byType(PageView), findsOneWidget);
    expect(find.byType(SingleChildScrollView), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('landscape spread scrolls instead of squeezing',
      (tester) async {
    await pumpReader(tester, const Size(800, 400));
    expect(find.byType(PageView), findsOneWidget);
    // Exactly one vertical scroller: the spread. Nothing scrolls
    // horizontally, so page-turn swipes keep working.
    final scrollers = find.byType(SingleChildScrollView);
    expect(scrollers, findsOneWidget);
    final scrollable = tester.widget<SingleChildScrollView>(scrollers);
    expect(scrollable.scrollDirection, Axis.vertical);
    // Natural aspect: half-width leaves render twice as tall as wide
    // (100x200 boxes), overflowing the 400px viewport → must scroll.
    const pageW = (800 - 1.5) / 2;
    final leaves = find.byWidgetPredicate(
      (w) => w is SizedBox && w.width == pageW && w.height == pageW * 2,
    );
    expect(leaves, findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
