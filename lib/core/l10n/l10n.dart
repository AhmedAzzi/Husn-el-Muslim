/// Lightweight localization used across the khatma ("ختمة") feature.
///
/// Quran Arabic text is never routed through here — only app UI strings are
/// translated. The app UI is Arabic-only.
///
/// The UI language is NOT a khatma setting: it always follows Husn-el-Muslim's
/// Arabic-only UI (see [khatmaLang]).
library;

class L10n {
  L10n(this._lang);
  final String _lang;

  static const supported = ['ar'];

  static L10n of(String lang) => L10n(lang);

  String get _l => _lang;

  String t(String key) => _map[_l]?[key] ?? _map['ar']![key] ?? key;

  static const _map = <String, Map<String, String>>{
    'ar': {
      'app_name': 'ختمة',
      'tagline': 'كل فتح لهاتفك فرصة للقرآن',
      'continue': 'متابعة القراءة',
      'done_reading': 'تمت القراءة',
      'later': 'لاحقًا',
      'previous': 'السابق',
      'next': 'التالي',
      'listen': 'استماع',
      'tafsir': 'التفسير',
      'home': 'الرئيسية',
      'quran': 'المصحف',
      'settings': 'الإعدادات',
      'statistics': 'الإحصائيات',
      'khatma': 'الختمة',
      'audio': 'الصوتيات',
      'start_khatma': 'ابدأ ختمة',
      'choose_start': 'اختر مكان البدء',
      'surah': 'السورة',
      'ayah': 'الآية',
      'start': 'ابدأ',
      'today_progress': 'إحصائيات اليوم',
      'yesterday': 'أمس',
      'today': 'اليوم',
      'total_verses': 'إجمالي الآيات',
      'daily_goal': 'الهدف اليومي',
      'current_khatma': 'الختمة الحالية',
      'no_khatma': 'لا توجد ختمة',
      'green_word': 'لم تقرأ شيئًا بعد',
      'read': 'قراءة',
      'minutes': 'دقيقة',
      'streak': 'سلسلة',
      'overlay_hint': 'عرض الآية العائمة',
      'overlay_lock_hint':
          'الآية ستظهر تلقائيًا فوق التطبيقات عند فتح الهاتف، وستبقى حتى تضغط ✓ أو ◷',
      'overlay_preview_failed': 'ابدأ ختمة أولًا لتتمكن من العرض',
      'phone_experience': 'تجربة فتح الهاتف',
      'quiet_hours': 'ساعات الراحة',
      'language': 'اللغة',
      'narration': 'الرواية',
      'reciter': 'القارئ',
      'font_size': 'حجم الخط',
      'tajweed': 'ألوان التجويد',
      'translation': 'الترجمة',
      'onboarding_1': 'اجعل كل فتح لهاتفك فرصة للقرآن',
      'onboarding_2': 'تابع من حيث توقفت',
      'onboarding_3': 'استمع إلى قارئك المفضل',
      'onboarding_4': 'تابع إنجازك',
      'welcome': 'السلام عليكم',
      'audio_cache': 'ذاكرة الصوتيات',
      'clear_cache': 'مسح الذاكرة',
      'password_privacy': 'خصوصيتك',
    },
  };
}

/// Current khatma UI language: always Arabic (the app is Arabic-only; the
/// legacy `app_language` value, if any, is ignored).
String khatmaLang() {
  return 'ar';
}
