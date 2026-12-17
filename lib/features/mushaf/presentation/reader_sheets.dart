import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:get/get.dart';

import 'package:small_husn_muslim/core/services/shared_prefs_cache.dart';
import 'package:small_husn_muslim/core/theme/husn_style.dart';
import 'package:small_husn_muslim/features/mushaf/controllers/hd_pages_controller.dart';
import 'package:small_husn_muslim/features/mushaf/controllers/mushaf_audio_controller.dart';
import 'package:small_husn_muslim/features/mushaf/controllers/mushaf_bookmark_controller.dart';
import 'package:small_husn_muslim/features/mushaf/controllers/mushaf_data_controller.dart';
import 'package:small_husn_muslim/features/mushaf/controllers/mushaf_settings_controller.dart';
import 'package:small_husn_muslim/features/mushaf/data/edition.dart';
import 'package:small_husn_muslim/features/mushaf/data/edition_reciters.dart';
import 'package:small_husn_muslim/features/mushaf/data/quran_store.dart';
import 'package:small_husn_muslim/features/mushaf/data/warsh_reciters.dart';
import 'package:small_husn_muslim/features/mushaf/mushaf_theme.dart';
import 'package:small_husn_muslim/features/mushaf/presentation/mushaf_display_widgets.dart';

/// SharedPreferences flag behind the one-time mushaf beta notice.
/// Absent (fresh installs) means "not dismissed yet" — the dialog shows.
const kMushafBetaNoticeKey = 'mushaf_beta_notice_dismissed';

/// Guards concurrent beta dialogs (IndexedStack switches never close the
/// open dialog, so a quick away-and-back must not stack a second one).
bool _betaDialogOpen = false;

/// One-time beta notice for the mushaf section: word-to-data alignment
/// may occasionally mismatch while the section is experimental.
/// Shows on every reader appearance until the user checks "don't show
/// again" and confirms — a plain close (OK / barrier) shows it again
/// next time.
Future<void> showMushafBetaDialog(BuildContext context) async {
  var dismissed = false;
  try {
    dismissed =
        SharedPrefsCache.instance.getBool(kMushafBetaNoticeKey) ?? false;
  } catch (_) {}
  if (dismissed || _betaDialogOpen || !context.mounted) return;
  _betaDialogOpen = true;
  try {
    await _showBetaDialogInner(context);
  } finally {
    _betaDialogOpen = false;
  }
}

/// Dialog content, split out so the re-entrancy guard above adds no nesting.
Future<void> _showBetaDialogInner(BuildContext context) async {
  var dontShowAgain = false;
  await showDialog<void>(
    context: context,
    builder: (dialogContext) {
      final dialogTheme = Theme.of(dialogContext).dialogTheme;
      return Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Row(
            children: [
              const Icon(Icons.science_outlined, color: Colors.amber),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'نسخة تجريبية',
                  style: dialogTheme.titleTextStyle,
                ),
              ),
            ],
          ),
          content: StatefulBuilder(
            builder: (ctx, setState) => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'قسم القرآن الكريم ما زال في المرحلة التجريبية، فقد تظهر بعض الأخطاء في مطابقة الكلمات مع بياناتها. نعمل على تحسين الدقة باستمرار.',
                  style: dialogTheme.contentTextStyle,
                ),
                const SizedBox(height: 8),
                CheckboxListTile(
                  value: dontShowAgain,
                  onChanged: (v) =>
                      setState(() => dontShowAgain = v ?? false),
                  title: Text(
                    'عدم الإظهار مرة أخرى',
                    style: const TextStyle(
                      fontFamily: HusnTheme.fontFamily,
                      fontSize: 14,
                    ),
                  ),
                  controlAffinity: ListTileControlAffinity.leading,
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                ),
              ],
            ),
          ),
          actions: [
            FilledButton(
              onPressed: () async {
                if (dontShowAgain) {
                  try {
                    await SharedPrefsCache.instance
                        .setBool(kMushafBetaNoticeKey, true);
                  } catch (_) {}
                }
                if (dialogContext.mounted) {
                  Navigator.of(dialogContext).pop();
                }
              },
              child: const Text('فهمت'),
            ),
          ],
        ),
      );
    },
  );
}

/// Super bookmark hub, mirroring Husn-el-Muslim's `mushaf_screen.dart`
/// `_showBookmarksSheet`: toggle the visible page + jump to saved pages.
void showReaderBookmarksSheet(BuildContext context) {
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
              maxHeight: MediaQuery.of(sheetCtx).size.height * 0.7,
            ),
            child: const _BookmarksBody(),
          ),
        ),
      );
    },
  );
}

class _BookmarksBody extends StatelessWidget {
  const _BookmarksBody();

  @override
  Widget build(BuildContext context) {
    final settings = Get.find<MushafSettingsController>();
    final bookmarks = Get.find<MushafBookmarkController>();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Obx(() {
      final current = settings.currentPage.value;
      final saved = bookmarks.pageBookmarkSet.contains(current);
      final ordered = bookmarks.orderedPages;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Text(
              'العلامات',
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
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: saved
                ? OutlinedButton.icon(
                    icon: const Icon(Icons.bookmark_remove_outlined),
                    label: Text(
                      'إزالة علامة الصفحة ($current)',
                      style: const TextStyle(fontFamily: HusnTheme.fontFamily),
                    ),
                    onPressed: current == null
                        ? null
                        : () => bookmarks.togglePage(current),
                  )
                : FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: HusnTheme.gold,
                      foregroundColor: HusnTheme.primaryDark,
                    ),
                    icon: const Icon(Icons.bookmark_add_outlined),
                    label: Text(
                      'حفظ الصفحة ($current)',
                      style: const TextStyle(fontFamily: HusnTheme.fontFamily),
                    ),
                    onPressed: current == null
                        ? null
                        : () => bookmarks.togglePage(current),
                  ),
          ),
          const SizedBox(height: 4),
          Expanded(
            child: ordered.isEmpty
                ? Center(
                    child: Text(
                      'لا توجد علامات بعد',
                      style: TextStyle(
                        fontFamily: HusnTheme.fontFamily,
                        color: isDark ? Colors.grey[400] : Colors.grey,
                      ),
                    ),
                  )
                : ListView.builder(
                    itemCount: ordered.length,
                    itemBuilder: (ctx, i) {
                      final page = ordered[i];
                      return Column(
                        children: [
                          ListTile(
                            leading: Icon(
                              Icons.auto_stories_outlined,
                              color: isDark
                                  ? HusnTheme.gold
                                  : HusnTheme.primary,
                            ),
                            title: Text(
                              'صفحة $page',
                              style: const TextStyle(
                                fontFamily: HusnTheme.fontFamily,
                              ),
                            ),
                            subtitle: const Text(
                              'اضغط للانتقال',
                              style: TextStyle(
                                fontFamily: HusnTheme.fontFamily,
                                fontSize: 12,
                              ),
                            ),
                            trailing: IconButton(
                              icon: const Icon(
                                Icons.delete_outline,
                                color: Colors.grey,
                              ),
                              tooltip: 'حذف',
                              onPressed: () => bookmarks.removePage(page),
                            ),
                            onTap: () {
                              Navigator.of(ctx).pop();
                              settings.currentPage.value = page;
                            },
                          ),
                          const Divider(
                            height: 1,
                            thickness: 0.3,
                            indent: 56,
                          ),
                        ],
                      );
                    },
                  ),
          ),
        ],
      );
    });
  }
}

/// Recitation dialogue for the visible page, mirroring Husn-el-Muslim's
/// surah audio sheet: shared reciter + whole-surah / page choices.
void showPageAudioSheet(
  BuildContext context,
  QuranStore store,
  String page,
) {
  // Timings load lazily: kick the fetch so the queue buttons below are
  // timed (the sheet rebuilds via the reactive timings map).
  try {
    unawaited(Get.find<MushafDataController>().ensureTimings());
  } catch (_) {}
  final ayahs = store.ayahsOfPage(page);
  final firstSurah = ayahs.isEmpty
      ? 0
      : int.tryParse(ayahs.first.split(':').first) ?? 0;
  final surahName = firstSurah > 0 ? store.surahName(firstSurah) : '';
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheetCtx) {
      return Directionality(
        textDirection: TextDirection.rtl,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  surahName.isNotEmpty
                      ? '$surahName • صفحة $page'
                      : 'صفحة $page',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontFamily: HusnTheme.fontFamily,
                    fontSize: HusnTheme.fontSize18,
                  ),
                ),
                const SizedBox(height: 4),
                Obx(() {
                  final settings = Get.find<MushafSettingsController>();
                  final ed = settings.edition.value;
                  final id = settings.reciterId.value;
                  final r = EditionReciters.ofId(ed, id);
                  final isDark =
                      Theme.of(context).brightness == Brightness.dark;
                  return ListTile(
                    leading: Icon(
                      Icons.volume_up_outlined,
                      color: isDark ? HusnTheme.gold : HusnTheme.primary,
                    ),
                    title: Text(
                      r.titleFor('ar'),
                      style: const TextStyle(
                        fontFamily: HusnTheme.fontFamily,
                      ),
                    ),
                    subtitle: Text(
                      '${ed.audioLabel} • المصحف المرتل آيةً آية',
                      style: const TextStyle(
                        fontFamily: HusnTheme.fontFamily,
                        fontSize: 12,
                      ),
                    ),
                    trailing: const Icon(Icons.chevron_left),
                    onTap: () {
                      Navigator.of(sheetCtx).pop();
                      showReciterPickerSheet(context);
                    },
                  );
                }),
                const SizedBox(height: 8),
                Obx(() {
                  final audio = Get.find<MushafAudioController>();
                  final data = Get.find<MushafDataController>();
                  final playable =
                      audio.reciter.buildUrls(1, 1).isNotEmpty;
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (!playable)
                        const Padding(
                          padding: EdgeInsets.only(bottom: 8),
                          child: Text(
                            'التلاوة الصوتية لهذه الرواية ستُضاف قريبًا',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontFamily: HusnTheme.fontFamily,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: HusnTheme.gold,
                          foregroundColor: HusnTheme.primaryDark,
                          minimumSize: const Size.fromHeight(52),
                        ),
                        icon: const Icon(Icons.playlist_play),
                        label: Text(
                          'تلاوة الصفحة كاملة (${ayahs.length} آيات)',
                          style: const TextStyle(
                            fontFamily: HusnTheme.fontFamily,
                            fontSize: 16,
                          ),
                        ),
                        onPressed: ayahs.isEmpty || !playable
                            ? null
                            : () {
                                final queue = buildWarshQueue(
                                  ayahKeys: ayahs,
                                  durations: data.timingsForReciter(
                                      audio.reciter.timesKey),
                                );
                                audio.playQueue(
                                  [
                                    for (final q in queue)
                                      QueueAya(q.surah, q.ayah, part: q.part),
                                  ],
                                  label: 'صفحة $page',
                                );
                                Navigator.of(sheetCtx).pop();
                              },
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.play_circle_outline),
                        label: Text(
                          firstSurah > 0
                              ? 'تلاوة $surahName كاملة'
                              : 'تلاوة السورة كاملة',
                          style:
                              const TextStyle(fontFamily: HusnTheme.fontFamily),
                        ),
                        onPressed: firstSurah <= 0 || !playable
                            ? null
                            : () {
                                final surahAyahs =
                                    store.ayahKeysOfSurah(firstSurah);
                                final queue = buildWarshQueue(
                                  ayahKeys: surahAyahs,
                                  durations: data.timingsForReciter(
                                      audio.reciter.timesKey),
                                );
                                audio.playQueue(
                                  [
                                    for (final q in queue)
                                      QueueAya(q.surah, q.ayah, part: q.part),
                                  ],
                                  label: surahName,
                                );
                                Navigator.of(sheetCtx).pop();
                              },
                      ),
                    ],
                  );
                }),
              ],
            ),
          ),
        ),
      );
    },
  );
}

/// Shared reciter picker (same list Khatma-style flows use).
void showReciterPickerSheet(BuildContext context) {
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
              maxHeight: MediaQuery.of(sheetCtx).size.height * 0.6,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                  child: Text(
                    'اختر القارئ',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: HusnTheme.fontFamily,
                      fontSize: HusnTheme.fontSize18,
                      fontWeight: FontWeight.bold,
                      color: Theme.of(sheetCtx).brightness == Brightness.dark
                          ? MushafColors.goldLight
                          : HusnTheme.primary,
                    ),
                  ),
                ),
                Expanded(
                  child: Obx(() {
                    final settings = Get.find<MushafSettingsController>();
                    final ed = settings.edition.value;
                    final reciters = EditionReciters.of(ed);
                    final selected = settings.reciterId.value;
                    final isDark =
                        Theme.of(context).brightness == Brightness.dark;
                    return ListView.builder(
                      itemCount: reciters.length,
                      itemBuilder: (ctx, i) {
                        final r = reciters[i];
                        final isSel =
                            r.id == selected || (selected.isEmpty && i == 0);
                        return ListTile(
                          leading: Icon(
                            Icons.person_outline,
                            color: isSel
                                ? HusnTheme.gold
                                : (isDark
                                    ? MushafColors.goldLight
                                    : HusnTheme.primary),
                          ),
                          title: Text(
                            r.titleFor('ar'),
                            style: const TextStyle(
                              fontFamily: HusnTheme.fontFamily,
                            ),
                          ),
                          subtitle: Text(
                            ed.audioLabel,
                            style: const TextStyle(
                              fontFamily: HusnTheme.fontFamily,
                              fontSize: 12,
                            ),
                          ),
                          trailing: isSel
                              ? Icon(
                                  Icons.radio_button_checked,
                                  color: isDark
                                      ? HusnTheme.gold
                                      : HusnTheme.primary,
                                )
                              : null,
                          onTap: () {
                            settings.selectReciter(r.id);
                            Navigator.of(sheetCtx).pop();
                          },
                        );
                      },
                    );
                  }),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

/// HD page manager, mirroring the Warsh APK's HD dialog + delete action:
/// download the sharper scans once, toggle their use, delete to reclaim
/// space. Segmentation is never touched — only the image source swaps.
void showHdPagesSheet(BuildContext context) {
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetCtx) {
      return Directionality(
        textDirection: TextDirection.rtl,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'صفحات عالية الدقة',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: HusnTheme.fontFamily,
                    fontSize: HusnTheme.fontSize18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'نفس التقسيم الحالي — تُستبدل الصور فقط بدقة أعلى',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: HusnTheme.fontFamily,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 8),
                Obx(() {
                  final settings = Get.find<MushafSettingsController>();
                  final hd = Get.find<HdPagesController>();
                  hd.version.value;
                  final ed = settings.edition.value;
                  final st = hd.stateFor(ed);
                  final mb = (st.bytesDone / 1048576).toStringAsFixed(1);
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text(
                          'استخدام الصفحات عالية الدقة',
                          style: TextStyle(
                            fontFamily: HusnTheme.fontFamily,
                          ),
                        ),
                        subtitle: Text(
                          st.cached.isEmpty
                              ? 'لم تُنزّل أي صفحة بعد'
                              : 'المحفوظ: ${st.cached.length} / $kHdPageCount',
                          style: const TextStyle(
                            fontFamily: HusnTheme.fontFamily,
                            fontSize: 12,
                          ),
                        ),
                        value: st.useHd,
                        onChanged: (v) => hd.setUseHd(ed, v),
                      ),
                      if (st.downloading) ...[
                        const SizedBox(height: 4),
                        LinearProgressIndicator(
                          value:
                              st.total > 0 ? st.done / st.total : null,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'تنزيل ${st.done} / ${st.total} (≈ $mb MB)',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontFamily: HusnTheme.fontFamily,
                            fontSize: 13,
                          ),
                        ),
                      ],
                      if (st.error != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            st.error!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontFamily: HusnTheme.fontFamily,
                              fontSize: 13,
                              color: Colors.red,
                            ),
                          ),
                        ),
                      const SizedBox(height: 8),
                      if (st.downloading)
                        OutlinedButton.icon(
                          icon: const Icon(Icons.stop_circle_outlined),
                          label: const Text(
                            'إيقاف التنزيل',
                            style: TextStyle(
                              fontFamily: HusnTheme.fontFamily,
                            ),
                          ),
                          onPressed: () => hd.cancel(ed),
                        )
                      else
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: HusnTheme.gold,
                            foregroundColor: HusnTheme.primaryDark,
                            minimumSize: const Size.fromHeight(52),
                          ),
                          icon: const Icon(Icons.download_outlined),
                          label: Text(
                            st.cached.isEmpty
                                ? 'تنزيل الصفحات ($kHdPageCount)'
                                : 'إكمال التنزيل (${kHdPageCount - st.cached.length} متبقية)',
                            style: const TextStyle(
                              fontFamily: HusnTheme.fontFamily,
                              fontSize: 16,
                            ),
                          ),
                          onPressed: () => hd.downloadMissing(ed),
                        ),
                      if (st.cached.isNotEmpty && !st.downloading) ...[
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          icon: const Icon(Icons.delete_outline),
                          label: const Text(
                            'حذف الصفحات المحفوظة',
                            style: TextStyle(
                              fontFamily: HusnTheme.fontFamily,
                            ),
                          ),
                          onPressed: () => hd.clearCache(ed),
                        ),
                      ],
                    ],
                  );
                }),
              ],
            ),
          ),
        ),
      );
    },
  );
}

/// Reader display quick sheet: theme switcher (light / night) +
/// brightness reducer slider. Opened from the reader app bar so the user
/// can tune the paper without leaving the page.
void showMushafDisplaySheet(BuildContext context) {
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheetCtx) {
      return Directionality(
        textDirection: TextDirection.rtl,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'مظهر المصحف',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: HusnTheme.fontFamily,
                    fontSize: HusnTheme.fontSize18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'اختر لون الورق وخفّض السطوع للقراءة الليلية',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: HusnTheme.fontFamily,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 12),
                const MushafThemePicker(),
                const SizedBox(height: 12),
                const MushafDimSlider(),
              ],
            ),
          ),
        ),
      );
    },
  );
}
