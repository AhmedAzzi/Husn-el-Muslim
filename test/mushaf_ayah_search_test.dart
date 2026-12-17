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
import 'package:small_husn_muslim/features/mushaf/data/repository.dart';
import 'package:small_husn_muslim/features/mushaf/presentation/ayah_search_screen.dart';
import 'package:small_husn_muslim/features/mushaf/presentation/reader_page.dart';

/// Powerful offline ayah search: normalization tiers, references, ranking,
/// page resolution, and the reader/appbar wiring.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late QuranRepository repo;

  setUpAll(() async {
    final raw = await File('test/fixtures/sample_db.json').readAsString();
    repo = QuranRepository.fromJson(
        jsonDecode(raw) as Map<String, dynamic>);
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    SharedPrefsCache.init(await SharedPreferences.getInstance());
    initMushafControllers();
    Get.find<MushafDataController>().debugSeedForTests(repo: repo);
    Get.put(AyahSearchController());
  });

  tearDown(() {
    Get.reset();
  });

  group('normalization tiers', () {
    test('tashkeel-insensitive', () {
      expect(AyahSearchController.normAr('الْحَمْدُ'),
          AyahSearchController.normAr('الحمد'));
    });

    test('alef skeleton unifies رحمان with الرحمن', () {
      const text = 'الرحمن';
      final skelText = AyahSearchController.skeletonAr(text);
      expect(skelText.contains(AyahSearchController.skeletonAr('رحمان')),
          isTrue);
    });

    test('weak-letter skeleton unifies الصلاة with الصلوة', () {
      expect(AyahSearchController.consonantAr('الصلاة'),
          AyahSearchController.consonantAr('الصلوة'));
    });

    test('rank tiers order exact phrase before word matches', () {
      int rank(String text, String q) {
        final nq = AyahSearchController.normAr(q);
        return AyahSearchController.rankForTest(
          AyahSearchController.normAr(text),
          nq,
          AyahSearchController.queryTokens(q),
          AyahSearchController.skeletonAr(text),
          AyahSearchController.skeletonAr(q),
          AyahSearchController.skeletonTokens(q),
          AyahSearchController.consonantAr(text),
          AyahSearchController.consonantAr(q),
          AyahSearchController.consonantTokens(q),
        );
      }

      expect(rank('الحمد لله رب العالمين', 'الحمد لله'), 0);
      expect(rank('الحمد رب العالمين', 'الحمد العالمين'), 1);
      expect(rank('نص بعيد تماما', 'الحمد لله'), -1);
    });
  });

  group('references', () {
    test('latin, arabic-indic digits and separators', () {
      expect(AyahSearchController.parseReference('2:255'), (2, 255));
      expect(AyahSearchController.parseReference('2-255'), (2, 255));
      expect(AyahSearchController.parseReference('٢:٢٥٥'), (2, 255));
    });

    test('invalid references are rejected', () {
      expect(AyahSearchController.parseReference('abc'), isNull);
      expect(AyahSearchController.parseReference('2:300'), isNull);
      expect(AyahSearchController.parseReference('115:1'), isNull);
      expect(AyahSearchController.parseReference('2:'), isNull);
    });
  });

  group('controller over the sample repo (Fatiha)', () {
    test('corpus builds and text search hits 1:2', () async {
      final ctl = Get.find<AyahSearchController>();
      ctl.debugSeedCorpus(repo);
      expect(ctl.debugCorpusSize, greaterThan(0));

      await ctl.search('الحمد');
      expect(ctl.hasSearched.value, isTrue);
      expect(
          ctl.hits.any((h) => h.surah == 1 && h.ayah == 2), isTrue);
      expect(ctl.hits.firstWhere((h) => h.surah == 1 && h.ayah == 2).page,
          isNotEmpty);
    });

    test('reference search resolves to a single hit', () async {
      final ctl = Get.find<AyahSearchController>();
      ctl.debugSeedCorpus(repo);

      await ctl.search('1:2');
      expect(ctl.hits, hasLength(1));
      expect(ctl.hits.first.surah, 1);
      expect(ctl.hits.first.ayah, 2);
    });

    test('no match and empty query states', () async {
      final ctl = Get.find<AyahSearchController>();
      ctl.debugSeedCorpus(repo);

      await ctl.search('زقزقةبلبل');
      expect(ctl.hits, isEmpty);
      expect(ctl.hasSearched.value, isTrue);

      await ctl.search('   ');
      expect(ctl.hits, isEmpty);
      expect(ctl.hasSearched.value, isFalse);
    });

    test('pageOf resolves the edition page', () {
      expect(AyahSearchController.pageOf(repo, '1:2'), isNotEmpty);
    });
  });

  group('screen', () {
    Future<void> pumpSearch(
      WidgetTester tester, {
      void Function(String page)? onPick,
      List<String>? picked,
    }) async {
      await tester.pumpWidget(
        GetMaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => Get.to(
                    () => AyahSearchScreen(
                      onPick: onPick ??
                          (page) {
                            picked?.add(page);
                          },
                    ),
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    testWidgets('typing shows hits and tapping picks the page',
        (tester) async {
      final picked = <String>[];
      await pumpSearch(tester, picked: picked);

      await tester.enterText(find.byType(TextField), 'الحمد');
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);

      // Hit row with the ayah reference and its page.
      expect(find.textContaining('آية 2'), findsWidgets);
      expect(find.textContaining('صفحة 001'), findsWidgets);

      await tester.tap(find.byType(ListTile).first);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(picked, ['001']);
      // Back on the opener after the pick.
      expect(find.text('open'), findsOneWidget);
    });

    testWidgets('reference query jumps straight to the ayah',
        (tester) async {
      final picked = <String>[];
      await pumpSearch(tester, picked: picked);

      await tester.enterText(find.byType(TextField), '1:2');
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);

      expect(find.textContaining('آية 2'), findsOneWidget);

      await tester.tap(find.byType(ListTile).first);
      await tester.pumpAndSettle();
      expect(picked, ['001']);
    });
  });

  group('reader appbar', () {
    testWidgets('search action opens the search screen', (tester) async {
      Get.find<MushafSettingsController>().currentPage.value = '001';
      await tester.pumpWidget(
        const GetMaterialApp(home: ReaderPage()),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.takeException(), isNull);

      // Dismiss the beta notice first: its modal barrier would absorb
      // the appbar tap below.
      expect(find.text('نسخة تجريبية'), findsOneWidget);
      await tester.tap(find.text('فهمت'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      final searchBtn = find.byIcon(Icons.search_outlined);
      expect(searchBtn, findsOneWidget);
      await tester.tap(searchBtn);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(AyahSearchScreen), findsOneWidget);
    });
  });
}
