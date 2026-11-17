// Builds the compact light ayah index from a full word database:
// ayah → page, surah names and ayah texts without the 200+ MB
// word-detail payload. The reader's first paint, surah jumps and
// offline search resolve from here.
//
//   dart tool/build_mushaf_ayah_index.dart
//     [--edition warsh] [--in assets/mushafs/warsh/data/quran_db.json]
//     [--out assets/mushafs/warsh/data/ayah_index.json]
//
// Output shape mirrors the Warsh reference asset:
//   {format, format_version, edition, surahs, std_pages,
//    page_insights, ornaments (full word entries), ayahs (light
//    {key, edition, surah, ayah_app, std_keys, edition_only,
//     surah_name, page, word_count, words}), words: {}, surah_detail: {}}
import 'dart:convert';
import 'dart:io';

Future<void> main(List<String> args) async {
  String opt(String name, String fallback) {
    final i = args.indexOf('--$name');
    if (i >= 0 && i + 1 < args.length) return args[i + 1];
    return fallback;
  }

  final edition = opt('edition', 'warsh');
  final inPath = opt('in', 'assets/mushafs/$edition/data/quran_db.json');
  final outPath =
      opt('out', 'assets/mushafs/$edition/data/ayah_index.json');

  final doc = jsonDecode(await File(inPath).readAsString())
      as Map<String, dynamic>;

  Map<String, dynamic> section(String k) {
    final v = doc[k];
    if (v is! Map) return {};
    return v.cast<String, dynamic>();
  }

  final ayahsSrc = section('ayahs');
  final ayahs = <String, dynamic>{};
  for (final e in ayahsSrc.entries) {
    if (e.value is! Map) continue;
    final j = (e.value as Map).cast<String, dynamic>();
    final sk = j['std_keys'];
    final w = j['words'];
    ayahs[e.key] = {
      'key': e.key,
      'edition': edition,
      'surah': j['surah'] ?? 0,
      'ayah_app': j['ayah_app'] ?? 0,
      'std_keys':
          sk is List ? sk.map((x) => '$x').toList() : const [],
      'edition_only': (j['edition_only'] ?? false) == true,
      'surah_name': j['surah_name'],
      'page': j['page'],
      'word_count': j['word_count'] ?? 0,
      'words': w is List ? w.map((x) => '$x').toList() : const [],
    };
  }

  final out = {
    'format': 'mushaf-ayah-index',
    'format_version': 1,
    'edition': edition,
    'surahs': section('surahs'),
    'std_pages': section('std_pages'),
    'page_insights': section('page_insights'),
    'ornaments': section('ornaments'),
    'ayahs': ayahs,
    'words': {},
    'surah_detail': {},
  };
  final encoded = jsonEncode(out);
  final outFile = File(outPath);
  await outFile.parent.create(recursive: true);
  await outFile.writeAsString(encoded);
  stdout.writeln('ayah_index[$edition]: ${ayahs.length} ayahs, '
      '${outFile.lengthSync()} bytes written to $outPath');
}
