import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:get/get.dart';
import 'package:just_audio/just_audio.dart';

import 'package:small_husn_muslim/core/theme/husn_style.dart';
import '../../controllers/mushaf_data_controller.dart';
import '../../controllers/mushaf_settings_controller.dart';
import '../../data/arabic_norm.dart';
import '../../data/models.dart';
import '../../data/quran_store.dart';
import '../../mushaf_theme.dart';
import 'widgets.dart';

const _subs = [
  'المعنى',
  'التصريف',
  'التجويد',
  'الإعراب',
  'القراءات',
  'English',
  'نتائج البحث',
];

/// Short occurrence summary for a word, e.g.
/// `وردت 47 مرة • في 26 سورة • 44 آية`.
/// Falls back to the count alone when the surah/ayah breakdown is missing.
String occLabel(WordEntry w) {
  final occ = w.occCount;
  if (occ == null) return '';
  final buf = StringBuffer('وردت $occ مرة');
  final s = w.occSurahs;
  final a = w.occAyahs;
  if (s != null || a != null) {
    buf.write(' •');
    if (s != null) buf.write(' في $s سورة');
    if (a != null) buf.write(' • $a آية');
  }
  return buf.toString();
}

/// Split a qeraat note into وقف/وصل sections on the
/// `---{...}---` separator. Each section body still carries the inline
/// `@readers/text` spans, parsed separately by [qeraatSpans].
List<({String title, String body})> qeraatSections(String note) {
  final sep = RegExp(r'---\s*\{([^}]*)\}\s*---');
  final matches = sep.allMatches(note).toList();
  if (matches.isEmpty) {
    final body = note.trim();
    if (body.isEmpty) return const [];
    return [(title: 'القراءات', body: body)];
  }
  final out = <({String title, String body})>[];
  final first = note.substring(0, matches.first.start).trim();
  if (first.isNotEmpty) out.add((title: 'عند الوقف', body: first));
  for (var i = 0; i < matches.length; i++) {
    final header = (matches[i].group(1) ?? '').trim();
    final end =
        i + 1 < matches.length ? matches[i + 1].start : note.length;
    final body = note.substring(matches[i].end, end).trim();
    if (body.isEmpty) continue;
    out.add((
      title: header.isEmpty ? 'القراءات' : header,
      body: body,
    ));
  }
  return out;
}

/// Split one qeraat section body into reader spans. The DB marks each
/// reading as `@readers/text`, e.g.
/// `@السوسي عن أبي عمرو/قرأ بالإدغام الكبير.@باقي الرواة/قرؤوا بالإظهار.`
/// Plain prose without `@` (e.g. `لا خلاف بين القراء في هذا الموضع`)
/// yields a single span with null readers. The split is on `@` and the
/// first `/` per span: reader names never contain `/`, while the prose
/// may, so anything after the first `/` stays verbatim.
List<({String? readers, String text})> qeraatSpans(String body) {
  if (!body.contains('@')) {
    final t = body.trim();
    if (t.isEmpty) return const [];
    return [(readers: null, text: t)];
  }
  final out = <({String? readers, String text})>[];
  final parts = body.split('@');
  if (parts[0].trim().isNotEmpty) {
    out.add((readers: null, text: parts[0].trim()));
  }
  for (var i = 1; i < parts.length; i++) {
    final chunk = parts[i].trim();
    if (chunk.isEmpty) continue;
    final slash = chunk.indexOf('/');
    if (slash < 0) {
      out.add((readers: null, text: chunk));
      continue;
    }
    final readers = chunk.substring(0, slash).trim();
    final text = chunk.substring(slash + 1).trim();
    if (readers.isEmpty) {
      if (text.isNotEmpty) out.add((readers: null, text: text));
      continue;
    }
    if (text.isEmpty) {
      out.add((readers: readers, text: ''));
      continue;
    }
    out.add((readers: readers, text: text));
  }
  return out;
}

/// Reader-span list for one qeraat section card: each `@readers/text`
/// span renders its readers as a badge with the narration below it,
/// instead of leaking the raw `@`/`/` markup. Plain spans render as
/// body text directly.
class _QeraatSpans extends StatelessWidget {
  final List<({String? readers, String text})> spans;
  const _QeraatSpans(this.spans);

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < spans.length; i++) ...[
          if (i > 0) const SizedBox(height: 10),
          if (spans[i].readers == null)
            ArabicBody(spans[i].text)
          else ...[
            Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
              decoration: BoxDecoration(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.08)
                    : HusnTheme.primary.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                spans[i].readers!,
                textDirection: TextDirection.rtl,
                style: TextStyle(
                  fontFamily: HusnTheme.fontFamily,
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  color: isDark ? MushafColors.goldLight : HusnTheme.primary,
                ),
              ),
            ),
            if (spans[i].text.isNotEmpty) ...[
              const SizedBox(height: 4),
              ArabicBody(spans[i].text),
            ],
          ],
        ],
      ],
    );
  }
}

/// Word level (الكلمة): isolates the tapped token.
class WordLevel extends StatefulWidget {
  final QuranStore store;
  final WordEntry word;
  const WordLevel({super.key, required this.store, required this.word});

  @override
  State<WordLevel> createState() => _WordLevelState();
}

class _WordLevelState extends State<WordLevel> {
  int _sub = 0;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _WordHeader(word: widget.word),
        const SizedBox(height: 10),
        PillBar(
          items: _subs,
          selected: _sub,
          onSelect: (i) => setState(() => _sub = i),
        ),
        _subBody(),
      ],
    );
  }

  Widget _subBody() {
    final w = widget.word;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final quranInk = isDark ? Colors.white : MushafColors.inkDark;
    switch (_subs[_sub]) {
      case 'المعنى':
        if (w.meaningAr == null && w.meaningEn == null) {
          return EmptyNote(_unmatchedNote(w));
        }
        return Column(
          children: [
            if (w.meaningAr != null)
              SectionCard(
                  title: 'المعنى', child: ArabicBody(w.meaningAr!)),
            if (w.root != null)
              SectionCard(
                title: 'الجذر',
                child: Text(w.root!,
                    textDirection: TextDirection.rtl,
                    style: MushafText.quran(22, color: quranInk)),
              ),
          ],
        );
      case 'التصريف':
        if (w.sarf == null) return EmptyNote(_unmatchedNote(w));
        return SectionCard(
            title: 'التصريف', child: ArabicBody(w.sarf!));
      case 'التجويد':
        final rules = _tajweedForWord(widget.store, w);
        if (rules.isEmpty) {
          return const EmptyNote('لا يوجد حكم تجويدي مدون لهذه الكلمة.');
        }
        return Column(
          children: [
            for (final n in rules)
              SectionCard(title: 'الحكم التجويدي', child: ArabicBody(n)),
          ],
        );
      case 'الإعراب':
        if (w.irab == null) return EmptyNote(_unmatchedNote(w));
        return SectionCard(
            title: 'إعراب الكلمة', child: ArabicBody(w.irab!));
      case 'القراءات':
        if (w.qeraat == null) return EmptyNote(_unmatchedNote(w));
        final secs = qeraatSections(w.qeraat!);
        if (secs.isEmpty) return EmptyNote(_unmatchedNote(w));
        return Column(
          children: [
            for (final s in secs)
              SectionCard(
                  title: s.title, child: _QeraatSpans(qeraatSpans(s.body))),
          ],
        );
      case 'English':
        if (w.meaningEn == null && w.transliteration == null) {
          return EmptyNote(_unmatchedNote(w));
        }
        return Column(
          children: [
            if (w.transliteration != null)
              SectionCard(
                title: 'Transliteration',
                child: Text(w.transliteration!,
                    style: Theme.of(context).textTheme.bodyLarge),
              ),
            if (w.meaningEn != null)
              SectionCard(
                title: 'Meaning',
                child: Text(w.meaningEn!,
                    style: Theme.of(context).textTheme.bodyLarge),
              ),
          ],
        );
      case 'نتائج البحث':
        return _Concordance(store: widget.store, word: w);
      default:
        return const SizedBox.shrink();
    }
  }

  String _unmatchedNote(WordEntry w) {
    switch (w.align.status) {
      case 'edition-only':
        return 'كلمة خاصة بهذه الطبعة (آية ورشية لا نظير لها في العدّ القياسي)؛ لا يقابلها معنى مشترك.';
      case 'unmatched':
        return 'علامة ضبط/زخرفة أو كلمة لا نظير لها في النص القياسي؛ لا يقابلها معنى.';
      default:
        return 'تعذر إسناد معنى موثوق لهذه الكلمة؛ راجع تفسير الآية.';
    }
  }
}

class _WordHeader extends StatefulWidget {
  final WordEntry word;
  const _WordHeader({required this.word});

  @override
  State<_WordHeader> createState() => _WordHeaderState();
}

class _WordHeaderState extends State<_WordHeader> {
  AudioPlayer? _player;

  @override
  void dispose() {
    _player?.dispose();
    super.dispose();
  }

  Future<void> _play() async {
    final url = widget.word.audioUrl;
    if (url == null) return;
    try {
      _player ??= AudioPlayer();
      await _player!.setUrl(url);
      await _player!.play();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر تشغيل الصوت (وضع عدم الاتصال؟)')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.word;
    final occText = w.occCount == null ? null : occLabel(w);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: isDark
            ? const Color(0xFF27222B)
            : HusnTheme.primary.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: HusnTheme.gold.withValues(alpha: 0.4),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  w.text,
                  textDirection: TextDirection.rtl,
                  style: MushafText.quran(26,
                      color: isDark ? Colors.white : MushafColors.inkDark),
                ),
                if (occText != null) const SizedBox(height: 2),
                if (occText != null)
                  Text(
                    occText,
                    style: TextStyle(
                      fontFamily: HusnTheme.fontFamily,
                      fontSize: 14,
                      color:
                          isDark ? MushafColors.goldLight : HusnTheme.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
              ],
            ),
          ),
          IconButton(
            icon: Icon(Icons.volume_up,
                color: isDark ? HusnTheme.gold : HusnTheme.primary, size: 28),
            tooltip: 'تشغيل لفظ الكلمة',
            onPressed: w.audioUrl == null ? null : _play,
          ),
        ],
      ),
    );
  }
}

class _Concordance extends StatelessWidget {
  final QuranStore store;
  final WordEntry word;
  const _Concordance({required this.store, required this.word});

  void _jumpTo(BuildContext context, ConcordanceHit h) {
    // Jump the reader to the hit's page (same pattern as the
    // surah picker): select the word so its box highlights, move
    // the page provider (the PageView syncs to it), close the
    // sheet so the page is visible.
    final settings = Get.find<MushafSettingsController>();
    settings.selectedWord.value = h.key;
    settings.selectedMarker.value = null;
    if (h.page != null) {
      settings.currentPage.value = h.page;
    }
    try {
      unawaited(
          Get.find<MushafDataController>().ensureWordVisible(h.key));
    } catch (_) {}
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final total = word.occCount;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return FutureBuilder<List<ConcordanceHit>>(
      future: store.concordanceOf(word),
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Center(child: CircularProgressIndicator()),
          );
        }
        final hits = snap.data ?? const <ConcordanceHit>[];
        return SectionCard(
          title: total != null
              ? '${word.root ?? word.text} • ${occLabel(word)}'
              : 'مواضع ورود الكلمة (${hits.length})',
          child: hits.isEmpty
              ? const Text('لا توجد مواضع مفهرسة.')
              : Column(
                  children: [
                    for (final h in hits)
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          h.ayahText,
                          textDirection: TextDirection.rtl,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: MushafText.quran(18,
                              color: isDark
                                  ? Colors.white
                                  : MushafColors.inkDark),
                        ),
                        subtitle: h.ref.isEmpty
                            ? null
                            : Text(h.ref,
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall),
                        onTap: () => _jumpTo(context, h),
                      ),
                  ],
                ),
        );
      },
    );
  }
}

/// Tajweed rules for exactly the tapped word.
///
/// The DB stores tajweed per ayah (`ayah.extras[*]['tajweed']`), with each
/// rule anchored to its words in braces, e.g.
/// `{قَالُوا إِنَّمَا} فيها مد منفصل...`. Tapping a word must show only
/// the segments citing that word — never the whole ayah note.
/// Matching uses [normalizeAr] on both sides so Warsh/Hafs orthographic
/// differences (tashkeel, alef/hamza/yeh variants) don't break it.
List<String> _tajweedForWord(QuranStore store, WordEntry w) {
  final ayah = store.ayahOf(w.ayahKey);
  if (ayah == null) return const [];
  final want = normalizeAr(w.text);
  if (want.isEmpty) return const [];
  final braceHits = <String>[];
  final plainSegs = <String>[];
  for (final e in ayah.extras.values) {
    final t = e['tajweed'];
    if (t == null || t.isEmpty) continue;
    for (final seg in _tajweedSegments(t)) {
      if (_tajweedBracesMention(seg, want)) {
        braceHits.add(seg);
      } else if (!_tajweedHasBraces(seg)) {
        plainSegs.add(seg);
      }
    }
  }
  final rawHits = braceHits.isNotEmpty
      ? braceHits
      : plainSegs.where((seg) => _tajweedWordsMention(seg, want)).toList();
  return rawHits.map(_tidyTajweedSeg).toSet().toList();
}

/// Split a tajweed note into per-rule segments: first into sentences
/// (so a rule never dangles into the next span's clause), then at the
/// braced word-spans inside each sentence. A preamble before the first
/// brace of a sentence belongs to that sentence's first segment.
List<String> _tajweedSegments(String note) {
  final segs = <String>[];
  for (final sentence in _tajweedSentences(note)) {
    final parts = sentence.split('{');
    if (parts.length == 1) {
      if (sentence.trim().isNotEmpty) segs.add(sentence.trim());
      continue;
    }
    for (var i = 1; i < parts.length; i++) {
      var seg = '{${parts[i]}'.trim();
      if (i == 1 && parts[0].trim().isNotEmpty) {
        seg = '${parts[0].trim()} $seg';
      }
      if (seg.isNotEmpty) segs.add(seg);
    }
  }
  return segs;
}

List<String> _tajweedSentences(String note) {
  final out = <String>[];
  final buf = StringBuffer();
  for (var i = 0; i < note.length; i++) {
    final ch = note[i];
    buf.write(ch);
    if (ch == '.' || ch == '!' || ch == '؟' || ch == '\n') {
      final s = buf.toString().trim();
      if (s.isNotEmpty) out.add(s);
      buf.clear();
    }
  }
  final rest = buf.toString().trim();
  if (rest.isNotEmpty) out.add(rest);
  return out;
}

/// Remove split artifacts from a displayed segment: a leading stray
/// comma, or a trailing bridge (`و`, `وكذا`) plus comma left behind when
/// the sentence continued into the next span. Never touches complete
/// clauses (terminal `.`/`!`/`؟` are kept).
String _tidyTajweedSeg(String seg) {
  var s = seg.trim().replaceFirst(RegExp(r'^[،,؛\s]+'), '');
  for (var i = 0; i < 3; i++) {
    // A bridge conjunction stands alone (`{X} ...، وكذا` / `{X} ... و`);
    // the preceding space keeps word-final و (e.g. لهو) intact.
    final t = s
        .replaceFirst(RegExp(r'\s+(وكذا،?|و)\s*$'), '')
        .trim()
        .replaceFirst(RegExp(r'[،,؛]\s*$'), '')
        .trim();
    if (t == s) break;
    s = t;
  }
  return s;
}

bool _tajweedHasBraces(String seg) => seg.contains('{') && seg.contains('}');

/// True when a braced `{span}` inside [seg] cites the tapped word.
bool _tajweedBracesMention(String seg, String want) {
  for (final m in RegExp(r'\{([^}]*)\}').allMatches(seg)) {
    for (final word in m.group(1)!.split(RegExp(r'\s+'))) {
      if (word.isNotEmpty && normalizeAr(word) == want) return true;
    }
  }
  return false;
}

/// True when braceless prose mentions the tapped word as a whole word.
/// Used only when no braced span matched anywhere (e.g. `وفي باء عقاب`).
bool _tajweedWordsMention(String seg, String want) {
  for (final word in seg.split(RegExp(r'\s+'))) {
    final n = normalizeAr(word);
    if (n.isNotEmpty && n == want) return true;
  }
  return false;
}
