import 'edition.dart';
import 'warsh_reciters.dart';

/// Edition-aware reciter abstraction. Warsh reciters keep their verified
/// GitHub-host scheme ([WarshReciter]); Hafs reciters stream per-ayah
/// MP3s from everyayah (`https://everyayah.com/data/<subdir>/<SSSAAA>.mp3`,
/// Hafs numbering = this app's Hafs edition numbering, verified live);
/// Asbahani streams per-ayah MP3s from its GitHub host
/// (`https://raw.githubusercontent.com/Iden09000/tawfik_khouzaii/master/`
/// + jsDelivr mirror, traced from the Asbahani APK).
abstract class MushafReciter {
  String get id;
  String get name;
  String get arName;
  String get timesKey;
  MushafEdition get edition;

  String titleFor(String lang) => lang == 'ar' ? arName : name;

  /// Ordered stream candidates for one ayah part (may be empty when no
  /// host is configured for this reciter yet).
  List<String> buildUrls(int surah, int ayah, {int part = 1});
}

extension WarshReciterAdapter on WarshReciter {
  MushafEdition get edition => MushafEdition.warshAzraq;
}

class _WarshAdapter implements MushafReciter {
  const _WarshAdapter(this.inner);
  final WarshReciter inner;
  @override
  String get id => inner.id;
  @override
  String get name => inner.name;
  @override
  String get arName => inner.arName;
  @override
  String get timesKey => inner.timesKey;
  @override
  MushafEdition get edition => MushafEdition.warshAzraq;
  @override
  String titleFor(String lang) => inner.titleFor(lang);
  @override
  List<String> buildUrls(int surah, int ayah, {int part = 1}) =>
      inner.buildUrls(surah, ayah, part: part);
}

/// Hafs reciter served from everyayah (single file per ayah, no splits).
class HafsReciter implements MushafReciter {
  const HafsReciter({
    required this.id,
    required this.name,
    required this.arName,
    required this.timesKey,
    required this.subdir,
  });

  @override
  final String id;
  @override
  final String name;
  @override
  final String arName;

  /// Suffix of the APK `times` column (`aya_duration_<timesKey>`).
  @override
  final String timesKey;

  /// everyayah dataset directory.
  final String subdir;

  static const base = 'https://everyayah.com/data';

  @override
  MushafEdition get edition => MushafEdition.hafs;

  @override
  String titleFor(String lang) => lang == 'ar' ? arName : name;

  /// `SSSAAA.mp3` in Hafs numbering (this edition's numbering).
  static String fileName(int surah, int ayah) =>
      '${surah.toString().padLeft(3, '0')}'
      '${ayah.toString().padLeft(3, '0')}.mp3';

  @override
  List<String> buildUrls(int surah, int ayah, {int part = 1}) => [
    '$base/$subdir/${fileName(surah, ayah)}',
  ];
}

/// Asbahani reciter: per-ayah MP3s traced from the Asbahani APK
/// (`com.quran.asbahani`, `libapp.so` strings + `quran.db`
/// `aya_duration_tawfik_khouzaii`): `SSSAAA[p].mp3` at
/// `https://raw.githubusercontent.com/Iden09000/tawfik_khouzaii/master/`
/// with a jsDelivr mirror, same split-ayah `(\d{3})(\d{3})(\d?)\.mp3`
/// scheme as the Warsh hosts.
class AsbahaniReciter implements MushafReciter {
  const AsbahaniReciter({
    required this.id,
    required this.name,
    required this.arName,
    required this.timesKey,
    required this.owner,
    required this.repo,
    required this.branch,
  });

  @override
  final String id;
  @override
  final String name;
  @override
  final String arName;
  @override
  final String timesKey;

  final String owner;
  final String repo;
  final String branch;

  static const rawBase = 'https://raw.githubusercontent.com';
  static const cdnBase = 'https://cdn.jsdelivr.net/gh';

  @override
  MushafEdition get edition => MushafEdition.warshAsbahani;

  @override
  String titleFor(String lang) => lang == 'ar' ? arName : name;

  /// `SSSAAA.mp3`, or `SSSAAA2.mp3` for the second half of a split ayah.
  static String fileName(int surah, int ayah, {int part = 1}) {
    final base =
        '${surah.toString().padLeft(3, '0')}'
        '${ayah.toString().padLeft(3, '0')}';
    return part <= 1 ? '$base.mp3' : '$base$part.mp3';
  }

  @override
  List<String> buildUrls(int surah, int ayah, {int part = 1}) {
    final file = fileName(surah, ayah, part: part);
    return [
      '$rawBase/$owner/$repo/$branch/$file',
      '$cdnBase/$owner/$repo@$branch/$file',
    ];
  }
}

class EditionReciters {
  /// everyayah subdirs verified live (HTTP 200 audio/mpeg, 2026-09-28).
  static const List<HafsReciter> hafs = [
    HafsReciter(
      id: 'ghamadi',
      name: 'Saad Al-Ghamdi',
      arName: 'سعد الغامدي',
      timesKey: 'Ghamadi_40kbps',
      subdir: 'Ghamadi_40kbps',
    ),
    HafsReciter(
      id: 'alafasy',
      name: 'Mishary Alafasy',
      arName: 'مشاري العفاسي',
      timesKey: 'Alafasy_128kbps',
      subdir: 'Alafasy_128kbps',
    ),
    HafsReciter(
      id: 'husary',
      name: 'Mahmoud Khalil Al-Husary',
      arName: 'محمود خليل الحصري',
      timesKey: 'Husary_128kbps',
      subdir: 'Husary_128kbps',
    ),
    HafsReciter(
      id: 'husary_mujawwad',
      name: 'Al-Husary (Mujawwad)',
      arName: 'الحصري (مجود)',
      timesKey: 'Husary_128kbps_Mujawwad',
      subdir: 'Husary_128kbps_Mujawwad',
    ),
    HafsReciter(
      id: 'husary_muallim',
      name: 'Al-Husary (Muallim)',
      arName: 'الحصري (معلم)',
      timesKey: 'Husary_Muallim_128kbps',
      subdir: 'Husary_Muallim_128kbps',
    ),
    HafsReciter(
      id: 'basit_murattal',
      name: 'Abdul Basit (Murattal)',
      arName: 'عبد الباسط (مرتل)',
      timesKey: 'Abdul_Basit_Murattal_192kbps',
      subdir: 'Abdul_Basit_Murattal_192kbps',
    ),
    HafsReciter(
      id: 'basit_mujawwad',
      name: 'Abdul Basit (Mujawwad)',
      arName: 'عبد الباسط (مجود)',
      timesKey: 'Abdul_Basit_Mujawwad_128kbps',
      subdir: 'Abdul_Basit_Mujawwad_128kbps',
    ),
    HafsReciter(
      id: 'minshawy_murattal',
      name: 'Al-Minshawy (Murattal)',
      arName: 'المنشاوي (مرتل)',
      timesKey: 'Minshawy_Murattal_128kbps',
      subdir: 'Minshawy_Murattal_128kbps',
    ),
    HafsReciter(
      id: 'minshawy_mujawwad',
      name: 'Al-Minshawy (Mujawwad)',
      arName: 'المنشاوي (مجود)',
      timesKey: 'Minshawy_Mujawwad_192kbps',
      subdir: 'Minshawy_Mujawwad_192kbps',
    ),
    HafsReciter(
      id: 'minshawy_teacher',
      name: 'Al-Minshawy (Teacher)',
      arName: 'المنشاوي (معلم)',
      timesKey: 'Minshawy_Teacher_128kbps',
      subdir: 'Minshawy_Teacher_128kbps',
    ),
    HafsReciter(
      id: 'muaiqly',
      name: 'Maher Al-Muaiqly',
      arName: 'ماهر المعيقلي',
      timesKey: 'MaherAlMuaiqly128kbps',
      subdir: 'MaherAlMuaiqly128kbps',
    ),
    HafsReciter(
      id: 'basfar',
      name: 'Abdullah Basfar',
      arName: 'عبد الله بصفر',
      timesKey: 'Abdullah_Basfar_192kbps',
      subdir: 'Abdullah_Basfar_192kbps',
    ),
    HafsReciter(
      id: 'ajamy',
      name: 'Ahmed ibn Ali Al-Ajamy',
      arName: 'أحمد بن علي العجمي',
      timesKey: 'Ahmed_ibn_Ali_al_Ajamy_128kbps_ketaballah',
      subdir: 'Ahmed_ibn_Ali_al_Ajamy_128kbps',
    ),
    HafsReciter(
      id: 'ayyoub',
      name: 'Muhammad Ayyoub',
      arName: 'محمد أيوب',
      timesKey: 'Muhammad_Ayyoub_128kbps',
      subdir: 'Muhammad_Ayyoub_128kbps',
    ),
    HafsReciter(
      id: 'jibreel',
      name: 'Muhammad Jibreel',
      arName: 'محمد جبريل',
      timesKey: 'Muhammad_Jibreel_128kbps',
      subdir: 'Muhammad_Jibreel_128kbps',
    ),
    HafsReciter(
      id: 'rifai',
      name: 'Hani Al-Rifai',
      arName: 'هاني الرفاعي',
      timesKey: 'Hani_Rifai_192kbps',
      subdir: 'Hani_Rifai_192kbps',
    ),
    HafsReciter(
      id: 'abbad',
      name: 'Fares Abbad',
      arName: 'فارس عباد',
      timesKey: 'Fares_Abbad_64kbps',
      subdir: 'Fares_Abbad_64kbps',
    ),
    HafsReciter(
      id: 'hudhaify',
      name: 'Ali Al-Hudhaify',
      arName: 'علي الحذيفي',
      timesKey: 'Hudhaify_128kbps',
      subdir: 'Hudhaify_128kbps',
    ),
  ];

  static const List<AsbahaniReciter> asbahani = [
    AsbahaniReciter(
      id: 'tawfik',
      name: 'Tawfik Khouzaii (Asbahani)',
      arName: 'توفيق خوزعي (الأصبهاني)',
      timesKey: 'tawfik_khouzaii',
      owner: 'Iden09000',
      repo: 'tawfik_khouzaii',
      branch: 'master',
    ),
  ];

  static List<MushafReciter> of(MushafEdition ed) => switch (ed) {
    MushafEdition.warshAzraq => [
      for (final r in WarshReciterCatalog.all) _WarshAdapter(r),
    ],
    MushafEdition.hafs => hafs,
    MushafEdition.warshAsbahani => asbahani,
  };

  static String defaultId(MushafEdition ed) => switch (ed) {
    MushafEdition.warshAzraq => 'yacine',
    MushafEdition.hafs => 'alafasy',
    MushafEdition.warshAsbahani => 'tawfik',
  };

  /// Unknown ids fall back to the edition default so stored settings
  /// always resolve to a playable (or gracefully disabled) reciter.
  static MushafReciter ofId(MushafEdition ed, String? id) {
    for (final r in of(ed)) {
      if (r.id == id) return r;
    }
    final fallback = defaultId(ed);
    for (final r in of(ed)) {
      if (r.id == fallback) return r;
    }
    return of(ed).first;
  }
}
