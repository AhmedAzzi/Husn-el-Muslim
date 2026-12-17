import 'package:material_ui/material_ui.dart';
import 'package:get/get.dart';

import 'package:small_husn_muslim/core/theme/husn_style.dart';
import 'package:small_husn_muslim/features/mushaf/controllers/edition_pack_controller.dart';
import 'package:small_husn_muslim/features/mushaf/controllers/mushaf_settings_controller.dart';
import 'package:small_husn_muslim/features/mushaf/data/edition.dart';
import 'package:small_husn_muslim/features/mushaf/data/edition_packs.dart';
import 'package:small_husn_muslim/features/mushaf/mushaf_theme.dart';

/// Mushaf edition (riwaya) picker. One app, one shared theme: switching
/// swaps page images, word data, markers, timings and reciters while all
/// styling, sheets and behavior stay identical.
void showEditionPickerSheet(BuildContext context) {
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
            child: const _EditionBody(),
          ),
        ),
      );
    },
  );
}

class _EditionBody extends StatelessWidget {
  const _EditionBody();

  Future<void> _select(BuildContext context, MushafEdition ed) async {
    final settings = Get.find<MushafSettingsController>();
    if (settings.edition.value == ed) {
      Navigator.of(context).pop();
      return;
    }
    await settings.selectEdition(ed);
    if (context.mounted) Navigator.of(context).pop();
  }

  /// Tile tap: switch when ready, download the zip when missing,
  /// nothing while downloading or extracting.
  Future<void> _onTileTap(
      BuildContext context, MushafEdition ed, EditionPackState pack) async {
    if (pack.status == PackStatus.downloading) return;
    final ready = pack.status == PackStatus.ready;
    if (ready) {
      await _select(context, ed);
      return;
    }
    if (ed.packZipUrl == null) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تنزيل هذه الرواية غير متاح بعد')),
        );
      }
      return;
    }
    await Get.find<EditionPackController>().download(ed);
  }

  /// Delete a downloaded pack (after confirmation). When it is the
  /// current edition, switch to another downloaded edition first;
  /// when none is downloaded the reader shows the download prompt.
  Future<void> _delete(BuildContext context, MushafEdition ed) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(
          'حذف ${ed.arName}؟',
          style: const TextStyle(fontFamily: HusnTheme.fontFamily),
        ),
        content: const Text(
          'سيتم حذف الملفات المحمّلة (~120 م.ب) ويمكن تنزيلها مجددًا.',
          style: TextStyle(fontFamily: HusnTheme.fontFamily),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(d).pop(false),
            child: const Text('إلغاء'),
          ),
          TextButton(
            onPressed: () => Navigator.of(d).pop(true),
            child: const Text('حذف'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final settings = Get.find<MushafSettingsController>();
    if (settings.edition.value == ed) {
      MushafEdition? fallback;
      for (final other in MushafEdition.values) {
        if (other != ed && settings.isEditionReady(other)) {
          fallback = other;
          break;
        }
      }
      if (fallback != null) {
        await settings.selectEdition(fallback);
      }
    }
    await Get.find<EditionPackController>().delete(ed);
  }

  String _subtitle(MushafEdition ed, EditionPackState pack) {
    switch (pack.status) {
      case PackStatus.ready:
        return '${ed.audioLabel} • محمّلة';
      case PackStatus.downloading:
        if (pack.extracting) {
          return 'جارٍ فك الضغط • ${pack.extractProgress.round()}٪';
        }
        final done = packMb(pack.bytesDone);
        final total = pack.totalBytes > 0 ? packMb(pack.totalBytes) : '…';
        return 'جارٍ التنزيل • $done / $total';
      case PackStatus.notDownloaded:
        final err = pack.error;
        if (err == 'pack_download_failed') {
          return 'تعذّر التنزيل — تحقق من الاتصال ثم أعد المحاولة';
        }
        if (err == 'pack_extract_failed') {
          return 'تعذّر فك الضغط — أعد المحاولة';
        }
        if (err == 'pack_no_storage') return 'تعذّر الوصول إلى التخزين';
        if (err == 'pack_host_unset' || ed.packZipUrl == null) {
          return 'تحتاج تنزيل • غير متاحة بعد';
        }
        return 'تحتاج تنزيل • ~120 م.ب';
      case PackStatus.bundled:
        return ed.audioLabel;
    }
  }

  Widget? _trailing(BuildContext context, MushafEdition ed, bool isSel,
      EditionPackState pack) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = isDark ? HusnTheme.gold : HusnTheme.primary;
    if (pack.status == PackStatus.downloading) {
      final pct = pack.extracting
          ? '${pack.extractProgress.round()}٪'
          : (pack.totalBytes > 0
              ? '${(100 * pack.bytesDone / pack.totalBytes).round()}٪'
              : '…');
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            pct,
            style: TextStyle(
              fontFamily: HusnTheme.fontFamily,
              fontSize: 13,
              color: isDark ? MushafColors.goldLight : HusnTheme.primary,
            ),
          ),
          IconButton(
            icon: const Icon(Icons.close),
            tooltip: 'إلغاء التنزيل',
            onPressed: () => Get.find<EditionPackController>().cancel(ed),
          ),
        ],
      );
    }
    final ready = pack.status == PackStatus.ready;
    if (!ready) {
      return Icon(
        ed.packZipUrl == null
            ? Icons.cloud_off_outlined
            : Icons.download_outlined,
        color: isDark ? MushafColors.goldLight : HusnTheme.primary,
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          icon: const Icon(Icons.delete_outlined),
          tooltip: 'حذف الملفات المحمّلة',
          onPressed: () => _delete(context, ed),
        ),
        if (isSel) Icon(Icons.radio_button_checked, color: accent),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = Get.find<MushafSettingsController>();
    final packs = Get.find<EditionPackController>();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Obx(() {
      final current = settings.edition.value;
      packs.version.value;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Text(
              'اختر الرواية',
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
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: Text(
              'كل رواية تُنزَّل عند الطلب (~120 م.ب لكل رواية).',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: HusnTheme.fontFamily,
                fontSize: 12,
                color: isDark ? Colors.white60 : Colors.black54,
              ),
            ),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: MushafEdition.values.length,
              itemBuilder: (ctx, i) {
                final ed = MushafEdition.values[i];
                final isSel = ed == current;
                final pack = packs.stateFor(ed);
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ListTile(
                      leading: Icon(
                        Icons.auto_stories_outlined,
                        color: isSel
                            ? HusnTheme.gold
                            : (isDark
                                ? MushafColors.goldLight
                                : HusnTheme.primary),
                      ),
                      title: Text(
                        'مصحف ${ed.arName}',
                        style: const TextStyle(
                          fontFamily: HusnTheme.fontFamily,
                        ),
                      ),
                      subtitle: Text(
                        _subtitle(ed, pack),
                        style: const TextStyle(
                          fontFamily: HusnTheme.fontFamily,
                          fontSize: 12,
                        ),
                      ),
                      trailing: _trailing(ctx, ed, isSel, pack),
                      onTap: () => _onTileTap(ctx, ed, pack),
                    ),
                    if (pack.status == PackStatus.downloading)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                        child: LinearProgressIndicator(
                          value: pack.extracting
                              ? pack.extractProgress / 100
                              : (pack.totalBytes > 0
                                  ? pack.bytesDone / pack.totalBytes
                                  : null),
                          color: HusnTheme.gold,
                          backgroundColor:
                              HusnTheme.gold.withValues(alpha: 0.25),
                        ),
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
