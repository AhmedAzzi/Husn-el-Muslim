// Home screen options (every main page can be the default home;
// 'azkar' / 'misbaha' / 'prayer_times' are the legacy keys, kept as-is
// for migration safety).
const String homeScreenAzkar = 'azkar';
const String homeScreenMisbaha = 'misbaha';
const String homeScreenPrayerTimes = 'prayer_times';
// Legacy: mushaf removed — stored 'quran' values fall back to adhkar
// via MainDestinationX.fromHomeScreenKey. Kept so old prefs stay readable.
const String homeScreenQuran = 'quran';
const String homeScreenKhatma = 'khatma';
const String homeScreenQibla = 'qibla';
const String homeScreenDua = 'dua';
const String homeScreenNames = 'names';
const String homeScreenRuqyah = 'ruqyah';
const String homeScreenMosqueMap = 'mosque_map';
const String homeScreenTodo = 'todo';
