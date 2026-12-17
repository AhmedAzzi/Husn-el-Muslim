import 'package:material_ui/material_ui.dart';
import 'package:get/get.dart';

import 'package:small_husn_muslim/core/theme/husn_style.dart';
import 'package:small_husn_muslim/features/mushaf/controllers/mushaf_settings_controller.dart';
import 'package:small_husn_muslim/features/mushaf/data/quran_store.dart';
import 'package:small_husn_muslim/features/mushaf/mushaf_theme.dart';

/// Surah picker: jump straight to a surah's first mushaf page.
/// Same sheet styling as every other reader sheet (one shared theme);
/// works for every edition since page resolution comes from the
/// edition's own ayah→page map ([QuranStore.firstPageOfSurah]).
void showSurahPickerSheet(BuildContext context, QuranStore store) {
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetCtx) {
      return Directionality(
        textDirection: TextDirection.rtl,
        child: SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(sheetCtx).size.height * 0.75,
            ),
            child: _SurahBody(store: store),
          ),
        ),
      );
    },
  );
}

class _SurahBody extends StatefulWidget {
  final QuranStore store;
  const _SurahBody({required this.store});

  @override
  State<_SurahBody> createState() => _SurahBodyState();
}

class _SurahBodyState extends State<_SurahBody> {
  final _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _jump(BuildContext context, int surah) {
    final page = widget.store.firstPageOfSurah(surah);
    if (page == null) return;
    final settings = Get.find<MushafSettingsController>();
    settings.selectedWord.value = null;
    settings.selectedMarker.value = null;
    settings.currentPage.value = page;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final store = widget.store;
    final surahs = [
      for (var s = 1; s <= 114; s++)
        if (store.ayahCountOfSurah(s) > 0) s,
    ];
    final q = _query.trim();
    final shown = q.isEmpty
        ? surahs
        : surahs.where((s) {
            if ('$s'.contains(q)) return true;
            return store.surahName(s).contains(q);
          }).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Text(
            'اختر السورة',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: HusnTheme.fontFamily,
              fontSize: HusnTheme.fontSize18,
              fontWeight: FontWeight.bold,
              color: isDark ? MushafColors.goldLight : HusnTheme.primary,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: TextField(
            controller: _search,
            textDirection: TextDirection.rtl,
            decoration: const InputDecoration(
              hintText: 'ابحث بالاسم أو الرقم…',
              prefixIcon: Icon(Icons.search),
              border: OutlineInputBorder(),
              isDense: true,
            ),
            onChanged: (v) => setState(() => _query = v),
          ),
        ),
        Expanded(
          child: shown.isEmpty
              ? const Center(child: Text('لا نتائج'))
              : ListView.builder(
                  itemCount: shown.length,
                  itemBuilder: (ctx, i) {
                    final s = shown[i];
                    final page = store.firstPageOfSurah(s);
                    return ListTile(
                      leading: CircleAvatar(
                        radius: 16,
                        backgroundColor: isDark
                            ? HusnTheme.gold.withValues(alpha: 0.2)
                            : HusnTheme.primary.withValues(alpha: 0.1),
                        child: Text(
                          '$s',
                          style: TextStyle(
                            fontFamily: HusnTheme.fontFamily,
                            fontSize: 13,
                            color: isDark
                                ? MushafColors.goldLight
                                : HusnTheme.primary,
                          ),
                        ),
                      ),
                      title: Text(
                        store.surahName(s),
                        style: const TextStyle(
                          fontFamily: HusnTheme.fontFamily,
                        ),
                      ),
                      subtitle: Text(
                        '${store.ayahCountOfSurah(s)} آيات • صفحة $page',
                        style: const TextStyle(
                          fontFamily: HusnTheme.fontFamily,
                          fontSize: 12,
                        ),
                      ),
                      trailing: const Icon(Icons.chevron_left),
                      onTap: page == null ? null : () => _jump(ctx, s),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
