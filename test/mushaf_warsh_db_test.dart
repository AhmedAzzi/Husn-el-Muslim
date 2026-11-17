import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:small_husn_muslim/features/mushaf/data/mushaf_db.dart';
import 'package:small_husn_muslim/features/mushaf/data/quran_store.dart';

// Slice 6: the shipped Warsh artifact answers real reader queries.
// `quran.db` is a local derived artifact (see tool/build_mushaf_db.dart,
// untracked like its `quran_db.json` source); the suite skips where a
// fresh clone has not built it yet.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  test('warsh quran.db opens and answers reader queries', () async {
    final f = File('assets/mushafs/warsh/data/quran.db').absolute;
    if (!await f.exists()) {
      markTestSkipped('run: dart run tool/build_mushaf_db.dart');
    }
    final stopwatch = Stopwatch()..start();
    final mdb = await MushafDb.openFile(f.path, readOnly: true);
    final store = PagedQuranStore(mdb);
    await store.open();
    final openMs = stopwatch.elapsedMilliseconds;

    expect(store.pages.length, 604);
    expect(store.firstPageOfSurah(1), '001');
    expect(store.firstPageOfSurah(2), '002');
    expect(store.surahName(1), isNotEmpty);
    expect(store.ayahKeysForStd('1:2'), isNotEmpty);

    await store.ensureWindow(['020']);
    final windowMs = stopwatch.elapsedMilliseconds - openMs;
    expect(store.wordOf('2:132:2')?.text, 'أَمْ');
    expect(store.ayahText('2:132'), contains('أَمْ'));
    expect(store.wordsOfAyah('2:132'), isNotEmpty);
    expect(store.wordsOfAyah('2:132').first.startsWith('2:132:'),
        isTrue);
    await store.ensureWindow(['001']);
    expect(store.pageTranslation('001'), isNotEmpty);

    final w = store.wordOf('2:132:2')!;
    final hits = await store.concordanceOf(w);
    expect(hits.first.key, '2:132:2');
    expect(hits.first.page, '020');

    // ignore: avoid_print
    print('warsh db: open=${openMs}ms window020=${windowMs}ms');
    await store.close();
  }, timeout: const Timeout(Duration(minutes: 2)));
}
