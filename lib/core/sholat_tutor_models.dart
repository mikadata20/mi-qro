import 'package:flutter/foundation.dart';

import 'prayer_flow_models.dart';
import 'sholat_posture.dart';

/// Role when learning Niat (Munfarid = solo, Imam, Makmum).
enum SholatRoleVariant {
  munfarid,
  imam,
  makmum;

  String label({required bool isId}) {
    switch (this) {
      case SholatRoleVariant.munfarid:
        return isId ? 'Sendiri (Munfarid)' : 'Solo (Munfarid)';
      case SholatRoleVariant.imam:
        return isId ? 'Sebagai Imam' : 'As Imam';
      case SholatRoleVariant.makmum:
        return isId ? 'Sebagai Makmum' : 'As Makmum';
    }
  }
}

/// Single step in the Autonomous Sholat Tutor Player.
@immutable
class SholatTutorStep {
  final String id;
  final int stepIndex;
  final int rakaatNumber; // 1..4 (or final rakaat for Salam)
  final SholatPosture posture;
  final String titleId;
  final String titleEn;
  final String instructionId;
  final String instructionEn;
  final String arabicText;
  final String latinText;
  final String translationId;
  final String translationEn;
  final int durationSeconds;
  final int repeatCount;
  final int? quranSurah;
  final int? quranStartAyah;
  final int? quranEndAyah;
  final bool isFardhuRukun;

  const SholatTutorStep({
    required this.id,
    required this.stepIndex,
    required this.rakaatNumber,
    required this.posture,
    required this.titleId,
    required this.titleEn,
    required this.instructionId,
    required this.instructionEn,
    required this.arabicText,
    required this.latinText,
    required this.translationId,
    required this.translationEn,
    required this.durationSeconds,
    this.repeatCount = 1,
    this.quranSurah,
    this.quranStartAyah,
    this.quranEndAyah,
    this.isFardhuRukun = true,
  });

  bool get hasQuranRecitation => quranSurah != null;
  String title({required bool isId}) => isId ? titleId : titleEn;
  String instruction({required bool isId}) =>
      isId ? instructionId : instructionEn;
  String translation({required bool isId}) =>
      isId ? translationId : translationEn;
}

/// Generates complete Niat-to-Salam step-by-step autonomous curriculum
/// for all 5 daily Fardhu prayers.
class SholatTutorCurriculum {
  SholatTutorCurriculum._();

  static int rakaatCountFor(PrayerSlotKind slot) {
    switch (slot) {
      case PrayerSlotKind.subuh:
        return 2;
      case PrayerSlotKind.maghrib:
        return 3;
      case PrayerSlotKind.dzuhur:
      case PrayerSlotKind.ashar:
      case PrayerSlotKind.isya:
        return 4;
      case PrayerSlotKind.sunnah:
      case PrayerSlotKind.custom:
        return 2;
    }
  }

  static List<SholatTutorStep> buildSteps({
    required PrayerSlotKind slot,
    SholatRoleVariant role = SholatRoleVariant.munfarid,
    bool includeQunutSubuh = true,
    int firstRakaatSurah = 103, // Al-Asr (concise & melodic)
    int secondRakaatSurah = 112, // Al-Ikhlas
  }) {
    final PrayerSlotKind effectiveSlot =
        slot.isFiveDailyFardhu ? slot : PrayerSlotKind.subuh;
    final int totalRakaats = rakaatCountFor(effectiveSlot);
    final List<SholatTutorStep> steps = [];
    int idx = 0;

    void addStep({
      required String key,
      required int rakaat,
      required SholatPosture posture,
      required String titleId,
      required String titleEn,
      required String instructionId,
      required String instructionEn,
      required String arabic,
      required String latin,
      required String transId,
      required String transEn,
      required int durationSec,
      int repeat = 1,
      int? surah,
      int? startAyah,
      int? endAyah,
      bool rukun = true,
    }) {
      steps.add(
        SholatTutorStep(
          id: 'tutor_${effectiveSlot.name}_r${rakaat}_${idx}_$key',
          stepIndex: idx++,
          rakaatNumber: rakaat,
          posture: posture,
          titleId: titleId,
          titleEn: titleEn,
          instructionId: instructionId,
          instructionEn: instructionEn,
          arabicText: arabic,
          latinText: latin,
          translationId: transId,
          translationEn: transEn,
          durationSeconds: durationSec,
          repeatCount: repeat,
          quranSurah: surah,
          quranStartAyah: startAyah,
          quranEndAyah: endAyah,
          isFardhuRukun: rukun,
        ),
      );
    }

    // 1. Niat Sholat sesuai waktu & peran (Munfarid / Imam / Makmum)
    final niat = _buildNiatSpec(effectiveSlot, totalRakaats, role);
    addStep(
      key: 'niat',
      rakaat: 1,
      posture: SholatPosture.qiyamRead,
      titleId: niat.titleId,
      titleEn: niat.titleEn,
      instructionId:
          'Berdiri tegak menghadap kiblat, tenangkan hati lalu berniat sholat ${effectiveSlot.label(isId: true)}.',
      instructionEn:
          'Stand upright facing the Qiblah, calm your heart, and set the intention for ${effectiveSlot.label(isId: false)} prayer.',
      arabic: niat.arabic,
      latin: niat.latin,
      transId: niat.transId,
      transEn: niat.transEn,
      durationSec: 8,
    );

    // 2. Takbiratul Ihram
    addStep(
      key: 'takbir_ihram',
      rakaat: 1,
      posture: SholatPosture.takbir,
      titleId: 'Takbiratul Ihram',
      titleEn: 'Takbiratul Ihram (Opening Takbir)',
      instructionId:
          'Angkat kedua tangan sejajar daun telinga/bahu sambil mengucapkan Allahu Akbar.',
      instructionEn:
          'Raise both hands level with your ears or shoulders and say Allahu Akbar.',
      arabic: 'اللَّهُ أَكْبَرُ',
      latin: 'Allāhu Akbar',
      transId: 'Allah Mahabesar.',
      transEn: 'Allah is the Greatest.',
      durationSec: 4,
    );

    // 3. Doa Iftitah (Rakaat 1 saja)
    addStep(
      key: 'iftitah',
      rakaat: 1,
      posture: SholatPosture.qiyamRead,
      titleId: 'Doa Iftitah',
      titleEn: 'Opening Supplication (Iftitah)',
      instructionId:
          'Letakkan tangan kanan di atas tangan kiri di dada/perut, pandangan ke tempat sujud, baca doa iftitah.',
      instructionEn:
          'Fold right hand over left on your chest, look at the place of prostration, and recite Iftitah.',
      arabic:
          'اللَّهُ أَكْبَرُ كَبِيرًا وَالْحَمْدُ لِلَّهِ كَثِيرًا وَسُبْحَانَ اللَّهِ بُكْرَةً وَأَصِيلًا ۝ إِنِّي وَجَّهْتُ وَجْهِيَ لِلَّذِي فَطَرَ السَّمَاوَاتِ وَالْأَرْضَ حَنِيفًا مُسْلِمًا وَمَا أَنَا مِنَ الْمُشْرِكِينَ',
      latin:
          'Allāhu akbaru kabīrā, wal-ḥamdu lillāhi kathīrā, wa subḥānallāhi bukrataw wa aṣīlā. Innī wajjahtu wajhiya lillażī faṭaras-samāwāti wal-arḍa ḥanīfam muslimaw wa mā ana minal-musyrikīn.',
      transId:
          'Allah Mahabesar dengan sebesar-besarnya, segala puji bagi Allah sebanyak-banyaknya, Mahasuci Allah di waktu pagi dan petang. Aku hadapkan wajahku kepada Tuhan yang menciptakan langit dan bumi.',
      transEn:
          'Allah is Truly Great, all praise be to Allah in abundance, and glory be to Allah morning and evening.',
      durationSec: 16,
      rukun: false,
    );

    // Loop Rakaat 1 .. N
    for (int r = 1; r <= totalRakaats; r++) {
      final bool isSirr = effectiveSlot == PrayerSlotKind.dzuhur ||
          effectiveSlot == PrayerSlotKind.ashar ||
          ((effectiveSlot == PrayerSlotKind.maghrib ||
                  effectiveSlot == PrayerSlotKind.isya) &&
              r >= 3);

      // Al-Fatihah (wajib setiap rakaat)
      addStep(
        key: 'fatihah',
        rakaat: r,
        posture: SholatPosture.qiyamRead,
        titleId:
            'Rakaat $r • Al-Fatihah (${isSirr ? "Baca Pelan / Sirr" : "Jahr"})',
        titleEn:
            'Rakaat $r • Al-Fatihah (${isSirr ? "Silent / Sirr" : "Aloud / Jahr"})',
        instructionId: r == 1
            ? 'Awali dengan Ta\'awudz lalu baca Surah Al-Fatihah ayat 1–7 dengan tartil hingga "Aamiin".'
            : 'Berdiri tegak sedekap, lalu baca Surah Al-Fatihah ayat 1–7 hingga "Aamiin".',
        instructionEn: r == 1
            ? 'Begin with Ta\'awudh and recite Surah Al-Fatihah (1–7) clearly until "Ameen".'
            : 'Stand upright in Qiyam and recite Surah Al-Fatihah (1–7) clearly until "Ameen".',
        arabic:
            'بِسْمِ اللَّهِ الرَّحْمَٰنِ الرَّحِيمِ ۝ الْحَمْدُ لِلَّهِ رَبِّ الْعَالَمِينَ ۝ الرَّحْمَٰنِ الرَّحِيمِ ۝ مَالِكِ يَوْمِ الدِّينِ ۝ إِيَّاكَ نَعْبُدُ وَإِيَّاكَ نَسْتَعِينُ ۝ اهْدِنَا الصِّرَاطَ الْمُسْتَقِيمَ ۝ صِرَاطَ الَّذِينَ أَنْعَمْتَ عَلَيْهِمْ غَيْرِ الْمَغْضُوبِ عَلَيْهِمْ وَلَا الضَّالِّينَ',
        latin:
            'Bismillāhir-raḥmānir-raḥīm. Al-ḥamdu lillāhi rabbil-\'ālamīn. Ar-raḥmānir-raḥīm. Māliki yaumid-dīn. Iyyāka na\'budu wa iyyāka nasta\'īn. Ihdinaṣ-ṣirāṭal-mustaqīm. Ṣirāṭallażīna an\'amta \'alaihim ghairil-maghḍūbi \'alaihim wa laḍ-ḍāllīn. Āmīn.',
        transId:
            'Dengan nama Allah Yang Maha Pengasih, Maha Penyayang. Segala puji bagi Allah Tuhan seluruh alam... (Ayat 1–7)',
        transEn:
            'In the name of Allah, the Entirely Merciful, the Especially Merciful. All praise is due to Allah, Lord of the worlds...',
        durationSec: 26,
        surah: 1,
        startAyah: 1,
        endAyah: 7,
      );

      // Surah Pendek (hanya Rakaat 1 & 2)
      if (r <= 2) {
        final int surahNum = r == 1 ? firstRakaatSurah : secondRakaatSurah;
        final spec = _shortSurahSpec(surahNum);
        addStep(
          key: 'surah',
          rakaat: r,
          posture: SholatPosture.qiyamRead,
          titleId: 'Rakaat $r • ${spec.titleId}',
          titleEn: 'Rakaat $r • ${spec.titleEn}',
          instructionId:
              'Tetap berdiri sedekap dan baca ${spec.titleId} setelah Al-Fatihah.',
          instructionEn:
              'Remain standing calmly and recite ${spec.titleEn} after Al-Fatihah.',
          arabic: spec.arabic,
          latin: spec.latin,
          transId: spec.transId,
          transEn: spec.transEn,
          durationSec: spec.durationSec,
          surah: spec.surahNumber,
          startAyah: 1,
          endAyah: spec.ayahCount,
          rukun: false,
        );
      }

      // Ruku'
      addStep(
        key: 'ruku',
        rakaat: r,
        posture: SholatPosture.ruku,
        titleId: 'Rakaat $r • Ruku\' (3x)',
        titleEn: 'Rakaat $r • Ruku\' (Bowing 3x)',
        instructionId:
            'Ucapkan Allahu Akbar, bungkukkan badan hingga punggung rata 90° dengan tangan memegang lutut (tuma\'ninah).',
        instructionEn:
            'Say Allahu Akbar and bow smoothly until your back is flat at 90°, gripping both knees calmly.',
        arabic: 'سُبْحَانَ رَبِّيَ الْعَظِيمِ وَبِحَمْدِهِ (×٣)',
        latin: 'Allāhu Akbar • Subḥāna rabbiyal-\'aẓīmi wa biḥamdih (3x)',
        transId:
            'Mahasuci Tuhanku Yang Mahaagung dan dengan memuji kepada-Nya (dibaca 3x).',
        transEn:
            'Glory be to my Lord the Almighty, and praise be to Him (3 times).',
        durationSec: 11,
        repeat: 3,
      );

      // I'tidal
      addStep(
        key: 'itidal',
        rakaat: r,
        posture: SholatPosture.itidal,
        titleId: 'Rakaat $r • I\'tidal',
        titleEn: 'Rakaat $r • I\'tidal (Standing Erect)',
        instructionId:
            'Bangkit dari ruku\' sambil mengangkat tangan ucapkan Sami\'allahu liman hamidah, lalu luruskan tubuh membaca Rabbana lakal-hamd.',
        instructionEn:
            'Rise straight up from bowing saying Sami\'allahu liman hamidah, then stand upright and say Rabbana lakal-hamd.',
        arabic:
            'سَمِعَ اللَّهُ لِمَنْ حَمِدَهُ ۝ رَبَّنَا وَلَكَ الْحَمْدُ مِلْءَ السَّمَاوَاتِ وَمِلْءَ الْأَرْضِ',
        latin:
            'Sami\'allāhu liman ḥamidah • Rabbanā wa lakal-ḥamdu mil\'as-samāwāti wa mil\'al-arḍ.',
        transId:
            'Allah Maha Mendengar orang yang memuji-Nya. Ya Tuhan kami, bagi-Mu segala puji sepenuh langit dan bumi.',
        transEn:
            'Allah hears those who praise Him. Our Lord, to You be all praise filling the heavens and earth.',
        durationSec: 8,
      );

      // Qunut Subuh (khusus Subuh Rakaat 2 jika aktif)
      if (effectiveSlot == PrayerSlotKind.subuh && r == 2 && includeQunutSubuh) {
        addStep(
          key: 'qunut',
          rakaat: r,
          posture: SholatPosture.qunut,
          titleId: 'Rakaat 2 • Doa Qunut Subuh',
          titleEn: 'Rakaat 2 • Fajr Qunut Supplication',
          instructionId:
              'Setelah I\'tidal Rakaat ke-2 Subuh, angkat kedua telapak tangan ke atas setinggi dada dan baca Doa Qunut.',
          instructionEn:
              'After rising to I\'tidal in Fajr Rakaat 2, lift both palms upward and recite the Qunut supplication.',
          arabic:
              'اللَّهُمَّ اهْدِنِي فِيمَنْ هَدَيْتَ، وَعَافِنِي فِيمَنْ عَافَيْتَ، وَتَوَلَّنِي فِيمَنْ تَوَلَّيْتَ، وَبَارِكْ لِي فِيمَا أَعْطَيْتَ، وَقِنِي شَرَّ مَا قَضَيْتَ',
          latin:
              'Allāhummahdinī fīman hadait, wa \'āfinī fīman \'āfait, wa tawallanī fīman tawallait, wa bārik lī fīmā a\'ṭait, wa qinī syarra mā qaḍait.',
          transId:
              'Ya Allah, berilah aku petunjuk sebagaimana orang yang telah Engkau beri petunjuk, berilah kesehatan, lindungi aku, berkahilah pemberian-Mu, dan jauhkan aku dari keburukan ketetapan.',
          transEn:
              'O Allah, guide me among those You have guided, grant me well-being, take care of me, bless what You have given me, and protect me.',
          durationSec: 18,
          rukun: false,
        );
      }

      // Sujud Pertama
      addStep(
        key: 'sujud1',
        rakaat: r,
        posture: SholatPosture.sujud1,
        titleId: 'Rakaat $r • Sujud Pertama (3x)',
        titleEn: 'Rakaat $r • First Prostration (3x)',
        instructionId:
            'Ucapkan Allahu Akbar lalu sujud: tempelkan dahi & hidung, kedua telapak tangan, kedua lutut, dan ujung jari kaki ke sajadah.',
        instructionEn:
            'Say Allahu Akbar and prostrate with forehead & nose, both palms, both knees, and toes firmly touching the mat.',
        arabic: 'سُبْحَانَ رَبِّيَ الْأَعْلَى وَبِحَمْدِهِ (×٣)',
        latin: 'Allāhu Akbar • Subḥāna rabbiyal-a\'lā wa biḥamdih (3x)',
        transId:
            'Mahasuci Tuhanku Yang Mahatinggi dan dengan memuji kepada-Nya (dibaca 3x).',
        transEn:
            'Glory be to my Lord Most High, and praise be to Him (3 times).',
        durationSec: 11,
        repeat: 3,
      );

      // Duduk Antara Dua Sujud
      addStep(
        key: 'duduk',
        rakaat: r,
        posture: SholatPosture.dudukAntaraDuaSujud,
        titleId: 'Rakaat $r • Duduk Antara Dua Sujud',
        titleEn: 'Rakaat $r • Sitting Between Two Sujuds',
        instructionId:
            'Bangun ucapkan Allahu Akbar, duduk tenang di atas kaki kiri (iftirasy) dengan telapak kaki kanan tegak, tangan di atas paha.',
        instructionEn:
            'Rise saying Allahu Akbar and sit calmly on your left foot with the right foot upright and hands resting on thighs.',
        arabic:
            'رَبِّ اغْفِرْ لِي وَارْحَمْنِي وَاجْبُرْنِي وَارْفَعْنِي وَارْزُقْنِي وَاهْدِنِي وَعَافِنِي وَاعْفُ عَنِّي',
        latin:
            'Rabbighfirlī warḥamnī wajburnī warfa\'nī warzuqnī wahdinī wa \'āfinī wa\'fu \'annī.',
        transId:
            'Ya Tuhanku, ampunilah aku, rahmatilah aku, cukupilah kekuranganku, angkat derajatku, beri rezeki, petunjuk, kesehatan dan maafkan aku.',
        transEn:
            'My Lord, forgive me, have mercy on me, mend my affairs, raise my rank, provide for me, guide me, and pardon me.',
        durationSec: 10,
      );

      // Sujud Kedua
      addStep(
        key: 'sujud2',
        rakaat: r,
        posture: SholatPosture.sujud2,
        titleId: 'Rakaat $r • Sujud Kedua (3x)',
        titleEn: 'Rakaat $r • Second Prostration (3x)',
        instructionId:
            'Ucapkan Allahu Akbar dan kembali sujud kedua dengan tenang (tuma\'ninah), lalu bersiap bangun atau duduk Tasyahud.',
        instructionEn:
            'Say Allahu Akbar and perform the second prostration calmly before rising or sitting for Tashahhud.',
        arabic: 'سُبْحَانَ رَبِّيَ الْأَعْلَى وَبِحَمْدِهِ (×٣)',
        latin: 'Allāhu Akbar • Subḥāna rabbiyal-a\'lā wa biḥamdih (3x)',
        transId:
            'Mahasuci Tuhanku Yang Mahatinggi dan dengan memuji kepada-Nya (dibaca 3x).',
        transEn:
            'Glory be to my Lord Most High, and praise be to Him (3 times).',
        durationSec: 11,
        repeat: 3,
      );

      // Tasyahud Awal (setelah Rakaat 2 pada sholat 3R / 4R)
      if (r == 2 && totalRakaats >= 3) {
        addStep(
          key: 'tasyahud_awal',
          rakaat: r,
          posture: SholatPosture.tasyahudAwal,
          titleId: 'Duduk Tasyahud Awal',
          titleEn: 'First Tashahhud Sitting',
          instructionId:
              'Duduk iftirasy setelah sujud kedua Rakaat 2, acungkan jari telunjuk kanan saat membaca "illallah".',
          instructionEn:
              'Sit calmly after the second Sujud of Rakaat 2, raising your right index finger during Tashahhud.',
          arabic:
              'التَّحِيَّاتُ الْمُبَارَكَاتُ الصَّلَوَاتُ الطَّيِّبَاتُ لِلَّهِ ۝ السَّلَامُ عَلَيْكَ أَيُّهَا النَّبِيُّ وَرَحْمَةُ اللَّهِ وَبَرَكَاتُهُ ۝ السَّلَامُ عَلَيْنَا وَعَلَى عِبَادِ اللَّهِ الصَّالِحِينَ ۝ أَشْهَدُ أَنْ لَا إِلَٰهَ إِلَّا اللَّهُ وَأَشْهَدُ أَنَّ مُحَمَّدًا رَسُولُ اللَّهِ ۝ اللَّهُمَّ صَلِّ عَلَى مُحَمَّدٍ',
          latin:
              'At-taḥiyyātul-mubārakātuṣ-ṣalawātuṭ-ṭayyibātu lillāh. As-salāmu \'alaika ayyuhan-nabiyyu wa raḥmatullāhi wa barakātuh. As-salāmu \'alainā wa \'alā \'ibādillāhiṣ-ṣāliḥīn. Asyhadu allā ilāha illallāh wa asyhadu anna Muḥammadar-rasūlullāh. Allāhumma ṣalli \'alā Muḥammad.',
          transId:
              'Segala penghormatan yang penuh berkah, rahmat, dan kebaikan hanya milik Allah. Aku bersaksi tiada Tuhan selain Allah dan Muhammad utusan Allah. Ya Allah curahkan shalawat atas Nabi Muhammad.',
          transEn:
              'All blessed greetings, prayers and pure words belong to Allah... I bear witness there is no deity worthy of worship except Allah and Muhammad is His Messenger.',
          durationSec: 20,
          rukun: false,
        );
      }

      // Tasyahud Akhir (pada rakaat terakhir)
      if (r == totalRakaats) {
        addStep(
          key: 'tasyahud_akhir',
          rakaat: r,
          posture: SholatPosture.tasyahudAkhir,
          titleId: 'Duduk Tasyahud Akhir & Shalawat',
          titleEn: 'Final Tashahhud & Salawat Ibrahimiyah',
          instructionId:
              'Duduk tawarruk (kaki kiri masuk di bawah kaki kanan yang tegak), baca Tasyahud lengkap dan Shalawat Ibrahimiyah.',
          instructionEn:
              'Sit in Tawarruk posture, recite the full Tashahhud, Salawat Ibrahimiyah, and final supplication before Salam.',
          arabic:
              'التَّحِيَّاتُ الْمُبَارَكَاتُ الصَّلَوَاتُ الطَّيِّبَاتُ لِلَّهِ ... أَشْهَدُ أَنْ لَا إِلَٰهَ إِلَّا اللَّهُ وَأَشْهَدُ أَنَّ مُحَمَّدًا رَسُولُ اللَّهِ ۝ اللَّهُمَّ صَلِّ عَلَى مُحَمَّدٍ وَعَلَى آلِ مُحَمَّدٍ، كَمَا صَلَّيْتَ عَلَى إِبْرَاهِيمَ وَعَلَى آلِ إِبْرَاهِيمَ، إِنَّكَ حَمِيدٌ مَجِيدٌ',
          latin:
              'At-taḥiyyātul-mubārakātuṣ-ṣalawātuṭ-ṭayyibātu lillāh... Asyhadu allā ilāha illallāh wa asyhadu anna Muḥammadar-rasūlullāh. Allāhumma ṣalli \'alā Muḥammad wa \'alā āli Muḥammad, kamā ṣallaita \'alā Ibrāhīm wa \'alā āli Ibrāhīm, innaka ḥamīdun majīd.',
          transId:
              'Baca Tasyahud lengkap, dilanjutkan Shalawat Ibrahimiyah memohon keberkahan bagi Nabi Muhammad SAW dan keluarga beliau sebagaimana Nabi Ibrahim AS.',
          transEn:
              'Recite complete Tashahhud followed by Salawat Ibrahimiyah asking Allah to bless Prophet Muhammad and his family as He blessed Ibrahim.',
          durationSec: 26,
        );
      }
    }

    // Salam Kanan & Kiri
    addStep(
      key: 'salam',
      rakaat: totalRakaats,
      posture: SholatPosture.salam,
      titleId: 'Salam ke Kanan & ke Kiri',
      titleEn: 'Salam (Right & Left)',
      instructionId:
          'Tolehkan kepala ke kanan hingga pipi kanan tampak dari belakang sambil mengucap salam, lalu toleh ke kiri mengucap salam kedua.',
      instructionEn:
          'Turn your head smoothly to the right saying the Salam, then turn to the left repeating the Salam.',
      arabic: 'السَّلَامُ عَلَيْكُمْ وَرَحْمَةُ اللَّهِ',
      latin: 'As-salāmu \'alaikum wa raḥmatullāh (Kanan lalu Kiri)',
      transId:
          'Semoga keselamatan dan rahmat Allah tercurah atas kalian (sholat selesai dengan tertib & khusyuk).',
      transEn: 'Peace and mercy of Allah be upon you (Right then Left).',
      durationSec: 8,
      repeat: 2,
    );

    return steps;
  }

  static _NiatSpec _buildNiatSpec(
    PrayerSlotKind slot,
    int rakaats,
    SholatRoleVariant role,
  ) {
    final (String arName, String latName, String idName, String enName) =
        switch (slot) {
      PrayerSlotKind.subuh => ('الصُّبْحِ', 'ṣubḥi', 'Subuh', 'Fajr'),
      PrayerSlotKind.dzuhur => ('الظُّهْرِ', 'ẓuhri', 'Dzuhur', 'Dhuhr'),
      PrayerSlotKind.ashar => ('الْعَصْرِ', '\'aṣri', 'Ashar', 'Asr'),
      PrayerSlotKind.maghrib => ('الْمَغْرِبِ', 'maghribi', 'Maghrib', 'Maghrib'),
      PrayerSlotKind.isya => ('الْعِشَاءِ', '\'isyā\'i', 'Isya', 'Isha'),
      _ => ('الصُّبْحِ', 'ṣubḥi', 'Subuh', 'Fajr'),
    };

    final (String arRakaat, String latRakaat) = switch (rakaats) {
      2 => ('رَكْعَتَيْنِ', 'rak\'ataini'),
      3 => ('ثَلَاثَ رَكَعَاتٍ', 'tsalātsa raka\'ātin'),
      _ => ('أَرْبَعَ رَكَعَاتٍ', 'arba\'a raka\'ātin'),
    };

    final String arRole = switch (role) {
      SholatRoleVariant.munfarid => '',
      SholatRoleVariant.imam => 'إِمَامًا ',
      SholatRoleVariant.makmum => 'مَأْمُومًا ',
    };
    final String latRole = switch (role) {
      SholatRoleVariant.munfarid => '',
      SholatRoleVariant.imam => 'imāman ',
      SholatRoleVariant.makmum => 'ma\'mūman ',
    };
    final String idRole = switch (role) {
      SholatRoleVariant.munfarid => '',
      SholatRoleVariant.imam => ' sebagai imam',
      SholatRoleVariant.makmum => ' sebagai makmum',
    };
    final String enRole = switch (role) {
      SholatRoleVariant.munfarid => '',
      SholatRoleVariant.imam => ' as Imam',
      SholatRoleVariant.makmum => ' as Makmum',
    };

    return _NiatSpec(
      titleId: 'Niat Sholat $idName ($rakaats Rakaat)',
      titleEn: '$enName Prayer Intention ($rakaats Rakaats)',
      arabic:
          'أُصَلِّي فَرْضَ $arName $arRakaat مُسْتَقْبِلَ الْقِبْلَةِ أَدَاءً $arRoleلِلَّهِ تَعَالَى',
      latin:
          'Uṣallī farḍaṣ-$latName $latRakaat mustaqbilal qiblati adā\'an ${latRole}lillāhi ta\'ālā.',
      transId:
          'Aku berniat sholat fardhu $idName $rakaats rakaat menghadap kiblat$idRole karena Allah Ta\'ala.',
      transEn:
          'I intend to perform the obligatory $enName prayer of $rakaats rakaats facing Qiblah$enRole for Allah.',
    );
  }

  static _SurahStepSpec _shortSurahSpec(int surah) {
    switch (surah) {
      case 103: // Al-Asr
        return const _SurahStepSpec(
          surahNumber: 103,
          ayahCount: 3,
          titleId: 'Surah Al-\'Ashr (1–3)',
          titleEn: 'Surah Al-\'Asr (1–3)',
          arabic:
              'وَالْعَصْرِ ۝ إِنَّ الْإِنسَانَ لَفِي خُسْرٍ ۝ إِلَّا الَّذِينَ آمَنُوا وَعَمِلُوا الصَّالِحَاتِ وَتَوَاصَوْا بِالْحَقِّ وَتَوَاصَوْا بِالصَّبْرِ',
          latin:
              'Wal-\'aṣr. Innal-insāna lafī khusr. Illallażīna āmanū wa \'amiluṣ-ṣāliḥāti wa tawāṣau bil-ḥaqqi wa tawāṣau biṣ-ṣabr.',
          transId:
              'Demi masa. Sungguh manusia berada dalam kerugian, kecuali orang-orang yang beriman dan beramal saleh serta saling menasihati dalam kebenaran dan kesabaran.',
          transEn:
              'By time, indeed mankind is in loss, except those who believe and do righteous deeds and advise each other to truth and patience.',
          durationSec: 15,
        );
      case 108: // Al-Kautsar
        return const _SurahStepSpec(
          surahNumber: 108,
          ayahCount: 3,
          titleId: 'Surah Al-Kautsar (1–3)',
          titleEn: 'Surah Al-Kawthar (1–3)',
          arabic:
              'إِنَّا أَعْطَيْنَاكَ الْكَوْثَرَ ۝ فَصَلِّ لِرَبِّكَ وَانْحَرْ ۝ إِنَّ شَانِئَكَ هُوَ الْأَبْتَرُ',
          latin:
              'Innā a\'ṭainākal-kauṡar. Faṣalli lirabbika wanḥar. Inna syāni\'aka huwal-abtar.',
          transId:
              'Sungguh Kami telah memberimu nikmat yang banyak. Maka dirikanlah sholat karena Tuhanmu dan berkurbanlah.',
          transEn:
              'Indeed, We have granted you al-Kawthar. So pray to your Lord and sacrifice.',
          durationSec: 12,
        );
      case 113: // Al-Falaq
        return const _SurahStepSpec(
          surahNumber: 113,
          ayahCount: 5,
          titleId: 'Surah Al-Falaq (1–5)',
          titleEn: 'Surah Al-Falaq (1–5)',
          arabic:
              'قُلْ أَعُوذُ بِرَبِّ الْفَلَقِ ۝ مِن شَرِّ مَا خَلَقَ ۝ وَمِن شَرِّ غَاسِقٍ إِذَا وَقَبَ ۝ وَمِن شَرِّ النَّفَّاثَاتِ فِي الْعُقَدِ ۝ وَمِن شَرِّ حَاسِدٍ إِذَا حَسَدَ',
          latin:
              'Qul a\'ūżu birabbil-falaq. Min syarri mā khalaq. Wa min syarri ghāsiqin iżā waqab. Wa min syarrin-naffāṡāti fil-\'uqad. Wa min syarri ḥāsidin iżā ḥasad.',
          transId:
              'Katakanlah: Aku berlindung kepada Tuhan yang menguasai waktu subuh, dari kejahatan makhluk-Nya...',
          transEn:
              'Say: I seek refuge in the Lord of daybreak from the evil of that which He created...',
          durationSec: 16,
        );
      case 112:
      default: // Al-Ikhlas
        return const _SurahStepSpec(
          surahNumber: 112,
          ayahCount: 4,
          titleId: 'Surah Al-Ikhlas (1–4)',
          titleEn: 'Surah Al-Ikhlas (1–4)',
          arabic:
              'قُلْ هُوَ اللَّهُ أَحَدٌ ۝ اللَّهُ الصَّمَدُ ۝ لَمْ يَلِدْ وَلَمْ يُولَدْ ۝ وَلَمْ يَكُن لَّهُ كُفُوًا أَحَدٌ',
          latin:
              'Qul huwallāhu aḥad. Allāhuṣ-ṣamad. Lam yalid wa lam yūlad. Wa lam yakul lahū kufuwan aḥad.',
          transId:
              'Katakanlah: Dialah Allah Yang Maha Esa. Allah tempat meminta segala sesuatu. Dia tidak beranak dan tidak pula diperanakkan.',
          transEn:
              'Say: He is Allah, the One. Allah, the Eternal Refuge. He neither begets nor is born.',
          durationSec: 13,
        );
    }
  }
}

class _NiatSpec {
  final String titleId;
  final String titleEn;
  final String arabic;
  final String latin;
  final String transId;
  final String transEn;

  const _NiatSpec({
    required this.titleId,
    required this.titleEn,
    required this.arabic,
    required this.latin,
    required this.transId,
    required this.transEn,
  });
}

class _SurahStepSpec {
  final int surahNumber;
  final int ayahCount;
  final String titleId;
  final String titleEn;
  final String arabic;
  final String latin;
  final String transId;
  final String transEn;
  final int durationSec;

  const _SurahStepSpec({
    required this.surahNumber,
    required this.ayahCount,
    required this.titleId,
    required this.titleEn,
    required this.arabic,
    required this.latin,
    required this.transId,
    required this.transEn,
    required this.durationSec,
  });
}
