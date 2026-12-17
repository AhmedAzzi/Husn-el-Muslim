import 'package:material_ui/material_ui.dart';
import 'package:get/get.dart';

import '../../../core/theme/husn_style.dart';
import '../../../core/widgets/app_feedback.dart';
import '../../../core/widgets/husn_app_bar.dart';
import '../../../core/widgets/settings_widgets.dart';
import '../../../l10n/app_localizations.dart';
import '../controllers/edition_pack_controller.dart';
import '../controllers/hd_pages_controller.dart';
import '../controllers/mushaf_audio_controller.dart';
import '../controllers/mushaf_settings_controller.dart';
import '../controllers/warsh_cache.dart';
import '../data/edition.dart';
import '../data/edition_packs.dart';
import 'edition_sheets.dart';
import 'mushaf_display_widgets.dart';
import 'reader_sheets.dart';

/// Mushaf settings, hosted inside Husn-el-Muslim's [SettingsScreen] as a
/// sub-page. Folds in every quran_app setting:
///
/// * narration (riwaya/edition) picker,
/// * reciter picker (shared mushaf reciter),
/// * HD page toggle + download/delete,
/// * offline audio cache wipe.
///
/// The global dark theme switch stays in the general settings (the reader
/// follows the app theme); full-screen stays a per-session reader action.
class MushafSettingsScreen extends StatelessWidget {
  const MushafSettingsScreen({super.key});

  Future<void> _clearAudioCache(
    BuildContext context,
    MushafSettingsController settings,
  ) async {
    final reciter = settings.reciter;
    await WarshAudioCache.clear(reciter.id);
    try {
      await Get.find<MushafAudioController>().stop();
    } catch (_) {}
    if (context.mounted) {
      AppFeedback.snack(context, 'تم مسح الصوتيات المحفوظة');
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    final settings = Get.find<MushafSettingsController>();

    return Directionality(
      textDirection: TextDirection.rtl,
      child: SafeArea(
        child: Scaffold(
          backgroundColor: Theme.of(context).scaffoldBackgroundColor,
          appBar: HusnAppBar.back(title: loc.stQuran),
          body: Obx(() {
            final ed = settings.edition.value;
            final reciter = settings.reciter;
            final hd = Get.find<HdPagesController>();
            // Subscribe to per-edition download/progress state.
            hd.version.value;
            Get.find<EditionPackController>().version.value;
            final hdState = hd.stateFor(ed);
            final pack = Get.find<EditionPackController>().stateFor(ed);
            final cachedHd = hdState.cached.length;
            return SingleChildScrollView(
              padding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              physics: const BouncingScrollPhysics(),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Narration (riwaya) only.
                  SettingsWidgets.buildSectionHeader(
                    context: context,
                    title: 'الرواية',
                    icon: Icons.library_books_outlined,
                    color: const Color(0xFFC9A227),
                  ),
                  SettingsWidgets.buildCardContainer(
                    context: context,
                    children: [
                      SettingsWidgets.buildActionTile(
                        context: context,
                        title: 'مصحف ${ed.arName}',
                        subtitle: pack.status == PackStatus.ready
                            ? '${ed.audioLabel} • محمّلة'
                            : '${ed.audioLabel} • تحتاج تنزيل',
                        icon: Icons.auto_stories_outlined,
                        iconColor: const Color(0xFFC9A227),
                        trailing: const Icon(
                          Icons.arrow_forward_ios_rounded,
                          size: 16,
                          color: Colors.grey,
                        ),
                        onTap: () => showEditionPickerSheet(context),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  // Recitation.
                  SettingsWidgets.buildSectionHeader(
                    context: context,
                    title: 'التلاوة',
                    icon: Icons.volume_up_outlined,
                    color: HusnTheme.primary,
                  ),
                  SettingsWidgets.buildCardContainer(
                    context: context,
                    children: [
                      SettingsWidgets.buildActionTile(
                        context: context,
                        title: reciter.titleFor('ar'),
                        subtitle: '${ed.audioLabel} • المصحف المرتل آيةً آية',
                        icon: Icons.person_outline,
                        iconColor: HusnTheme.primary,
                        trailing: const Icon(
                          Icons.arrow_forward_ios_rounded,
                          size: 16,
                          color: Colors.grey,
                        ),
                        onTap: () => showReciterPickerSheet(context),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  // Reader appearance: paper theme + brightness reducer.
                  SettingsWidgets.buildSectionHeader(
                    context: context,
                    title: 'مظهر المصحف',
                    icon: Icons.brightness_6_outlined,
                    color: const Color(0xFF7C3AED),
                  ),
                  SettingsWidgets.buildCardContainer(
                    context: context,
                    children: const [
                      Padding(
                        padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
                        child: MushafThemePicker(),
                      ),
                      Padding(
                        padding: EdgeInsets.fromLTRB(16, 8, 16, 12),
                        child: MushafDimSlider(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  // HD pages.
                  SettingsWidgets.buildSectionHeader(
                    context: context,
                    title: 'صفحات عالية الدقة',
                    icon: Icons.hd_outlined,
                    color: const Color(0xFF0EA5E9),
                  ),
                  SettingsWidgets.buildCardContainer(
                    context: context,
                    children: [
                      SettingsWidgets.buildSwitchTile(
                        context: context,
                        icon: Icons.hd_outlined,
                        iconColor: const Color(0xFF0EA5E9),
                        title: 'استخدام الصفحات عالية الدقة',
                        subtitle: cachedHd == 0
                            ? 'لم تُنزّل أي صفحة بعد'
                            : 'المحفوظ: $cachedHd / $kHdPageCount',
                        value: hdState.useHd,
                        onChanged: (v) => hd.setUseHd(ed, v),
                      ),
                      SettingsWidgets.buildDivider(context),
                      SettingsWidgets.buildActionTile(
                        context: context,
                        title: hdState.downloading
                            ? 'جارٍ التنزيل (${hdState.done}/${hdState.total})'
                            : (cachedHd == 0
                                ? 'تنزيل الصفحات ($kHdPageCount)'
                                : 'إكمال التنزيل (${kHdPageCount - cachedHd} متبقية)'),
                        subtitle:
                            'نفس التقسيم الحالي — تُستبدل الصور فقط بدقة أعلى',
                        icon: Icons.download_outlined,
                        iconColor: const Color(0xFF0EA5E9),
                        trailing: hdState.downloading
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(
                                Icons.arrow_forward_ios_rounded,
                                size: 16,
                                color: Colors.grey,
                              ),
                        onTap: hdState.downloading
                            ? () => hd.cancel(ed)
                            : () => showHdPagesSheet(context),
                      ),
                      if (cachedHd > 0 && !hdState.downloading) ...[
                        SettingsWidgets.buildDivider(context),
                        SettingsWidgets.buildActionTile(
                          context: context,
                          title: 'حذف الصفحات المحفوظة',
                          subtitle: 'يُبقي التفعيل كما هو',
                          icon: Icons.delete_outline,
                          iconColor: Colors.red,
                          trailing: const Icon(
                            Icons.arrow_forward_ios_rounded,
                            size: 16,
                            color: Colors.grey,
                          ),
                          onTap: () => hd.clearCache(ed),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 20),
                  // Offline audio.
                  SettingsWidgets.buildSectionHeader(
                    context: context,
                    title: 'الصوتيات المحفوظة',
                    icon: Icons.offline_pin_outlined,
                    color: HusnTheme.primary,
                  ),
                  SettingsWidgets.buildCardContainer(
                    context: context,
                    children: [
                      SettingsWidgets.buildActionTile(
                        context: context,
                        title: 'مسح التلاوات المحفوظة',
                        subtitle:
                            'حذف ملفات ${reciter.titleFor('ar')} من الجهاز',
                        icon: Icons.delete_outline,
                        iconColor: Colors.red,
                        trailing: const Icon(
                          Icons.arrow_forward_ios_rounded,
                          size: 16,
                          color: Colors.grey,
                        ),
                        onTap: () => _clearAudioCache(context, settings),
                      ),
                    ],
                  ),
                  const SizedBox(height: 32),
                ],
              ),
            );
          }),
        ),
      ),
    );
  }
}
