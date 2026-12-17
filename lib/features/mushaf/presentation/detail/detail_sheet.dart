import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import 'package:small_husn_muslim/core/theme/husn_style.dart';
import '../../controllers/mushaf_bookmark_controller.dart';
import '../../controllers/mushaf_data_controller.dart';
import '../../controllers/mushaf_settings_controller.dart';
import '../../data/quran_store.dart';
import '../../mushaf_theme.dart';
import 'ayah_level.dart';
import 'page_surah_level.dart';
import 'word_level.dart';

const _tabs = ['الكلمة', 'الآية', 'الصفحة', 'السورة'];

/// Four-tier word-tap dialog, styled like Husn-el-Muslim's WordDetailDialog.
///
/// Centered [Dialog] (not a bottom sheet): a slim top bar with bookmark
/// and X-close actions, a pill [TabBar] with gradient indicator (no
/// header — the word and its data already display inside the tabs),
/// tabbed content, and a footer row with the previous/next word arrows
/// at opposite ends plus share grouped in the middle.
/// [initialTab] selects the opening tab (0=الكلمة default).
class DetailSheet extends StatefulWidget {
  final int initialTab;
  const DetailSheet({super.key, this.initialTab = 0});

  @override
  State<DetailSheet> createState() => _DetailSheetState();
}

class _DetailSheetState extends State<DetailSheet>
    with SingleTickerProviderStateMixin {
  late final TabController _tab;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialTab >= 0 && widget.initialTab < _tabs.length
        ? widget.initialTab
        : 0;
    _tab = TabController(
        length: _tabs.length, vsync: this, initialIndex: initial);
  }

  @override
  void dispose() {
    _tab.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Dialog(
      backgroundColor: isDark ? MushafColors.darkSurface : Colors.white,
      shape: const RoundedRectangleBorder(),
      insetPadding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
      elevation: 12,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380, maxHeight: 640),
        child: Directionality(
          textDirection: TextDirection.rtl,
          child: Obx(() {
            final data = Get.find<MushafDataController>();
            final store = data.store.value;
            final err = data.storeError.value;
            // Touch the window generation so arrow-walk payload arrivals
            // rebuild the sheet (spinner → content).
            data.storeVersion.value;
            if (store == null) {
              if (err != null) {
                return SizedBox(
                  height: 200,
                  child: Center(child: Text('تعذر التحميل: $err')),
                );
              }
              return const SizedBox(
                height: 200,
                child: Center(
                  child:
                      CircularProgressIndicator(color: HusnTheme.primary),
                ),
              );
            }
            return _body(context, store, isDark);
          }),
        ),
      ),
    );
  }

  Widget _body(
      BuildContext context, QuranStore store, bool isDark) {
    return Obx(() {
      final data = Get.find<MushafDataController>();
      final key = Get.find<MushafSettingsController>().selectedWord.value;
      // Paged shells resolve taps instantly; pull the full payload row
      // (meanings, sarf, irab) so the tabs below render complete data.
      // No-op when cached or on memory stores.
      if (key != null &&
          store is PagedQuranStore &&
          !store.isWordReady(key)) {
        try {
          unawaited(data.ensureWordVisible(key));
        } catch (_) {}
      }
      final word = key == null ? null : store.wordOf(key);
      if (word == null) {
        // Arrow-walked (or early-tapped) word whose payload window is
        // still loading: progress, not a dead end.
        if (key != null && data.windowLoading.value) {
          return const SizedBox(
            height: 200,
            child: Center(
              child: CircularProgressIndicator(color: HusnTheme.primary),
            ),
          );
        }
        return const SizedBox(
          height: 200,
          child: Center(child: Text('اختر كلمة من المصحف')),
        );
      }
      // Shell cached but payload still fetching: progress while the
      // fetch is in flight; the tabs fill in on arrival (storeVersion
      // rebuilds this Obx).
      final ready = store is! PagedQuranStore || store.isWordReady(key!);
      if (!ready && data.windowLoading.value) {
        return const SizedBox(
          height: 200,
          child: Center(
            child: CircularProgressIndicator(color: HusnTheme.primary),
          ),
        );
      }
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _TopBar(wordKey: word.key),
          SizedBox(
            height: 44,
            child: TabBar(
              controller: _tab,
              isScrollable: true,
              tabAlignment: TabAlignment.center,
              dividerColor: Colors.transparent,
              labelPadding: const EdgeInsets.symmetric(horizontal: 16),
              indicatorPadding: const EdgeInsets.symmetric(vertical: 5),
              overlayColor:
                  const WidgetStatePropertyAll(Colors.transparent),
              splashFactory: NoSplash.splashFactory,
              indicator: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                gradient: const LinearGradient(
                  colors: [HusnTheme.primary, HusnTheme.primaryDark],
                ),
              ),
              indicatorSize: TabBarIndicatorSize.tab,
              labelColor: Colors.white,
              unselectedLabelColor:
                  isDark ? Colors.grey[400] : HusnTheme.primary,
              labelStyle: const TextStyle(
                fontFamily: HusnTheme.fontFamily,
                fontWeight: FontWeight.bold,
                fontSize: 14,
              ),
              unselectedLabelStyle: const TextStyle(
                fontFamily: HusnTheme.fontFamily,
                fontSize: 14,
              ),
              tabs: [for (final t in _tabs) Tab(text: t)],
              onTap: (_) => setState(() {}),
            ),
          ),
          Flexible(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 2, 14, 2),
              child: TabBarView(
                controller: _tab,
                children: [
                  for (var i = 0; i < _tabs.length; i++)
                    SingleChildScrollView(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: _tabBodyFor(store, word.key, i),
                    ),
                ],
              ),
            ),
          ),
          _Footer(
            store: store,
            wordKey: word.key,
          ),
        ],
      );
    });
  }

  Widget _tabBodyFor(QuranStore store, String wordKey, int index) {
    final word = store.wordOf(wordKey);
    if (word == null) return const SizedBox.shrink();
    final ayah = store.ayahOf(word.ayahKey);
    switch (_tabs[index]) {
      case 'الكلمة':
        return WordLevel(store: store, word: word);
      case 'الآية':
        if (ayah == null) return const SizedBox.shrink();
        return AyahLevel(store: store, ayah: ayah);
      case 'الصفحة':
        if (ayah == null) return const SizedBox.shrink();
        return PageLevel(store: store, ayah: ayah);
      case 'السورة':
        return SurahLevel(store: store, surah: word.surah);
      default:
        return const SizedBox.shrink();
    }
  }
}

/// Shared shell for the dialog's top and bottom bars: same app-bar
/// background (theme color + cover image) and same padding, so both
/// bars render at the same size. Bar content must use the same icon
/// size to keep the heights identical.
class _BarShell extends StatelessWidget {
  final Widget child;
  const _BarShell({required this.child});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final bg = theme.appBarTheme.backgroundColor ??
        (isDark ? HusnTheme.scaffoldDark : HusnTheme.primary);
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: bg,
        image: const DecorationImage(
          image: AssetImage(HusnTheme.appBarBG),
          fit: BoxFit.cover,
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      child: child,
    );
  }
}

/// Shared bar button: slim 32px touch target with the icon centered
/// in it, so both bars stay compact yet identical in height.
class _BarButton extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String tooltip;
  final VoidCallback? onPressed;
  const _BarButton({
    required this.icon,
    required this.color,
    required this.tooltip,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return IconButton(
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
      visualDensity: VisualDensity.compact,
      onPressed: onPressed,
      icon: Icon(icon, color: color, size: 20),
      tooltip: tooltip,
    );
  }
}

/// Top bar: bookmark toggle on one end, X-close on the other.
/// Shared by every tab — the word itself lives inside the tab content.
class _TopBar extends StatelessWidget {
  final String wordKey;
  const _TopBar({required this.wordKey});

  @override
  Widget build(BuildContext context) {
    final bookmarks = Get.find<MushafBookmarkController>();
    return _BarShell(
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Obx(() {
            final saved = bookmarks.isWordSaved(wordKey);
            return _BarButton(
              icon: saved ? Icons.bookmark : Icons.bookmark_add_outlined,
              color: saved ? HusnTheme.gold : Colors.white,
              tooltip: saved ? 'محفوظة' : 'حفظ فائدة',
              onPressed: () => bookmarks.toggleWord(wordKey),
            );
          }),
          _BarButton(
            icon: Icons.close,
            color: Colors.white,
            tooltip: 'إغلاق',
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
  }
}

class _Footer extends StatelessWidget {
  final QuranStore store;
  final String wordKey;
  const _Footer({
    required this.store,
    required this.wordKey,
  });

  void _goTo(BuildContext context, String target) {
    final settings = Get.find<MushafSettingsController>();
    settings.selectedWord.value = target;
    try {
      unawaited(Get.find<MushafDataController>().ensureWordVisible(target));
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final prev = store.prevKey(wordKey);
    final next = store.nextKey(wordKey);
    // Cross-ayah arrow across a window edge: the neighbor list is not
    // cached yet — pull it so the arrow enables on arrival.
    if (store is PagedQuranStore && (prev == null || next == null)) {
      try {
        unawaited(
            Get.find<MushafDataController>().ensureNeighborsOf(wordKey));
      } catch (_) {}
    }
    return _BarShell(
      // Single row: previous-word arrow on one end, next-word arrow on
      // the opposite end, share grouped in the middle. Bookmark and
      // close live in the top bar.
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          _BarButton(
            icon: Icons.arrow_back,
            color: Colors.white,
            tooltip: 'الكلمة السابقة',
            onPressed:
                prev == null ? null : () => _goTo(context, prev),
          ),
          _BarButton(
            icon: Icons.share,
            color: Colors.white,
            tooltip: 'نسخ النص للمشاركة',
            onPressed: () {
              final w = store.wordOf(wordKey);
              if (w == null) return;
              final text =
                  '${w.text}\n${w.meaningAr ?? w.meaningEn ?? ''}\n${store.ayahText(w.ayahKey)}';
              Clipboard.setData(
                  ClipboardData(text: text.trim()));
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('تم نسخ النص')),
              );
            },
          ),
          _BarButton(
            icon: Icons.arrow_forward,
            color: Colors.white,
            tooltip: 'الكلمة التالية',
            onPressed:
                next == null ? null : () => _goTo(context, next),
          ),
        ],
      ),
    );
  }
}
