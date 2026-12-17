import 'package:material_ui/material_ui.dart';

import 'package:small_husn_muslim/core/theme/husn_style.dart';
import '../../data/arabic_norm.dart';
import '../../data/models.dart';
import '../../data/quran_store.dart';
import '../../mushaf_theme.dart';
import 'widgets.dart';

/// Tafsir source codes present in the DB, with Arabic labels.
const _tafsirLabels = {
  'mar': 'المختصر (عربي)',
  'moy': 'الميسر',
  'saa': 'السعدي',
  'men': 'المختصر (EN)',
  'katheer': 'ابن كثير',
  'baghawy': 'البغوي',
  'tabary': 'الطبري',
};

const _subs = ['التفسير', 'الترجمة', 'الإعراب', 'النزول'];

/// Ayah level (الآية): the complete verse.
class AyahLevel extends StatefulWidget {
  final QuranStore store;
  final AyahEntry ayah;
  const AyahLevel({super.key, required this.store, required this.ayah});

  @override
  State<AyahLevel> createState() => _AyahLevelState();
}

class _AyahLevelState extends State<AyahLevel> {
  int _sub = 0;
  String _tafsirSrc = 'mar';

  @override
  Widget build(BuildContext context) {
    final ayah = widget.ayah;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: isDark
                ? const Color(0xFF27222B)
                : HusnTheme.primary.withValues(alpha: 0.04),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: HusnTheme.gold.withValues(alpha: 0.4),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.store.ayahText(ayah.key),
                textDirection: TextDirection.rtl,
                style: MushafText.quran(24,
                    color: isDark ? Colors.white : MushafColors.inkDark),
              ),
              const SizedBox(height: 6),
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
                  'سورة ${widget.store.surahName(ayah.surah)}'
                  ' • الآية ${ayah.ayahApp}'
                  '${ayah.editionOnly ? '  •  آية ورشية خاصة' : ''}',
                  style: TextStyle(
                    fontFamily: HusnTheme.fontFamily,
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: isDark ? MushafColors.goldLight : HusnTheme.primary,
                  ),
                ),
              ),
            ],
          ),
        ),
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
    switch (_subs[_sub]) {
      case 'التفسير':
        return _tafsirBody();
      case 'الترجمة':
        return _translationBody();
      case 'الإعراب':
        return _irabBody();
      case 'النزول':
        return _nozoolBody();
      default:
        return const SizedBox.shrink();
    }
  }

  Widget _tafsirBody() {
    final taf = widget.ayah.tafsirs;
    if (taf.isEmpty) {
      return const EmptyNote('لا يوجد تفسير مدون لهذه الآية.');
    }
    final available =
        _tafsirLabels.keys.where((k) => taf.containsKey(k)).toList();
    if (!available.contains(_tafsirSrc)) _tafsirSrc = available.first;
    final entries = taf[_tafsirSrc]!.entries.toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 10),
        PillBar(
          items: [for (final k in available) _tafsirLabels[k]!],
          selected: available.indexOf(_tafsirSrc),
          onSelect: (i) => setState(() => _tafsirSrc = available[i]),
        ),
        for (final e in entries)
          SectionCard(
            title: 'التفسير',
            child: ArabicBody(cleanTafsir(e.value)),
          ),
      ],
    );
  }

  Widget _translationBody() {
    final men = widget.ayah.tafsirs['men'];
    if (men == null || men.isEmpty) {
      return const EmptyNote('لا توجد ترجمة إنجليزية لهذه الآية.');
    }
    return Column(
      children: [
        for (final e in men.entries)
          SectionCard(
            title: 'الترجمة الإنجليزية',
            child: Text(cleanTafsir(e.value),
                style: Theme.of(context).textTheme.bodyLarge),
          ),
      ],
    );
  }

  Widget _irabBody() {
    final parts = <String>[];
    for (final e in widget.ayah.extras.values) {
      final v = e['irab_ayah'];
      if (v != null && v.isNotEmpty) parts.add(v);
    }
    if (parts.isEmpty) {
      return const EmptyNote('لا يوجد إعراب مفصل لهذه الآية.');
    }
    return Column(
      children: [
        for (final p in parts.toSet())
          SectionCard(title: 'إعراب الآية', child: ArabicBody(p)),
      ],
    );
  }

  Widget _nozoolBody() {
    final parts = <String>[];
    for (final e in widget.ayah.extras.values) {
      final v = e['nozool'];
      if (v != null && v.isNotEmpty) parts.add(v);
    }
    if (parts.isEmpty) {
      return const EmptyNote('لم يرد سبب نزول مدون لهذه الآية.');
    }
    return Column(
      children: [
        for (final p in parts.toSet())
          SectionCard(title: 'أسباب النزول', child: ArabicBody(p)),
      ],
    );
  }
}
