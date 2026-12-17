import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:small_husn_muslim/features/mushaf/data/models.dart';
import 'package:small_husn_muslim/features/mushaf/data/quran_store.dart';
import 'package:small_husn_muslim/features/mushaf/data/repository.dart';
import 'package:small_husn_muslim/features/mushaf/presentation/detail/ayah_level.dart';

// Ported from quran_app `tafsir_clean_test.dart` (ProviderScope dropped:
// AyahLevel is a plain widget under GetX).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('braces unwrap quotes, bare numbers drop', () {
    expect(cleanTafsir('{ha mim} qal'), 'ha mim qal');
    expect(cleanTafsir('{2} text'), 'text');
    expect(cleanTafsir('a { } b'), 'a b');
  });

  test('apparatus notes strip, unclosed strips to end', () {
    expect(
      cleanTafsir('word1 ¬in (b): note.¥ word2'),
      'word1 word2',
    );
    expect(cleanTafsir('keep ¬dangling note'), 'keep');
    expect(cleanTafsir('a ¬x¥ b ¬y¥ c'), 'a b c');
  });

  test('html breaks/entities, emphasis, crlf normalize', () {
    expect(cleanTafsir('a<br>b<BR/>c'), 'a\nb\nc');
    expect(cleanTafsir('a&nbsp;<br>b'), 'a\nb');
    expect(cleanTafsir('a _emph_ b'), 'a emph b');
    expect(cleanTafsir('a\r\nb\rc'), 'a\nb\nc');
  });

  test('real katheer 1:1 cleans to readable prose', () async {
    final raw = await File('assets/mushafs/warsh/data/quran_db.json')
        .readAsString();
    final repo = QuranRepository.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    final katheer = repo.db.ayahs['1:1']!.tafsirs['katheer']!.values.first;
    final out = cleanTafsir(katheer);
    for (final bad in ['¬', '¥', '{', '}', '<br>', '&nbsp;']) {
      expect(out.contains(bad), isFalse, reason: 'leftover $bad');
    }
    expect(out, contains('السبعة على ضم الدال'));
    expect(out, contains('وهو مبتدأ وخبر'));
  });

  testWidgets('ayah tab shows cleaned tafsir, no raw markup',
      (tester) async {
    // Synthetic Ibn-Kathir-style entry: exercises the display path
    // without loading the 233 MB bundle (covered by the unit test above).
    const rawKatheer =
        '{نص الآية (2)}.\n(القراء) ¬في (ك): "note".¥ السبعة على الضم.';
    final ayah = AyahEntry(
      key: '1:1',
      surah: 1,
      ayahApp: 1,
      stdKeys: const [],
      editionOnly: false,
      extras: const {},
      wordCount: 4,
      words: const ['a', 'b'],
      tafsirs: const {
        'katheer': {'1:2': rawKatheer},
      },
    );
    final repo = QuranRepository.fromJson(const {
      'surahs': {'1': 's'},
      'ayahs': {},
      'words': {},
      'surah_detail': {},
      'page_insights': {},
      'std_pages': {},
    });
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: AyahLevel(store: MemoryQuranStore(repo), ayah: ayah))),
    );
    await tester.pump();
    expect(find.textContaining('السبعة على الضم'), findsOneWidget);
    expect(find.textContaining('¬'), findsNothing);
    expect(find.textContaining('¥'), findsNothing);
    expect(find.textContaining('{'), findsNothing);
  });
}
