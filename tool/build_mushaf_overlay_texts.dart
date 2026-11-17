// Builds the compact khatma-overlay text asset from a full word
// database, so low-end devices never parse the 200+ MB file on the
// overlay path (OOM/ANR class crashes).
//
// Run once (and re-run when the database changes):
//   dart tool/build_mushaf_overlay_texts.dart
//     [--edition warsh] [--in assets/mushafs/warsh/data/quran_db.json]
//     [--out assets/mushafs/warsh/data/overlay_texts.json]
//
// Output: {format, format_version, edition, basmala,
//    texts: {stdKey: joined edition text},
//    tafsir: {stdKey: cleaned Mukhtasar gloss (capped, overlay-sized)}}
import 'dart:convert';
import 'dart:io';

/// Overlay-sized tafsir cap (also keeps Binder transactions small).
const kOverlayTafsirCap = 1200;

const kBasmalaAyah = 'بِسْمِ اللَّهِ الرَّحْمَٰنِ الرَّحِيمِ';

int _ayahKeyOrder(String k) {
  final p = k.split(':');
  if (p.length != 2) return 1 << 60;
  return (int.tryParse(p[0]) ?? 0) * 100000 + (int.tryParse(p[1]) ?? 0);
}

/// Copy of the display cleaner in lib (tool/ runs on plain `dart`, so the
/// logic is duplicated here — keep the two in sync).
String cleanTafsir(String s) {
  var out = s.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  out = out.replaceAll(RegExp(r'¬[^¥]*?(¥|$)'), '');
  for (var i = 0; i < 3; i++) {
    final next = out.replaceAllMapped(RegExp(r'\{([^{}]*)\}'), (m) {
      final inner = (m.group(1) ?? '').trim();
      if (inner.isEmpty || RegExp(r'^[\d\s]+$').hasMatch(inner)) return '';
      return inner;
    });
    if (next == out) break;
    out = next;
  }
  out = out.replaceAll(
      RegExp(r'<\s*br\s*/?\s*>', caseSensitive: false), '\n');
  out = out.replaceAll('&nbsp;', ' ');
  out = out.replaceAllMapped(RegExp(r'_([^_]+)_'), (m) => m.group(1)!);
  out = out.replaceAll(RegExp(r'\n{3,}'), '\n\n');
  out = out
      .split('\n')
      .map((line) => line.replaceAll(RegExp(r'[ \t]{2,}'), ' ').trimRight())
      .join('\n')
      .trim();
  return out;
}

String capOverlayTafsir(String s, [int cap = kOverlayTafsirCap]) {
  if (s.length <= cap) return s;
  return '${s.substring(0, cap).trimRight()}…';
}

Future<void> main(List<String> args) async {
  String opt(String name, String fallback) {
    final i = args.indexOf('--$name');
    if (i >= 0 && i + 1 < args.length) return args[i + 1];
    return fallback;
  }

  final edition = opt('edition', 'warsh');
  final inPath = opt('in', 'assets/mushafs/$edition/data/quran_db.json');
  final outPath =
      opt('out', 'assets/mushafs/$edition/data/overlay_texts.json');
  final raw = await File(inPath).readAsString();
  final doc = jsonDecode(raw) as Map<String, dynamic>;

  final ayahs = (doc['ayahs'] as Map).cast<String, dynamic>();
  // stdKey -> edition ayah keys (reading order).
  final byStd = <String, List<String>>{};
  for (final e in ayahs.entries) {
    final v = e.value as Map<String, dynamic>;
    final stdKeys = v['std_keys'];
    if (stdKeys is List) {
      for (final s in stdKeys) {
        byStd.putIfAbsent('$s', () => []).add(e.key);
      }
    }
  }
  for (final list in byStd.values) {
    list.sort((a, b) => _ayahKeyOrder(a).compareTo(_ayahKeyOrder(b)));
  }

  String wordsOf(String editionKey) {
    final a = ayahs[editionKey] as Map<String, dynamic>?;
    final w = a?['words'];
    if (w is! List) return '';
    return w.map((e) => '$e').join(' ');
  }

  final texts = <String, String>{'1:1': kBasmalaAyah};
  final tafsir = <String, String>{};
  for (final e in byStd.entries) {
    final body = [
      for (final k in e.value) wordsOf(k),
    ].where((t) => t.isNotEmpty).join(' ');
    if (body.isNotEmpty) texts[e.key] = body;
    // Short Mukhtasar gloss from the first mapped part that has one.
    for (final k in e.value) {
      final a = ayahs[k] as Map<String, dynamic>?;
      final t = a?['tafsirs'];
      String? gloss;
      if (t is Map && t['mar'] is Map && (t['mar'] as Map).isNotEmpty) {
        final first = (t['mar'] as Map).values.first;
        final cleaned = cleanTafsir('$first');
        if (cleaned.isNotEmpty) gloss = capOverlayTafsir(cleaned);
      }
      if (gloss != null) {
        tafsir[e.key] = gloss;
        break;
      }
    }
  }

  final out = {
    'format': 'mushaf-overlay-texts',
    'format_version': 1,
    'edition': edition,
    'basmala': kBasmalaAyah,
    'texts': texts,
    'tafsir': tafsir,
  };
  final encoded = jsonEncode(out);
  final outFile = File(outPath);
  await outFile.parent.create(recursive: true);
  await outFile.writeAsString(encoded);
  final inBytes = await File(inPath).length();
  stdout.writeln('overlay_texts: ${texts.length} texts, '
      '${tafsir.length} tafsirs, '
      '${encoded.length} bytes (source $inBytes bytes)');
}
