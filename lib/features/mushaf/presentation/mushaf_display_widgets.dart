import 'package:material_ui/material_ui.dart';
import 'package:get/get.dart';

import 'package:small_husn_muslim/core/theme/husn_style.dart';
import '../controllers/mushaf_settings_controller.dart';
import '../mushaf_theme.dart';

/// Shared mushaf display controls: theme switcher (light / dark)
/// + brightness reducer slider. Used both by the reader quick sheet and
/// the mushaf settings page so the two never drift apart.
class MushafThemePicker extends StatelessWidget {
  const MushafThemePicker({super.key});

  IconData _icon(MushafThemeMode mode) {
    switch (mode) {
      case MushafThemeMode.light:
        return Icons.light_mode_outlined;
      case MushafThemeMode.dark:
        return Icons.dark_mode_outlined;
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = Get.find<MushafSettingsController>();
    return Obx(() {
      final current = settings.themeMode.value;
      final isDark = Theme.of(context).brightness == Brightness.dark;
      return Row(
        children: [
          for (final mode in MushafThemeMode.values)
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(
                  left: mode == MushafThemeMode.values.last ? 0 : 8,
                  right: mode == MushafThemeMode.values.first ? 0 : 0,
                ),
                child: _ThemeChoiceCard(
                  label: mode.arName,
                  icon: _icon(mode),
                  selected: mode == current,
                  isDark: isDark,
                  onTap: () => settings.setThemeMode(mode),
                ),
              ),
            ),
        ],
      );
    });
  }
}

class _ThemeChoiceCard extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final bool isDark;
  final VoidCallback onTap;
  const _ThemeChoiceCard({
    required this.label,
    required this.icon,
    required this.selected,
    required this.isDark,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final border =
        selected ? HusnTheme.gold : (isDark ? Colors.white12 : Colors.black12);
    final bg = selected
        ? HusnTheme.gold.withValues(alpha: 0.15)
        : (isDark ? const Color(0xFF282836) : Colors.grey.shade100);
    final fg = selected
        ? (isDark ? MushafColors.goldLight : HusnTheme.primary)
        : (isDark ? Colors.white70 : Colors.black87);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: border, width: selected ? 1.5 : 1),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: selected ? HusnTheme.gold : fg),
            const SizedBox(height: 4),
            Text(
              label,
              style: TextStyle(
                fontFamily: HusnTheme.fontFamily,
                fontSize: 14,
                fontWeight: selected ? FontWeight.bold : FontWeight.w600,
                color: fg,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Brightness reducer slider (0%..70% black overlay). Purely visual:
/// dims the page for night reading without touching system brightness.
class MushafDimSlider extends StatelessWidget {
  const MushafDimSlider({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = Get.find<MushafSettingsController>();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Obx(() {
      final dim = settings.dimOpacity.value;
      final pct = (dim * 100).round();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                Icons.brightness_6_outlined,
                size: 20,
                color: isDark ? MushafColors.goldLight : HusnTheme.primary,
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'تخفيف السطوع',
                  style: TextStyle(
                    fontFamily: HusnTheme.fontFamily,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Text(
                '٪$pct',
                textDirection: TextDirection.ltr,
                style: TextStyle(
                  fontFamily: HusnTheme.fontFamily,
                  fontSize: 13,
                  color: isDark ? Colors.white60 : Colors.black54,
                ),
              ),
            ],
          ),
          Slider(
            value: dim,
            min: 0,
            max: MushafSettingsController.maxDim,
            divisions: 14,
            label: '٪$pct',
            activeColor: HusnTheme.gold,
            onChanged: (v) => settings.dimOpacity.value = v,
            onChangeEnd: (v) => settings.setDim(v),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'ساطع',
                style: TextStyle(
                  fontFamily: HusnTheme.fontFamily,
                  fontSize: 12,
                  color: isDark ? Colors.white60 : Colors.black54,
                ),
              ),
              Text(
                'خافت',
                style: TextStyle(
                  fontFamily: HusnTheme.fontFamily,
                  fontSize: 12,
                  color: isDark ? Colors.white60 : Colors.black54,
                ),
              ),
            ],
          ),
        ],
      );
    });
  }
}
