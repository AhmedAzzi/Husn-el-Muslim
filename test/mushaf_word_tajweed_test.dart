import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:small_husn_muslim/features/mushaf/data/quran_store.dart';
import 'package:small_husn_muslim/features/mushaf/data/repository.dart';
import 'package:small_husn_muslim/features/mushaf/presentation/detail/word_level.dart';

// Ported from quran_app `word_tajweed_test.dart`: the tajweed sub-tab
// must show only the rules citing the tapped word, not the whole ayah
// note.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late QuranRepository repo;
  setUpAll(() async {
    final raw = await File('assets/mushafs/warsh/data/quran_db.json')
        .readAsString();
    repo = QuranRepository.fromJson(
        jsonDecode(raw) as Map<String, dynamic>);
  });

  Future<void> pumpWord(WidgetTester tester, String key) async {
    final word = repo.db.words[key]!;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: WordLevel(store: MemoryQuranStore(repo), word: word)),
      ),
    );
    await tester.pump();
    await tester.tap(find.text('التجويد'));
    await tester.pump();
  }

  testWidgets('tapped qaloo shows only its own rule', (tester) async {
    await pumpWord(tester, '2:10:8');
    expect(find.textContaining('مد منفصل'), findsOneWidget);
    // Rules for other words of the same ayah must stay hidden.
    expect(find.textContaining('إظهار لامي'), findsNothing);
    expect(find.textContaining('الأرض'), findsNothing);
  });

  testWidgets('word with no cited rule shows word-scoped empty note',
      (tester) async {
    await pumpWord(tester, '2:132:16');
    expect(
        find.text('لا يوجد حكم تجويدي مدون لهذه الكلمة.'), findsOneWidget);
  });
}
