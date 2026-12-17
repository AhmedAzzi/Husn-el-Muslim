import 'package:material_ui/material_ui.dart';
import 'package:get/get.dart';

import 'package:small_husn_muslim/core/theme/husn_style.dart';
import '../../controllers/mushaf_data_controller.dart';
import '../../data/models.dart';
import '../../data/quran_store.dart';
import '../../mushaf_theme.dart';
import 'widgets.dart';

/// Page level (الصفحة): insights + full-page translation.
class PageLevel extends StatefulWidget {
  final QuranStore store;
  final AyahEntry ayah;
  const PageLevel({super.key, required this.store, required this.ayah});

  @override
  State<PageLevel> createState() => _PageLevelState();
}

class _PageLevelState extends State<PageLevel> {
  int _sub = 0;

  @override
  void initState() {
    super.initState();
    // Translation needs full ayah rows (windows carry them, but rows
    // lost to eviction refill here); the tab rebuilds on arrival.
    try {
      Get.find<MushafDataController>()
          .ensurePageDetail(widget.ayah.page ?? '');
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'صفحة ${widget.ayah.page ?? '—'}',
          style: TextStyle(
            fontFamily: HusnTheme.fontFamily,
            fontSize: 18,
            fontWeight: FontWeight.bold,
            color: isDark ? MushafColors.goldLight : HusnTheme.primary,
          ),
        ),
        const SizedBox(height: 10),
        PillBar(
          items: const ['الفوائد', 'الترجمة'],
          selected: _sub,
          onSelect: (i) => setState(() => _sub = i),
        ),
        if (_sub == 0) _fawaedBody() else _pageTranslationBody(),
      ],
    );
  }

  Widget _fawaedBody() {
    final insights = widget.store.insightsForAyah(widget.ayah);
    if (insights.isEmpty) {
      return const EmptyNote(
          'لا توجد فوائد مدونة لهذه الصفحة في قاعدة البيانات.');
    }
    return Column(
      children: [
        for (final f in insights)
          SectionCard(title: 'فائدة', child: ArabicBody(f)),
      ],
    );
  }

  Widget _pageTranslationBody() {
    final t = widget.store.pageTranslation(widget.ayah.page ?? '');
    if (t.isEmpty) {
      return const EmptyNote('لا توجد ترجمة لهذه الصفحة.');
    }
    return SectionCard(
      title: 'ترجمة الصفحة',
      child: Text(t, style: Theme.of(context).textTheme.bodyLarge),
    );
  }
}

const _surahSubs = [
  'الأسماء',
  'المقاصد',
  'الفضائل',
  'النزول',
  'العدّ',
  'إحصائيات',
];

/// Surah level (السورة): names, themes, virtues, revelation, counts, stats.
class SurahLevel extends StatefulWidget {
  final QuranStore store;
  final int surah;
  const SurahLevel({super.key, required this.store, required this.surah});

  @override
  State<SurahLevel> createState() => _SurahLevelState();
}

class _SurahLevelState extends State<SurahLevel> {
  int _sub = 0;

  @override
  Widget build(BuildContext context) {
    final name = widget.store.surahName(widget.surah);
    final d = widget.store.surahDetailOf('${widget.surah}');
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'سورة $name',
          style: TextStyle(
            fontFamily: HusnTheme.fontFamily,
            fontSize: 20,
            fontWeight: FontWeight.bold,
            color: isDark ? MushafColors.goldLight : HusnTheme.primary,
          ),
        ),
        const SizedBox(height: 10),
        PillBar(
          items: _surahSubs,
          selected: _sub,
          onSelect: (i) => setState(() => _sub = i),
        ),
        if (d == null)
          const EmptyNote('لا توجد بيانات لهذه السورة.')
        else
          _surahBody(d),
      ],
    );
  }

  Widget _surahBody(SurahDetail d) {
    switch (_surahSubs[_sub]) {
      case 'الأسماء':
        if (d.namesInfo == null) {
          return const EmptyNote('لا توجد أسماء مدونة.');
        }
        return SectionCard(
            title: 'أسماء السورة', child: ArabicBody(d.namesInfo!));
      case 'المقاصد':
        if (d.goals == null) {
          return const EmptyNote('لا توجد مقاصد مدونة.');
        }
        return SectionCard(
            title: 'مقاصد السورة', child: ArabicBody(d.goals!));
      case 'الفضائل':
        if (d.fadael == null) {
          return const EmptyNote('لا توجد فضائل مدونة.');
        }
        return SectionCard(
            title: 'فضائل السورة', child: ArabicBody(d.fadael!));
      case 'النزول':
        if (d.nuzoolInfo == null) {
          return const EmptyNote('لا توجد تفاصيل نزول.');
        }
        return SectionCard(
            title: 'نزول السورة', child: ArabicBody(d.nuzoolInfo!));
      case 'العدّ':
        if (d.ayahCount0 == null && d.ayahCount1 == null) {
          return const EmptyNote('لا توجد فروق عدّ مدونة.');
        }
        return Column(
          children: [
            if (d.ayahCount0 != null)
              SectionCard(
                  title: 'عدّ الآي (1)', child: ArabicBody(d.ayahCount0!)),
            if (d.ayahCount1 != null)
              SectionCard(
                  title: 'عدّ الآي (2)', child: ArabicBody(d.ayahCount1!)),
          ],
        );
      case 'إحصائيات':
        final st = d.stats;
        if (st.isEmpty) {
          return const EmptyNote('لا توجد إحصائيات.');
        }
        const labels = {
          'ayah_count': 'عدد الآيات',
          'word_count': 'عدد الكلمات',
          'char_count': 'عدد الحروف',
          'makki_madani': 'مكية / مدنية',
          'revelation_seq': 'ترتيب النزول',
          'surah_class': 'التصنيف',
        };
        return SectionCard(
          title: 'إحصائيات السورة',
          child: Column(
            children: [
              for (final k in labels.keys)
                if (st[k] != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(
                      mainAxisAlignment:
                          MainAxisAlignment.spaceBetween,
                      children: [
                        Text('${labels[k]}',
                            style: Theme.of(context)
                                .textTheme
                                .bodyMedium),
                        Text('${st[k]}',
                            style: Theme.of(context)
                                .textTheme
                                .bodyMedium
                                ?.copyWith(fontWeight: FontWeight.bold)),
                      ],
                    ),
                  ),
            ],
          ),
        );
      default:
        return const SizedBox.shrink();
    }
  }
}
