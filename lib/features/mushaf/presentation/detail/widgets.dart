import 'package:material_ui/material_ui.dart';

import 'package:small_husn_muslim/core/theme/husn_style.dart';
import '../../mushaf_theme.dart';

/// Rounded sub-pill bar with Husn-el-Muslim primary burgundy and gold identity.
class PillBar extends StatelessWidget {
  final List<String> items;
  final int selected;
  final ValueChanged<int> onSelect;
  const PillBar(
      {super.key,
      required this.items,
      required this.selected,
      required this.onSelect});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          for (var i = 0; i < items.length; i++)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 8),
              child: ChoiceChip(
                label: Text(
                  items[i],
                  style: TextStyle(
                    fontFamily: HusnTheme.fontFamily,
                    fontSize: 15,
                    fontWeight: selected == i ? FontWeight.bold : FontWeight.normal,
                    color: selected == i
                        ? Colors.white
                        : (isDark ? MushafColors.goldLight : HusnTheme.primary),
                  ),
                ),
                selected: selected == i,
                onSelected: (_) => onSelect(i),
                backgroundColor: isDark
                    ? const Color(0xFF27222B)
                    : HusnTheme.primary.withValues(alpha: 0.06),
                selectedColor: HusnTheme.primary,
                side: BorderSide(
                  color: selected == i
                      ? HusnTheme.gold
                      : HusnTheme.gold.withValues(alpha: 0.35),
                  width: selected == i ? 1.5 : 1,
                ),
                shape: const StadiumBorder(),
                showCheckmark: false,
              ),
            ),
        ],
      ),
    );
  }
}

/// Content card with Husn-el-Muslim burgundy & gold borders.
class SectionCard extends StatelessWidget {
  final String title;
  final Widget child;
  const SectionCard({super.key, required this.title, required this.child});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: isDark
            ? const Color(0xFF27222B)
            : HusnTheme.primary.withValues(alpha: 0.035),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: HusnTheme.gold.withValues(alpha: 0.45),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: const BoxDecoration(
                  color: HusnTheme.gold,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                title,
                style: TextStyle(
                  fontFamily: HusnTheme.fontFamily,
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                  color: isDark ? MushafColors.goldLight : HusnTheme.primary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          child,
        ],
      ),
    );
  }
}

/// Shown when a field is null (unmatched / edition-only / not bundled).
class EmptyNote extends StatelessWidget {
  final String text;
  const EmptyNote(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: isDark
            ? const Color(0xFF231F27)
            : Colors.grey.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: Colors.grey.withValues(alpha: 0.25),
        ),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontFamily: HusnTheme.fontFamily,
          fontSize: 15,
          color: isDark ? Colors.white60 : Colors.black54,
        ),
      ),
    );
  }
}

class ArabicBody extends StatelessWidget {
  final String text;
  final double size;
  const ArabicBody(this.text, {super.key, this.size = 16});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Text(
      text,
      textDirection: TextDirection.rtl,
      style: TextStyle(
        fontFamily: HusnTheme.fontFamily,
        fontSize: size,
        height: 2.0,
        color: isDark ? Colors.white : null,
      ),
    );
  }
}
