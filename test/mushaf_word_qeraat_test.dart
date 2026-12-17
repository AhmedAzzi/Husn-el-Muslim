import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:small_husn_muslim/features/mushaf/data/quran_store.dart';
import 'package:small_husn_muslim/features/mushaf/data/repository.dart';
import 'package:small_husn_muslim/features/mushaf/presentation/detail/word_level.dart';

// Ported from quran_app `word_qeraat_test.dart` (ProviderScope dropped).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late QuranRepository repo;
  setUpAll(() async {
    final raw = await File('assets/mushafs/warsh/data/quran_db.json')
        .readAsString();
    repo = QuranRepository.fromJson(jsonDecode(raw) as Map<String, dynamic>);
  });

  test('occLabel includes surah/ayah breakdown', () {
    final w = repo.db.words['2:2:5']!;
    expect(w.occCount, 47);
    expect(occLabel(w), 'وردت 47 مرة • في 26 سورة • 44 آية');
  });

  test('qeraatSections splits waqf/wasl', () {
    final secs = qeraatSections(repo.db.words['1:2:2']!.qeraat!);
    expect(secs.length, 2);
    expect(secs[0].title, 'عند الوقف');
    expect(secs[1].title, 'عند الوصل');
  });

  test('qeraatSpans parses @readers/text spans', () {
    final spans = qeraatSpans(
        '@السوسي عن أبي عمرو/قرأ بالإدغام الكبير.@باقي الرواة/قرؤوا بالإظهار.');
    expect(spans.length, 2);
    expect(spans[0].readers, 'السوسي عن أبي عمرو');
    expect(spans[0].text, 'قرأ بالإدغام الكبير.');
    expect(spans[1].readers, 'باقي الرواة');
    expect(spans[1].text, 'قرؤوا بالإظهار.');
  });

  test('qeraatSpans keeps plain prose and trims stray spacing', () {
    expect(qeraatSpans('لا خلاف بين القراء في هذا الموضع').length, 1);
    expect(qeraatSpans('لا خلاف بين القراء في هذا الموضع')[0].readers,
        isNull);
    final spaced = qeraatSpans('@ باقي الرواة/قرؤوا بكسر الصاد.');
    expect(spaced.length, 1);
    expect(spaced[0].readers, 'باقي الرواة');
  });

  testWidgets('Qiraat pill shows qeraat note', (tester) async {
    final word = repo.db.words['2:2:5']!;
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: WordLevel(store: MemoryQuranStore(repo), word: word))),
    );
    await tester.pump();
    expect(find.text('القراءات'), findsOneWidget);
    await tester.tap(find.text('القراءات'));
    await tester.pump();
    expect(find.text('عند الوصل'), findsOneWidget);
    expect(find.textContaining('وردت 47 مرة'), findsOneWidget);
  });

  testWidgets('reader spans render as badges without raw markup',
      (tester) async {
    final word = repo.db.words['1:2:2']!;
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: WordLevel(store: MemoryQuranStore(repo), word: word))),
    );
    await tester.pump();
    await tester.tap(find.text('القراءات'));
    await tester.pump();
    expect(find.text('السوسي عن أبي عمرو'), findsOneWidget);
    expect(find.text('باقي الرواة'), findsOneWidget);
    expect(find.textContaining('بالإدغام الكبير'), findsOneWidget);
    expect(find.textContaining('@'), findsNothing);
  });

  testWidgets('null qeraat shows unmatched note', (tester) async {
    final word = repo.db.words['11:117:2']!;
    expect(word.qeraat, isNull);
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: WordLevel(store: MemoryQuranStore(repo), word: word))),
    );
    await tester.pump();
    await tester.tap(find.text('القراءات'));
    await tester.pump();
    expect(find.textContaining('لا نظير لها'), findsOneWidget);
  });
}
