import 'package:small_husn_muslim/l10n/app_localizations.dart';

/// Humanized duration label for minute pickers.
///
/// Below one hour it is plain minutes ("45 دقائق"), exactly on the hour it
/// is hours only ("1 ساعة"), and above it is hours + minutes
/// ("1 ساعة و 10 دقائق"). Hour/minute words come from the locale's plural
/// strings so Arabic duals ("ساعتان") and English/French plurals stay
/// correct in every language.
String sheetDurationLabel(AppLocalizations loc, int totalMinutes) {
  if (totalMinutes < 60) return loc.sheetMinutes(totalMinutes);
  final h = totalMinutes ~/ 60;
  final m = totalMinutes % 60;
  if (m == 0) return loc.sheetHours(h);
  return loc.sheetHoursMinutes(loc.sheetHours(h), loc.sheetMinutes(m));
}
