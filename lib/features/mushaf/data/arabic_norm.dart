// Pure-Dart Arabic matching normalizer (no Flutter imports so the
// offline builder tool can use it under plain `dart run`).
// Mirrors merge_warsh_surh.normalize_ar: strip tashkeel/quranic marks,
// unify alef/hamza/yeh variants.
String normalizeAr(String s) {
  final buf = StringBuffer();
  for (final c in s.runes) {
    if (_stripped(c)) continue;
    buf.writeCharCode(_mapped(c));
  }
  return buf.toString();
}

bool _stripped(int c) =>
    (c >= 0x0610 && c <= 0x061A) ||
    (c >= 0x064B && c <= 0x065F) ||
    c == 0x0670 ||
    (c >= 0x06D6 && c <= 0x06ED) ||
    (c >= 0x08D4 && c <= 0x08FF) ||
    (c >= 0x200B && c <= 0x200F) ||
    c == 0xFEFF ||
    c == 0x0640;

int _mapped(int c) {
  switch (c) {
    case 0x0623: // أ
    case 0x0625: // إ
    case 0x0622: // آ
    case 0x0671: // ٱ
      return 0x0627; // ا
    case 0x0624: // ؤ
      return 0x0648; // و
    case 0x0626: // ئ
    case 0x0649: // ى
    case 0x06D2: // ے
    case 0x06CC: // ی
      return 0x064A; // ي
    default:
      return c;
  }
}

/// Display cleaner for bundled tafsir/translation prose.
///
/// The source DBs carry critical-edition markup that must never reach
/// the screen (all counts for the Warsh bundle):
/// * `¬...¥` manuscript/footnote apparatus — dropped entirely; a
///   dangling `¬` without `¥` drops to the end of the text.
/// * `{...}` ayah/word quotes — braces dropped, quoted text kept; bare
///   `{2}` number labels dropped whole.
/// * `<br>` + `&nbsp;` HTML remnants — breaks become newlines.
/// * `_..._` emphasis (المختصر) — underscores dropped, text kept.
/// * CRLF normalized; 3+ blank lines collapsed; double spaces left by
///   dropped spans collapsed per line.
///
/// Tajweed notes are deliberately NOT passed through here: their
/// braces anchor rules to words ([word_level] parses them structurally).
String cleanTafsir(String s) {
  var out = s.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  // Apparatus notes first (they may contain braces or html).
  out = out.replaceAll(RegExp(r'¬[^¥]*?(¥|$)'), '');
  // Quotes: loop for the rare nested braces; bare numbers dropped.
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
