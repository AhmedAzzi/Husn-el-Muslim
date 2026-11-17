// Converts one edition's full word database JSON into the queryable
// `quran.db` the app ships/queries (see mushaf_db_schema.dart).
// Runs on plain `dart run` with sqflite_common_ffi — no Flutter needed.
//
//   dart run tool/build_mushaf_db.dart
//     [--edition warsh] [--in assets/mushafs/warsh/data/quran_db.json]
//     [--out assets/mushafs/warsh/data/quran.db]
//
// Warsh reads the bundled asset. Hafs/Asbahani run the same tool against
// the review workspace sources (see quran-seg-tool) and ship the
// result as a packs/<id>.zip (`data/quran.db` + pages + small files).
import 'dart:convert';
import 'dart:io';

import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:small_husn_muslim/features/mushaf/data/arabic_norm.dart';
import 'package:small_husn_muslim/features/mushaf/data/mushaf_db.dart';

Future<void> main(List<String> args) async {
  String opt(String name, String fallback) {
    final i = args.indexOf('--$name');
    if (i >= 0 && i + 1 < args.length) return args[i + 1];
    return fallback;
  }

  final edition = opt('edition', 'warsh');
  final inPath =
      opt('in', 'assets/mushafs/$edition/data/quran_db.json');
  final outPath = opt('out', 'assets/mushafs/$edition/data/quran.db');

  final stopwatch = Stopwatch()..start();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  stdout.writeln('reading $inPath ...');
  final doc = jsonDecode(await File(inPath).readAsString())
      as Map<String, dynamic>;
  stdout.writeln(
      'parsed json in ${stopwatch.elapsedMilliseconds}ms '
      '(${(doc['ayahs'] as Map).length} ayahs, '
      '${(doc['words'] as Map).length} words)');

  final out = File(outPath).absolute;
  if (await out.exists()) await out.delete();
  await out.parent.create(recursive: true);

  final factory = databaseFactory;
  final raw = await factory.openDatabase(out.path);
  final db = MushafDb.fromDatabase(raw);
  try {
    await db.seedFromDoc(doc, edition: edition, normalize: normalizeAr);
    final ayahs = (await db.ayahsOfPage('001')).length;
    stdout.writeln(
        'seeded in ${stopwatch.elapsedMilliseconds}ms: '
        '${await db.countWords()} words, '
        '${(await db.pages()).length} pages '
        "(page 001: $ayahs ayahs)");
    stdout.writeln('vacuuming ...');
    await raw.execute('VACUUM;');
  } finally {
    await db.close();
  }
  final bytes = await out.length();
  stdout.writeln(
      'wrote ${out.path} (${(bytes / 1e6).toStringAsFixed(1)} MB) '
      'in ${stopwatch.elapsedMilliseconds}ms total');
}
