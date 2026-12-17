// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../core/logic/quran_index.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/husn_style.dart';
import '../../../../core/widgets/husn_app_bar.dart';
import '../../../../core/widgets/husn_feedback_widgets.dart';
import '../controllers/ayah_search_controller.dart';
import '../controllers/mushaf_settings_controller.dart';

/// Smart offline ayah search: diacritic-insensitive full text, multi-word
/// AND with phrase-first ranking, Uthmani-tolerant skeletons, and direct
/// `surah:ayah` references. Tapping a hit jumps the reader to that page.
///
/// Always renders in the light mushaf theme (like the reader itself),
/// whatever the ambient app theme is.
class AyahSearchScreen extends StatefulWidget {
  const AyahSearchScreen({super.key, this.onPick});

  /// When set, picking a hit calls this with the edition page id instead
  /// of jumping the reader directly (embedded use).
  final void Function(String page)? onPick;

  @override
  State<AyahSearchScreen> createState() => _AyahSearchScreenState();
}

class _AyahSearchScreenState extends State<AyahSearchScreen> {
  final TextEditingController _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    ensureAyahSearchController();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _pick(AyahSearchHit h) {
    if (h.page.isEmpty) return;
    final pick = widget.onPick;
    if (pick != null) {
      pick(h.page);
    } else {
      try {
        final settings = Get.find<MushafSettingsController>();
        settings.selectedWord.value = null;
        settings.selectedMarker.value = null;
        settings.currentPage.value = h.page;
      } catch (_) {}
    }
    Get.back();
  }

  @override
  Widget build(BuildContext context) {
    final ctl = Get.find<AyahSearchController>();

    return Theme(
      data: lightTheme,
      child: Directionality(
        textDirection: TextDirection.rtl,
        child: SafeArea(
          child: Scaffold(
            appBar: HusnAppBar.back(
              titleWidget: Container(
                height: 40,
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: HusnTheme.gold.withValues(alpha: 0.4),
                  ),
                ),
                child: TextField(
                  controller: _search,
                  autofocus: true,
                  textDirection: TextDirection.rtl,
                  onChanged: ctl.setQuery,
                  textInputAction: TextInputAction.search,
                  onSubmitted: ctl.search,
                  decoration: InputDecoration(
                    hintText: 'ابحث بنص الآية أو بالرقم (2:255)',
                    hintStyle: const TextStyle(
                      fontFamily: HusnTheme.fontFamily,
                      fontSize: 15,
                      color: Colors.grey,
                    ),
                    prefixIcon: const Icon(
                      Icons.search,
                      color: HusnTheme.primary,
                    ),
                    border: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    suffixIcon: Obx(
                      () => ctl.query.value.isNotEmpty
                          ? IconButton(
                              icon: const Icon(
                                Icons.clear,
                                color: Colors.grey,
                              ),
                              onPressed: () {
                                _search.clear();
                                ctl.setQuery('');
                              },
                            )
                          : const SizedBox.shrink(),
                    ),
                  ),
                  style: const TextStyle(
                    fontFamily: HusnTheme.fontFamily,
                    fontSize: 18,
                  ),
                ),
              ),
            ),
            body: Obx(() {
              if (ctl.isLoading.value && ctl.hits.isEmpty) {
                return const HusnLoading();
              }
              if (!ctl.hasSearched.value) {
                return const Center(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: Text(
                      'ابحث بكلمة أو جملة من القرآن\nأو اكتب رقم الآية مثل 2:255',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: HusnTheme.fontFamily,
                        fontSize: 16,
                        color: Colors.grey,
                        height: 1.8,
                      ),
                    ),
                  ),
                );
              }
              if (ctl.hits.isEmpty) {
                return const HusnEmptySearch(message: 'لا توجد نتائج');
              }
              return Column(
                children: [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: HusnTheme.gold.withValues(alpha: 0.12),
                      border: Border(
                        bottom: BorderSide(
                          color: HusnTheme.gold.withValues(alpha: 0.3),
                        ),
                      ),
                    ),
                    child: Text(
                      ctl.totalCount.value >
                              AyahSearchController.resultLimit
                          ? 'عدد النتائج: ${ctl.totalCount.value} · عرض أول ${AyahSearchController.resultLimit}'
                          : 'عدد النتائج: ${ctl.totalCount.value}',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontFamily: HusnTheme.fontFamily,
                        fontSize: 14,
                        color: Colors.grey,
                      ),
                    ),
                  ),
                  Expanded(
                    child: ListView.builder(
                      itemCount: ctl.hits.length,
                      itemBuilder: (context, i) {
                        final h = ctl.hits[i];
                        final surahName =
                            QuranIndex.instance.surahMeta(h.surah)?.nameAr ??
                                '';
                        final meta = h.page.isEmpty
                            ? '$surahName · آية ${h.ayah}'
                            : '$surahName · آية ${h.ayah} · صفحة ${h.page}';
                        return Column(
                          children: [
                            ListTile(
                              title: _highlightedText(h.text, ctl.query.value),
                              subtitle: Text(
                                meta,
                                style: const TextStyle(
                                  fontFamily: HusnTheme.fontFamily,
                                ),
                              ),
                              trailing: const Icon(
                                Icons.chevron_left,
                                color: Colors.grey,
                              ),
                              onTap: h.page.isEmpty ? null : () => _pick(h),
                            ),
                            const Divider(height: 1, thickness: 0.3),
                          ],
                        );
                      },
                    ),
                  ),
                ],
              );
            }),
          ),
        ),
      ),
    );
  }

  /// Ayah text with every query word highlighted (word-level, so tashkeel
  /// never breaks the match positions). A word lights up when it matches on
  /// any search tier: exact normalized, alef-insensitive skeleton, or
  /// weak-letter skeleton (so الصلوة highlights for a الصلاة query).
  Widget _highlightedText(String text, String query) {
    final tokens = AyahSearchController.queryTokens(query).toSet();
    final skelTokens =
        AyahSearchController.skeletonTokens(query).toSet();
    final consTokens =
        AyahSearchController.consonantTokens(query).toSet();
    final words = text.split(' ');
    return RichText(
      textDirection: TextDirection.rtl,
      text: TextSpan(
        style: const TextStyle(
          fontFamily: HusnTheme.fontFamily,
          fontSize: 18,
          color: Colors.black87,
        ),
        children: [
          for (var i = 0; i < words.length; i++) ...[
            if (i > 0) const TextSpan(text: ' '),
            TextSpan(
              text: words[i],
              style: TextStyle(
                backgroundColor: _wordMatches(
                      words[i],
                      tokens,
                      skelTokens,
                      consTokens,
                    )
                    ? HusnTheme.gold.withValues(alpha: 0.35)
                    : null,
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// True when [word] matches any query token on any search tier.
  bool _wordMatches(
    String word,
    Set<String> tokens,
    Set<String> skelTokens,
    Set<String> consTokens,
  ) {
    if (tokens.isEmpty && skelTokens.isEmpty && consTokens.isEmpty) {
      return false;
    }
    final norm = AyahSearchController.normAr(word);
    if (tokens.any(norm.contains)) return true;
    final skel = AyahSearchController.skeletonAr(word);
    if (skelTokens.any(skel.contains)) return true;
    final cons = AyahSearchController.consonantAr(word);
    return consTokens.any(cons.contains);
  }
}
