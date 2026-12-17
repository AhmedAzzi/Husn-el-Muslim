import 'package:material_ui/material_ui.dart';
import 'package:small_husn_muslim/features/fajr_challenge/presentation/fajr_challenge_controls.dart';

/// Fajr-challenge bottom sheet: the settings-page body itself
/// ([FajrChallengeTabs] — master switch + Challenge / Sound / Re-ring
/// tabs), reused directly, no duplication.
///
/// Fixed height with no sheet scrolling: tab pages scroll internally.
///
/// Single drag handle: Flutter's [showModalBottomSheet] is used (instead
/// of Get's, which has no handle switch and inherits the app theme's
/// enabled handle) with [showDragHandle] off — the only handle is the
/// one inside the content below. [Clip.antiAlias] keeps children inside
/// the rounded top corners.
Future<void> showFajrChallengeBottomSheet(BuildContext context) {
  final isDark = Theme.of(context).brightness == Brightness.dark;

  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: isDark ? const Color(0xFF1E1E28) : Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    clipBehavior: Clip.antiAlias,
    showDragHandle: false,
    builder: (_) => const FajrChallengeBottomSheetContent(),
  );
}

class FajrChallengeBottomSheetContent extends StatelessWidget {
  const FajrChallengeBottomSheetContent({super.key});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.85,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // The sheet's only drag handle: centered pill at the top.
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Center(
              child: SizedBox(
                key: ValueKey('sheet_drag_handle'),
                width: 36,
                height: 4,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.grey,
                    borderRadius: BorderRadius.all(Radius.circular(2)),
                  ),
                ),
              ),
            ),
          ),
          const Expanded(
            child: Padding(
              padding: EdgeInsets.only(top: 8),
              child: FajrChallengeTabs(),
            ),
          ),
        ],
      ),
    );
  }
}
