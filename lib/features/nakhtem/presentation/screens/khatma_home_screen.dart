import 'package:material_ui/material_ui.dart';
import 'package:get/get.dart';

import '../../../../core/logic/quran_index.dart';
import '../../../../core/l10n/l10n.dart';
import '../../../../core/theme/husn_style.dart';
import '../../../../core/widgets/app_drawer.dart';
import '../../../../core/widgets/app_feedback.dart';
import '../../../../core/widgets/husn_app_bar.dart';
import '../../../../core/widgets/settings_widgets.dart';
import '../../../prayer_times/services/prayer_notification_helper.dart';
import '../../domain/services/reading_service.dart';
import '../controllers/nakhtem_controller.dart';
import '../controllers/nakhtem_settings_controller.dart';
import '../controllers/statistics_controller.dart';

/// Asks for confirmation, then wipes all khatma progress (khatmas, reading
/// events, saved position, overlay) and refreshes statistics.
/// Khatma *settings* (reciter, edition, display flags) are kept.
/// Returns true when a reset was performed.
Future<bool> confirmAndResetKhatma(BuildContext context) async {
  final confirmed = await AppFeedback.confirmDestructive(
    context,
    title: 'إعادة تعيين الختمة؟',
    content:
        'سيتم مسح كل تقدم الختمة نهائياً (الختمات وسجل القراءة والموضع المحفوظ). لا يمكن التراجع.',
    confirmLabel: 'مسح التقدم',
    cancelLabel: 'إلغاء',
  );
  if (!confirmed) return false;
  await Get.find<NakhtemController>().resetAllProgress();
  try {
    await Get.find<StatisticsController>().refresh();
  } catch (_) {}
  if (context.mounted) {
    AppFeedback.snack(context, 'تم مسح تقدم الختمة');
  }
  return true;
}

class KhatmaHomeScreen extends StatefulWidget {
  const KhatmaHomeScreen({super.key});

  @override
  State<KhatmaHomeScreen> createState() => _KhatmaHomeScreenState();
}

class _KhatmaHomeScreenState extends State<KhatmaHomeScreen> {
  int _selectedSurah = 1;
  int _selectedAyah = 1;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _syncSelectorsFromProgress();
      _maybeShowDailySummary();
    });
  }

  /// Aligns the surah/ayah selectors with the actual reading position, so
  /// the home screen always guides from where the user really is.
  void _syncSelectorsFromProgress() {
    try {
      final ctl = Get.find<NakhtemController>();
      final idx = ctl.progress.value?.currentGlobalAyah ??
          ctl.khatma.value?.currentGlobalAyah ??
          0;
      if (!mounted) return;
      if (idx <= 0) {
        setState(() {
          _selectedSurah = 1;
          _selectedAyah = 1;
        });
        return;
      }
      final loc = QuranIndex.instance.locationOf(idx);
      if (loc == null) return;
      setState(() {
        _selectedSurah = loc.surah;
        _selectedAyah = loc.ayah;
      });
    } catch (_) {}
  }

  /// Applies a manual selector change to the live khatma position (no-op
  /// when no khatma is active — the selectors are then only the start point).
  Future<void> _applySelectorPosition() async {
    final ctl = Get.find<NakhtemController>();
    if (ctl.khatma.value == null) return;
    final globalIndex =
        QuranIndex.instance.globalIndex(_selectedSurah, _selectedAyah);
    if (globalIndex == null || !mounted) return;
    final ok = await ctl.moveTo(globalIndex);
    if (!mounted) return;
    final surahName =
        QuranIndex.instance.surahMeta(_selectedSurah)?.nameAr ?? '';
    AppFeedback.getSnack(
      ok ? 'تم الانتقال' : 'تعذّر الانتقال',
      ok ? 'سورة $surahName • آية $_selectedAyah' : 'حاول مرة أخرى',
      type: ok ? AppFeedbackType.success : AppFeedbackType.error,
      duration: const Duration(seconds: 2),
    );
  }

  /// End-of-day reading summary: once per day, only when the setting is on
  /// and something was actually read today. Stamps the date first so a
  /// rebuild can never double-show it.
  Future<void> _maybeShowDailySummary() async {
    try {
      final ctl = Get.find<NakhtemController>();
      final statsCtl = Get.find<StatisticsController>();
      final settingsCtl = Get.find<NakhtemSettingsController>();
      if (!settingsCtl.settings.value.showDailySummary) return;
      await statsCtl.refresh();
      if (!mounted) return;
      final today = statsCtl.todayCount.value;
      if (today <= 0) return;
      final progress = ctl.progress.value;
      if (progress == null) return;
      final now = DateTime.now();
      final todayDate = DateTime(now.year, now.month, now.day);
      final last = progress.lastSummaryDate;
      if (last != null &&
          DateTime(last.year, last.month, last.day) == todayDate) {
        return;
      }
      final stamped = progress.copyWith(lastSummaryDate: todayDate);
      try {
        await Get.find<ReadingService>().saveProgress(stamped);
      } catch (_) {}
      ctl.progress.value = stamped;
      if (!mounted) return;
      _showDailySummarySheet(today, progress.versesRead);
    } catch (_) {
      // best effort only — never break the home screen
    }
  }

  void _showDailySummarySheet(int today, int total) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    showModalBottomSheet<void>(
      context: context,
      // Single handle only: the content below draws its own pill.
      // Without this the app theme adds a second handle above it.
      showDragHandle: false,
      clipBehavior: Clip.antiAlias,
      isScrollControlled: true,
      builder: (_) => Directionality(
        textDirection: TextDirection.rtl,
        child: Container(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E1E28) : Colors.white,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                key: const ValueKey('sheet_drag_handle'),
                width: 42,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.grey.withValues(alpha: 0.3),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 16),
              const Icon(
                Icons.menu_book_outlined,
                size: 42,
                color: HusnTheme.gold,
              ),
              const SizedBox(height: 4),
              const Text(
                'ملخص اليوم',
                style: TextStyle(
                  fontFamily: HusnTheme.fontFamily,
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 12),
              _summaryRow('آيات قرأتها اليوم', '$today'),
              const SizedBox(height: 8),
              _summaryRow('مجموع الآيات منذ البدء', '$total'),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: HusnTheme.gold,
                    foregroundColor: HusnTheme.primaryDark,
                    minimumSize: const Size.fromHeight(50),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: () => Get.back(),
                  child: const Text(
                    'تقبل الله',
                    style: TextStyle(
                      fontFamily: HusnTheme.fontFamily,
                      fontSize: 17,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _summaryRow(String label, String value) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: HusnTheme.primary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: HusnTheme.primary.withValues(alpha: 0.2),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(
                fontFamily: HusnTheme.fontFamily,
                fontSize: 16,
              ),
            ),
          ),
          Text(
            value,
            style: const TextStyle(
              fontFamily: HusnTheme.fontFamily,
              fontSize: 22,
              fontWeight: FontWeight.bold,
              color: HusnTheme.primary,
            ),
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------------
  // Calm, app-consistent layout: standard section headers + cards, one
  // switch for the overlay, plain numbers for stats. No gradients, no
  // ornaments — the page looks like the rest of the app.
  // ------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final ctl = Get.find<NakhtemController>();
    final statsCtl = Get.find<StatisticsController>();
    final settingsCtl = Get.find<NakhtemSettingsController>();
    final l = L10n.of(khatmaLang());

    return Directionality(
      textDirection: TextDirection.rtl,
      child: SafeArea(
        child: Scaffold(
          drawer: const AppDrawer(),
          appBar: HusnAppBar(title: l.t('app_name')),
          body: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 30),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _progressSection(context, ctl),
                _positionSection(context, ctl, settingsCtl),
                _overlaySection(context, ctl, settingsCtl),
                _statsSection(context, statsCtl),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Current position + completion bar in a plain app card.
  Widget _progressSection(BuildContext context, NakhtemController ctl) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SettingsWidgets.buildSectionHeader(
          context: context,
          title: 'الختمة الحالية',
          icon: Icons.auto_stories_outlined,
          color: HusnTheme.gold,
        ),
        SettingsWidgets.buildCardContainer(
          context: context,
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Obx(() {
                final k = ctl.khatma.value;
                if (k == null) {
                  return const Text(
                    'لا توجد ختمة بعد — اختر سورة وآية بالأسفل وفعّل الآية العائمة لبدء أول ختمة.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: HusnTheme.fontFamily,
                      fontSize: 14,
                    ),
                  );
                }
                final total = QuranIndex.instance.totalAyahs;
                final done = k.versesRead.clamp(0, total);
                final pct = total == 0 ? 0.0 : done / total;
                final idx = ctl.progress.value?.currentGlobalAyah ??
                    k.currentGlobalAyah;
                final loc = QuranIndex.instance.locationOf(idx);
                final surahName = loc == null
                    ? ''
                    : (QuranIndex.instance.surahMeta(loc.surah)?.nameAr ?? '');
                final posLabel = loc == null
                    ? 'سورة $surahName'
                    : 'سورة $surahName • آية ${loc.ayah}';
                final dark = Theme.of(context).brightness == Brightness.dark;
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      posLabel,
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: HusnTheme.fontFamily,
                        fontSize: 19,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'آية $done من $total',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: HusnTheme.fontFamily,
                        fontSize: 13,
                        color: dark ? Colors.white60 : Colors.black54,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: LinearProgressIndicator(
                              value: pct,
                              minHeight: 7,
                              backgroundColor: dark
                                  ? Colors.white10
                                  : Colors.black.withValues(alpha: 0.07),
                              valueColor: const AlwaysStoppedAnimation<Color>(
                                HusnTheme.gold,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          '${(pct * 100).toStringAsFixed(1)}%',
                          style: const TextStyle(
                            fontFamily: HusnTheme.fontFamily,
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            color: HusnTheme.gold,
                          ),
                        ),
                      ],
                    ),
                  ],
                );
              }),
            ),
          ],
        ),
      ],
    );
  }

  /// Surah / ayah / reciter pickers in a plain app card.
  Widget _positionSection(
    BuildContext context,
    NakhtemController ctl,
    NakhtemSettingsController settingsCtl,
  ) {
    final index = QuranIndex.instance;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SettingsWidgets.buildSectionHeader(
          context: context,
          title: 'موضع القراءة',
          icon: Icons.bookmark_outline,
          color: HusnTheme.gold,
        ),
        SettingsWidgets.buildCardContainer(
          context: context,
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(
                        flex: 5,
                        child: _chooserField(
                          label: 'السورة',
                          value:
                              '${index.surahMeta(_selectedSurah)!.number}. ${index.surahMeta(_selectedSurah)!.nameAr}',
                          onTap: _chooseSurah,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 3,
                        child: _chooserField(
                          label: 'الآية',
                          value: '$_selectedAyah',
                          onTap: _chooseAyah,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Obx(() {
                    final selectedId =
                        settingsCtl.settings.value.khatmaReciterId;
                    String? currentName;
                    for (final r in settingsCtl.reciters) {
                      if (r.id == selectedId) {
                        currentName = r.titleFor(khatmaLang());
                        break;
                      }
                    }
                    return _chooserField(
                      label: 'القارئ',
                      value: currentName ?? 'اختر القارئ',
                      onTap: () => _chooseReciter(ctl, settingsCtl),
                    );
                  }),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// Overlay on/off as a standard app switch. Turning it on creates the
  /// khatma first when none exists, then shows the ayah over other apps.
  Widget _overlaySection(
    BuildContext context,
    NakhtemController ctl,
    NakhtemSettingsController settingsCtl,
  ) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SettingsWidgets.buildSectionHeader(
          context: context,
          title: 'الآية العائمة',
          icon: Icons.layers_outlined,
          color: HusnTheme.gold,
        ),
        Obx(() {
          final hasKhatma = ctl.khatma.value != null;
          final enabled = settingsCtl.settings.value.overlayEnabled;
          return SettingsWidgets.buildCardContainer(
            context: context,
            children: [
              SettingsWidgets.buildSwitchTile(
                context: context,
                title: 'إظهار الآية فوق التطبيقات',
                subtitle: !hasKhatma
                    ? 'شغّلها لبدء الختمة وعرض الآية'
                    : enabled
                        ? 'تظهر الآية عند فتح الهاتف'
                        : 'متوقفة مؤقتاً',
                icon: Icons.layers_outlined,
                iconColor: HusnTheme.gold,
                value: hasKhatma && enabled,
                onChanged: (v) => v
                    ? _enableOverlay(ctl, settingsCtl)
                    : _disableOverlay(ctl, settingsCtl),
              ),
            ],
          );
        }),
      ],
    );
  }

  /// Reading counters in a plain app card.
  Widget _statsSection(BuildContext context, StatisticsController statsCtl) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SettingsWidgets.buildSectionHeader(
          context: context,
          title: 'إحصائيات القراءة',
          icon: Icons.bar_chart_outlined,
          color: HusnTheme.gold,
        ),
        SettingsWidgets.buildCardContainer(
          context: context,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              child: Obx(() {
                final cum = statsCtl.cumulative.value;
                final items = [
                  ('اليوم', '${statsCtl.todayCount.value}'),
                  ('الأسبوع', '${statsCtl.weekCount.value}'),
                  ('الشهر', '${statsCtl.monthCount.value}'),
                  ('الإجمالي', '${cum?.totalVerses ?? 0}'),
                ];
                Widget cell(int i) {
                  return Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          items[i].$2,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: HusnTheme.fontFamily,
                            fontSize: 19,
                            fontWeight: FontWeight.bold,
                            height: 1.2,
                            color: dark ? Colors.white : HusnTheme.primary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          items[i].$1,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: HusnTheme.fontFamily,
                            fontSize: 12,
                            color: dark ? Colors.white60 : Colors.black54,
                          ),
                        ),
                      ],
                    ),
                  );
                }

                Widget divider() {
                  return Container(
                    width: 1,
                    height: 34,
                    color: dark ? Colors.white10 : Colors.black12,
                  );
                }

                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [cell(0), divider(), cell(1)],
                    ),
                    const SizedBox(height: 10),
                    Container(
                      height: 1,
                      margin: const EdgeInsets.symmetric(horizontal: 8),
                      color: dark ? Colors.white10 : Colors.black12,
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [cell(2), divider(), cell(3)],
                    ),
                  ],
                );
              }),
            ),
          ],
        ),
      ],
    );
  }

  /// Starts the overlay: when no khatma exists yet, one is created at
  /// the selected position first — so this single control covers both
  /// cases. Then the master flag is switched on and the current ayah is
  /// shown over other apps right away (permission flow included).
  Future<void> _enableOverlay(
    NakhtemController ctl,
    NakhtemSettingsController settingsCtl,
  ) async {
    if (ctl.khatma.value == null) {
      final globalIndex = QuranIndex.instance.globalIndex(
        _selectedSurah,
        _selectedAyah,
      );
      if (globalIndex == null) return;
      final ok = await ctl.startKhatma(
        startingGlobalAyah: globalIndex,
        edition: settingsCtl.settings.value.edition,
      );
      if (!ok) {
        AppFeedback.getSnack(
          'الختمة',
          'تعذّر بدء الختمة',
          type: AppFeedbackType.error,
        );
        return;
      }
      _syncSelectorsFromProgress();
    }
    await settingsCtl.setOverlayEnabled(true);
    try {
      await ctl.syncOverlayCache();
    } catch (_) {}
    await _startPhoneExperience(ctl);
  }

  /// Stops the overlay: dismisses any visible surface and switches the
  /// master flag off so it never draws until enabled again.
  Future<void> _disableOverlay(
    NakhtemController ctl,
    NakhtemSettingsController settingsCtl,
  ) async {
    await settingsCtl.setOverlayEnabled(false);
    try {
      await ctl.syncOverlayCache();
    } catch (_) {}
    if (!mounted) return;
    AppFeedback.snack(context, 'تم إيقاف الآية العائمة');
  }

  /// Tappable field that opens a bottom-sheet picker instead of a dropdown.
  Widget _chooserField({
    required String label,
    required String value,
    required VoidCallback onTap,
  }) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: dark ? Colors.white10 : Colors.white,
          border: Border.all(color: HusnTheme.primary),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: const TextStyle(
                      fontFamily: HusnTheme.fontFamily,
                      fontSize: 12,
                      color: HusnTheme.gold,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: HusnTheme.fontFamily,
                      fontSize: 15,
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.keyboard_arrow_down_outlined,
              size: 22,
              color: dark ? Colors.white70 : HusnTheme.primary,
            ),
          ],
        ),
      ),
    );
  }

  /// Generic bottom-sheet picker. [searchOf] enables a search box (used for
  /// long lists like surahs/reciters); [grid] renders numbers in a grid
  /// (used for ayahs). Returns the picked value or null when dismissed.
  Future<T?> _openPickerSheet<T>({
    required String title,
    required List<T> values,
    required T? selected,
    required String Function(T) labelOf,
    String Function(T)? searchOf,
    bool grid = false,
  }) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    String query = '';
    return showModalBottomSheet<T>(
      context: context,
      showDragHandle: false,
      clipBehavior: Clip.antiAlias,
      isScrollControlled: true,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(
          builder: (ctx, setSheetState) {
            final q = query.trim();
            final shown = (q.isEmpty || searchOf == null)
                ? values
                : values.where((v) => searchOf(v).contains(q)).toList();
            return Container(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(ctx).size.height * 0.75,
              ),
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
              decoration: BoxDecoration(
                color: dark ? const Color(0xFF1E1E28) : Colors.white,
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(24)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 42,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.grey.withValues(alpha: 0.3),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    title,
                    style: const TextStyle(
                      fontFamily: HusnTheme.fontFamily,
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  if (searchOf != null) ...[
                    const SizedBox(height: 10),
                    TextField(
                      onChanged: (v) => setSheetState(() => query = v),
                      style: const TextStyle(
                        fontFamily: HusnTheme.fontFamily,
                      ),
                      decoration: InputDecoration(
                        hintText: 'بحث',
                        hintStyle: const TextStyle(
                          fontFamily: HusnTheme.fontFamily,
                        ),
                        prefixIcon: const Icon(Icons.search_outlined),
                        filled: true,
                        fillColor: dark
                            ? Colors.white10
                            : Colors.black.withValues(alpha: 0.04),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        border: OutlineInputBorder(
                          borderSide: BorderSide.none,
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Flexible(
                    child: grid
                        ? GridView.builder(
                            shrinkWrap: true,
                            gridDelegate:
                                const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 6,
                              mainAxisSpacing: 8,
                              crossAxisSpacing: 8,
                            ),
                            itemCount: shown.length,
                            itemBuilder: (_, i) {
                              final v = shown[i];
                              final isSel = v == selected;
                              return GestureDetector(
                                onTap: () => Navigator.pop(ctx, v),
                                child: Container(
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: isSel
                                        ? HusnTheme.gold
                                        : (dark
                                            ? Colors.white10
                                            : HusnTheme.primary
                                                .withValues(alpha: 0.07)),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Text(
                                    labelOf(v),
                                    style: TextStyle(
                                      fontFamily: HusnTheme.fontFamily,
                                      fontSize: 15,
                                      fontWeight: FontWeight.bold,
                                      color: isSel
                                          ? HusnTheme.primaryDark
                                          : (dark
                                              ? Colors.white
                                              : HusnTheme.primary),
                                    ),
                                  ),
                                ),
                              );
                            },
                          )
                        : ListView.separated(
                            shrinkWrap: true,
                            itemCount: shown.length,
                            separatorBuilder: (_, __) => const Divider(
                              height: 1,
                            ),
                            itemBuilder: (_, i) {
                              final v = shown[i];
                              final isSel = v == selected;
                              return ListTile(
                                dense: true,
                                title: Text(
                                  labelOf(v),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontFamily: HusnTheme.fontFamily,
                                    fontSize: 15,
                                  ),
                                ),
                                trailing: isSel
                                    ? const Icon(
                                        Icons.check_circle,
                                        color: HusnTheme.gold,
                                      )
                                    : null,
                                onTap: () => Navigator.pop(ctx, v),
                              );
                            },
                          ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Future<void> _chooseSurah() async {
    final index = QuranIndex.instance;
    final picked = await _openPickerSheet<int>(
      title: 'اختر السورة',
      values: [for (var n = 1; n <= index.surahCount; n++) n],
      selected: _selectedSurah,
      labelOf: (n) =>
          '${index.surahMeta(n)!.number}. ${index.surahMeta(n)!.nameAr}',
      searchOf: (n) =>
          '${index.surahMeta(n)!.number} ${index.surahMeta(n)!.nameAr}',
    );
    if (picked == null || !mounted) return;
    setState(() {
      _selectedSurah = picked;
      _selectedAyah = 1;
    });
    _applySelectorPosition();
  }

  Future<void> _chooseAyah() async {
    final count = QuranIndex.instance.surahMeta(_selectedSurah)!.ayahCount;
    final picked = await _openPickerSheet<int>(
      title: 'اختر الآية',
      values: [for (var a = 1; a <= count; a++) a],
      selected: _selectedAyah,
      labelOf: (a) => '$a',
      grid: true,
    );
    if (picked == null || !mounted) return;
    setState(() => _selectedAyah = picked);
    _applySelectorPosition();
  }

  Future<void> _chooseReciter(
    NakhtemController ctl,
    NakhtemSettingsController settingsCtl,
  ) async {
    final lang = khatmaLang();
    final picked = await _openPickerSheet<String>(
      title: 'اختر القارئ',
      values: settingsCtl.reciters.map((r) => r.id).toList(),
      selected: settingsCtl.settings.value.khatmaReciterId,
      labelOf: (id) =>
          settingsCtl.reciters.firstWhere((r) => r.id == id).titleFor(lang),
      searchOf: (id) =>
          settingsCtl.reciters.firstWhere((r) => r.id == id).titleFor(lang),
    );
    if (picked == null) return;
    await settingsCtl.setKhatmaReciter(picked);
    // Take effect immediately: next overlay/ayah uses it.
    try {
      await ctl.syncOverlayCache();
    } catch (_) {}
  }

  Future<void> _startPhoneExperience(NakhtemController ctl) async {
    // The "display over other apps" permission is already requested during
    // first-start onboarding through Husn's own channel, so never ask for it
    // here. Just verify: if granted, start the overlay directly; if the user
    // skipped it at onboarding, open the system settings so they can allow it.
    final granted = await PrayerNotificationHelper.checkOverlayPermission();
    if (!granted) {
      await PrayerNotificationHelper.requestOverlayPermission();
      AppFeedback.getSnack(
        'السماح مطلوب',
        'فعّل السماح بالعرض فوق التطبيقات ثم اضغط ابدأ الآن مرة أخرى',
        type: AppFeedbackType.warn,
        duration: const Duration(seconds: 5),
      );
      return;
    }

    final shown = await ctl.publishAyahToOverlay();
    if (!shown) {
      AppFeedback.getSnack(
        'الآية العائمة',
        'تعذّر بدء عرض الآية',
        type: AppFeedbackType.error,
      );
    } else if (ctl.usedNotificationFallback.value) {
      // Some devices block the overlay window even with the permission
      // granted (OEM skins): the ayah was delivered as a notification.
      AppFeedback.getSnack(
        'الآية العائمة',
        'تعذّر العرض فوق التطبيقات في هذا الجهاز — تم عرض الآية كإشعار',
        type: AppFeedbackType.info,
      );
    }
  }
}
