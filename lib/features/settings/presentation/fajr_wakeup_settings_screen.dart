import 'package:material_ui/material_ui.dart';
import 'package:small_husn_muslim/core/widgets/husn_app_bar.dart';
import 'package:small_husn_muslim/features/fajr_challenge/presentation/fajr_challenge_controls.dart';
import 'package:small_husn_muslim/l10n/app_localizations.dart';

/// Fajr wake-up challenge settings page: app bar + the shared
/// [FajrChallengeTabs] (master switch + Challenge / Sound / Re-ring tabs),
/// identical to the Fajr challenge bottom sheet.
class FajrWakeupSettingsScreen extends StatelessWidget {
  const FajrWakeupSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: SafeArea(
        child: Scaffold(
          backgroundColor: Theme.of(context).scaffoldBackgroundColor,
          appBar: HusnAppBar.back(title: loc.sheetTitle),
          body: const Column(
            children: [
              Expanded(child: FajrChallengeTabs()),
            ],
          ),
        ),
      ),
    );
  }
}
