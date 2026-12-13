/// Structured offline catalog for **Al-Ma'tsurat** (Pagi & Petang, Sughro & Kubro).
///
/// Quranic passages reference `(surah, startAyah, endAyah)` directly so they are
/// loaded from the app's local `QuranRepository` and tracked word-by-word using
/// the Mode Prayer `HighlightingController` backlight engine.
/// Prophetic adhkar items use Voice Dzikir (Smart Phrase VAD + Blink + Beep).
enum AlMatsuratTime { pagi, petang }

enum AlMatsuratVariant { sughro, kubro }

class AlMatsuratItem {
  final String id;
  final String titleId;
  final String titleEn;
  final int repeatCount;
  final bool kubroOnly;
  final bool isLongDua;

  /// Non-null when this item is a Quran passage tracked by Mode Prayer's
  /// `HighlightingController` word-by-word backlight engine.
  final int? quranSurah;
  final int? quranStartAyah;
  final int? quranEndAyah;

  /// Arabic text for Prophetic dhikr (null for Quran items loaded from repo).
  final String? arabicPagi;
  final String? arabicPetang;
  final String summaryId;
  final String summaryEn;

  const AlMatsuratItem({
    required this.id,
    required this.titleId,
    required this.titleEn,
    required this.repeatCount,
    this.kubroOnly = false,
    this.isLongDua = false,
    this.quranSurah,
    this.quranStartAyah,
    this.quranEndAyah,
    this.arabicPagi,
    this.arabicPetang,
    required this.summaryId,
    required this.summaryEn,
  });

  bool get isQuranPassage =>
      quranSurah != null && quranStartAyah != null && quranEndAyah != null;

  String arabicFor(AlMatsuratTime time) {
    if (time == AlMatsuratTime.petang &&
        arabicPetang != null &&
        arabicPetang!.isNotEmpty) {
      return arabicPetang!;
    }
    return arabicPagi ?? '';
  }
}

class AlMatsuratCatalog {
  AlMatsuratCatalog._();

  /// Auto-selects Pagi (03:00–14:59) or Petang (15:00–02:59) from device clock.
  static AlMatsuratTime defaultTimeFor(DateTime now) =>
      (now.hour >= 3 && now.hour < 15)
          ? AlMatsuratTime.pagi
          : AlMatsuratTime.petang;

  static List<AlMatsuratItem> itemsFor(AlMatsuratVariant variant) {
    if (variant == AlMatsuratVariant.kubro) return allItems;
    return allItems.where((e) => !e.kubroOnly).toList(growable: false);
  }

  static const List<AlMatsuratItem> allItems = [
    AlMatsuratItem(
      id: 'taawudz',
      titleId: 'Ta\'awwudz',
      titleEn: 'Seeking Refuge',
      repeatCount: 1,
      arabicPagi:
          'أَعُوذُ بِاللَّهِ السَّمِيعِ الْعَلِيمِ مِنَ الشَّيْطَانِ الرَّجِيمِ',
      summaryId:
          'Berlindung kepada Allah Yang Maha Mendengar lagi Maha Mengetahui dari godaan syaitan.',
      summaryEn:
          'Seeking refuge in Allah, the All-Hearing and All-Knowing, from the accursed devil.',
    ),
    AlMatsuratItem(
      id: 'al_fatihah',
      titleId: 'QS. Al-Fatihah (1:1–7)',
      titleEn: 'Surah Al-Fatihah (1:1–7)',
      repeatCount: 1,
      quranSurah: 1,
      quranStartAyah: 1,
      quranEndAyah: 7,
      summaryId: 'Pembuka Al-Qur\'an — dilacak kata-per-kata oleh AI Mode Prayer.',
      summaryEn: 'The Opening — tracked word-by-word with Mode Prayer AI.',
    ),
    AlMatsuratItem(
      id: 'al_baqarah_1_5',
      titleId: 'QS. Al-Baqarah (2:1–5)',
      titleEn: 'Surah Al-Baqarah (2:1–5)',
      repeatCount: 1,
      quranSurah: 2,
      quranStartAyah: 1,
      quranEndAyah: 5,
      summaryId: 'Ciri orang bertakwa yang mendapat petunjuk dan keberuntungan.',
      summaryEn: 'Qualities of the righteous who receive guidance and success.',
    ),
    AlMatsuratItem(
      id: 'ayat_kursi',
      titleId: 'Ayat Kursi (QS. Al-Baqarah 2:255)',
      titleEn: 'Ayat Al-Kursi (2:255)',
      repeatCount: 1,
      quranSurah: 2,
      quranStartAyah: 255,
      quranEndAyah: 255,
      summaryId: 'Ayat penjagaan agung tentang keesaan dan kekuasaan Allah.',
      summaryEn: 'The Verse of the Throne affirming Allah\'s sovereignty.',
    ),
    AlMatsuratItem(
      id: 'al_baqarah_256_257',
      titleId: 'QS. Al-Baqarah (2:256–257)',
      titleEn: 'Surah Al-Baqarah (2:256–257)',
      repeatCount: 1,
      kubroOnly: true,
      quranSurah: 2,
      quranStartAyah: 256,
      quranEndAyah: 257,
      summaryId: 'Allah pelindung orang beriman dari kegelapan menuju cahaya.',
      summaryEn: 'Allah is the ally of believers, guiding them into light.',
    ),
    AlMatsuratItem(
      id: 'al_baqarah_284_286',
      titleId: 'QS. Al-Baqarah (2:284–286)',
      titleEn: 'Surah Al-Baqarah (2:284–286)',
      repeatCount: 1,
      quranSurah: 2,
      quranStartAyah: 284,
      quranEndAyah: 286,
      summaryId: 'Penutup Al-Baqarah — permohonan ampun, rahmat, dan keringanan beban.',
      summaryEn: 'Closing verses of Al-Baqarah seeking mercy and forgiveness.',
    ),
    AlMatsuratItem(
      id: 'al_ikhlas',
      titleId: 'QS. Al-Ikhlas (112:1–4)',
      titleEn: 'Surah Al-Ikhlas (112:1–4)',
      repeatCount: 3,
      quranSurah: 112,
      quranStartAyah: 1,
      quranEndAyah: 4,
      summaryId: 'Pemurnian tauhid kepada Allah Yang Maha Esa (3×).',
      summaryEn: 'Pure monotheism in Allah the One (3×).',
    ),
    AlMatsuratItem(
      id: 'al_falaq',
      titleId: 'QS. Al-Falaq (113:1–5)',
      titleEn: 'Surah Al-Falaq (113:1–5)',
      repeatCount: 3,
      quranSurah: 113,
      quranStartAyah: 1,
      quranEndAyah: 5,
      summaryId: 'Perlindungan dari kejahatan makhluk, malam, sihir, dan dengki (3×).',
      summaryEn: 'Refuge from harm of creation, darkness, and envy (3×).',
    ),
    AlMatsuratItem(
      id: 'an_nas',
      titleId: 'QS. An-Nas (114:1–6)',
      titleEn: 'Surah An-Nas (114:1–6)',
      repeatCount: 3,
      quranSurah: 114,
      quranStartAyah: 1,
      quranEndAyah: 6,
      summaryId: 'Perlindungan dari bisikan keburukan jin dan manusia (3×).',
      summaryEn: 'Refuge from whisperings of jinn and humankind (3×).',
    ),
    AlMatsuratItem(
      id: 'ashbahna_mulku',
      titleId: 'Dzikir Pagi / Petang (Al-Mulk)',
      titleEn: 'Morning / Evening Sovereignty Dhikr',
      repeatCount: 3,
      isLongDua: true,
      arabicPagi:
          'أَصْبَحْنَا وَأَصْبَحَ الْمُلْكُ لِلَّهِ وَالْحَمْدُ لِلَّهِ لَا شَرِيكَ لَهُ لَا إِلَهَ إِلَّا هُوَ وَإِلَيْهِ النُّشُورُ',
      arabicPetang:
          'أَمْسَيْنَا وَأَمْسَى الْمُلْكُ لِلَّهِ وَالْحَمْدُ لِلَّهِ لَا شَرِيكَ لَهُ لَا إِلَهَ إِلَّا هُوَ وَإِلَيْهِ الْمَصِيرُ',
      summaryId: 'Mengakui segala kerajaan dan pujian hanya milik Allah (3×).',
      summaryEn: 'Affirming all dominion and praise belong to Allah alone (3×).',
    ),
    AlMatsuratItem(
      id: 'fithratil_islam',
      titleId: 'Dzikir Fithrah Islam',
      titleEn: 'Dhikr of Islamic Fitrah',
      repeatCount: 3,
      isLongDua: true,
      arabicPagi:
          'أَصْبَحْنَا عَلَى فِطْرَةِ الْإِسْلَامِ وَكَلِمَةِ الْإِخْلَاصِ وَعَلَى دِينِ نَبِيِّنَا مُحَمَّدٍ صَلَّى اللَّهُ عَلَيْهِ وَسَلَّمَ وَعَلَى مِلَّةِ أَبِينَا إِبْرَاهِيمَ حَنِيفًا وَمَا كَانَ مِنَ الْمُشْرِكِينَ',
      arabicPetang:
          'أَمْسَيْنَا عَلَى فِطْرَةِ الْإِسْلَامِ وَكَلِمَةِ الْإِخْلَاصِ وَعَلَى دِينِ نَبِيِّنَا مُحَمَّدٍ صَلَّى اللَّهُ عَلَيْهِ وَسَلَّمَ وَعَلَى مِلَّةِ أَبِينَا إِبْرَاهِيمَ حَنِيفًا وَمَا كَانَ مِنَ الْمُشْرِكِينَ',
      summaryId: 'Meneguhkan diri di atas fithrah Islam dan kalimat ikhlas (3×).',
      summaryEn: 'Reaffirming faith upon the fitrah of Islam and sincerity (3×).',
    ),
    AlMatsuratItem(
      id: 'nikmat_afiyah',
      titleId: 'Doa Nikmat & Afiyah',
      titleEn: 'Supplication for Blessings & Protection',
      repeatCount: 3,
      isLongDua: true,
      arabicPagi:
          'اللَّهُمَّ إِنِّي أَصْبَحْتُ مِنْكَ فِي نِعْمَةٍ وَعَافِيَةٍ وَسِتْرٍ فَأَتِمَّ عَلَيَّ نِعْمَتَكَ وَعَافِيَتَكَ وَسِتْرَكَ فِي الدُّنْيَا وَالْآخِرَةِ',
      arabicPetang:
          'اللَّهُمَّ إِنِّي أَمْسَيْتُ مِنْكَ فِي نِعْمَةٍ وَعَافِيَةٍ وَسِتْرٍ فَأَتِمَّ عَلَيَّ نِعْمَتَكَ وَعَافِيَتَكَ وَسِتْرَكَ فِي الدُّنْيَا وَالْآخِرَةِ',
      summaryId: 'Memohon penyempurnaan nikmat, keselamatan, dan penjagaan aib (3×).',
      summaryEn: 'Asking Allah to complete His blessings and protection (3×).',
    ),
    AlMatsuratItem(
      id: 'syukur_nikmat',
      titleId: 'Doa Syukur Nikmat',
      titleEn: 'Gratitude for Daily Blessings',
      repeatCount: 3,
      isLongDua: true,
      arabicPagi:
          'اللَّهُمَّ مَا أَصْبَحَ بِي مِنْ نِعْمَةٍ أَوْ بِأَحَدٍ مِنْ خَلْقِكَ فَمِنْكَ وَحْدَكَ لَا شَرِيكَ لَكَ فَلَكَ الْحَمْدُ وَلَكَ الشُّكْرُ',
      arabicPetang:
          'اللَّهُمَّ مَا أَمْسَى بِي مِنْ نِعْمَةٍ أَوْ بِأَحَدٍ مِنْ خَلْقِكَ فَمِنْكَ وَحْدَكَ لَا شَرِيكَ لَكَ فَلَكَ الْحَمْدُ وَلَكَ الشُّكْرُ',
      summaryId: 'Menisbatkan seluruh nikmat hanya kepada Allah semata (3×).',
      summaryEn: 'Acknowledging every blessing comes solely from Allah (3×).',
    ),
    AlMatsuratItem(
      id: 'hamd_jalal',
      titleId: 'Pujian Keagungan Allah',
      titleEn: 'Praise of Divine Majesty',
      repeatCount: 3,
      arabicPagi:
          'يَا رَبِّ لَكَ الْحَمْدُ كَمَا يَنْبَغِي لِجَلَالِ وَجْهِكَ وَعَظِيمِ سُلْطَانِكَ',
      summaryId: 'Memuji Allah sesuai kebesaran dan keagungan kekuasaan-Nya (3×).',
      summaryEn: 'Praising Allah befitting His majesty and sovereignty (3×).',
    ),
    AlMatsuratItem(
      id: 'radhitu_billah',
      titleId: 'Ikrar Ridha',
      titleEn: 'Declaration of Contentment',
      repeatCount: 3,
      arabicPagi:
          'رَضِيتُ بِاللَّهِ رَبًّا وَبِالْإِسْلَامِ دِينًا وَبِمُحَمَّدٍ نَبِيًّا وَرَسُولًا',
      summaryId: 'Ridha Allah sebagai Rabb, Islam sebagai agama, dan Muhammad sebagai Rasul (3×).',
      summaryEn: 'Pleased with Allah as Lord, Islam as religion, and Muhammad as Messenger (3×).',
    ),
    AlMatsuratItem(
      id: 'subhanallah_adada',
      titleId: 'Tasbih Seberat Arsy',
      titleEn: 'Glorification by Creation Count',
      repeatCount: 3,
      arabicPagi:
          'سُبْحَانَ اللَّهِ وَبِحَمْدِهِ عَدَدَ خَلْقِهِ وَرِضَا نَفْسِهِ وَزِنَةَ عَرْشِهِ وَمِدَادَ كَلِمَاتِهِ',
      summaryId: 'Maha Suci Allah sebanyak jumlah makhluk dan seberat Arsy-Nya (3×).',
      summaryEn: 'Glory and praise to Allah as numerous as His creation (3×).',
    ),
    AlMatsuratItem(
      id: 'bismillah_la_yadhurru',
      titleId: 'Doa Penjagaan dari Bahaya',
      titleEn: 'Protection from All Harm',
      repeatCount: 3,
      arabicPagi:
          'بِسْمِ اللَّهِ الَّذِي لَا يَضُرُّ مَعَ اسْمِهِ شَيْءٌ فِي الْأَرْضِ وَلَا فِي السَّمَاءِ وَهُوَ السَّمِيعُ الْعَلِيمُ',
      summaryId: 'Memohon perlindungan dengan nama Allah dari segala mudharat (3×).',
      summaryEn: 'Seeking protection in Allah\'s Name from earthly and heavenly harm (3×).',
    ),
    AlMatsuratItem(
      id: 'audzu_bikalimatillah',
      titleId: 'Perlindungan Kalimat Sempurna',
      titleEn: 'Refuge in Perfect Words',
      repeatCount: 3,
      kubroOnly: true,
      arabicPagi:
          'أَعُوذُ بِكَلِمَاتِ اللَّهِ التَّامَّاتِ مِنْ شَرِّ مَا خَلَقَ',
      summaryId: 'Berlindung dengan kalimat Allah yang sempurna dari kejahatan makhluk (3×).',
      summaryEn: 'Seeking refuge in Allah\'s perfect words from evil of creation (3×).',
    ),
    AlMatsuratItem(
      id: 'sayyidul_istighfar',
      titleId: 'Sayyidul Istighfar',
      titleEn: 'Master Supplication for Forgiveness',
      repeatCount: 1,
      isLongDua: true,
      arabicPagi:
          'اللَّهُمَّ أَنْتَ رَبِّي لَا إِلَهَ إِلَّا أَنْتَ خَلَقْتَنِي وَأَنَا عَبْدُكَ وَأَنَا عَلَى عَهْدِكَ وَوَعْدِكَ مَا اسْتَطَعْتُ أَعُوذُ بِكَ مِنْ شَرِّ مَا صَنَعْتُ أَبُوءُ لَكَ بِنِعْمَتِكَ عَلَيَّ وَأَبُوءُ بِذَنْبِي فَاغْفِرْ لِي فَإِنَّهُ لَا يَغْفِرُ الذُّنُوبَ إِلَّا أَنْتَ',
      summaryId: 'Penghulu istighfar — mengakui nikmat dan memohon ampunan penuh.',
      summaryEn: 'The foremost prayer for forgiveness and humble repentance.',
    ),
    AlMatsuratItem(
      id: 'hasbiyallah',
      titleId: 'Hasbiyallahu (Cukup Bagiku Allah)',
      titleEn: 'Allah Is Sufficient for Me',
      repeatCount: 7,
      kubroOnly: true,
      arabicPagi:
          'حَسْبِيَ اللَّهُ لَا إِلَهَ إِلَّا هُوَ عَلَيْهِ تَوَكَّلْتُ وَهُوَ رَبُّ الْعَرْشِ الْعَظِيمِ',
      summaryId: 'Bertawakal penuh kepada Allah Pemilik Arsy Yang Agung (7×).',
      summaryEn: 'Placing complete trust in Allah, Lord of the Mighty Throne (7×).',
    ),
    AlMatsuratItem(
      id: 'istighfar_kabir',
      titleId: 'Istighfar Agung',
      titleEn: 'Great Istighfar',
      repeatCount: 3,
      arabicPagi:
          'أَسْتَغْفِرُ اللَّهَ الْعَظِيمَ الَّذِي لَا إِلَهَ إِلَّا هُوَ الْحَيَّ الْقَيُّومَ وَأَتُوبُ إِلَيْهِ',
      summaryId: 'Memohon ampun dan bertaubat kepada Allah Yang Maha Hidup (3×).',
      summaryEn: 'Seeking forgiveness and repenting to the Ever-Living (3×).',
    ),
    AlMatsuratItem(
      id: 'shalawat',
      titleId: 'Shalawat Nabi ﷺ',
      titleEn: 'Salawat upon Prophet Muhammad ﷺ',
      repeatCount: 10,
      arabicPagi:
          'اللَّهُمَّ صَلِّ عَلَى سَيِّدِنَا مُحَمَّدٍ وَعَلَى آلِ سَيِّدِنَا مُحَمَّدٍ',
      summaryId: 'Bershalawat kepada Nabi Muhammad ﷺ dan keluarga beliau (10×).',
      summaryEn: 'Sending blessings upon Prophet Muhammad ﷺ and his family (10×).',
    ),
    AlMatsuratItem(
      id: 'subhanallah_100',
      titleId: 'Subhanallahi wa Bihamdihi',
      titleEn: 'Glory and Praise to Allah',
      repeatCount: 100,
      kubroOnly: true,
      arabicPagi: 'سُبْحَانَ اللَّهِ وَبِحَمْدِهِ',
      summaryId: 'Tasbih harian penghapus dosa ringan (100×).',
      summaryEn: 'Daily glorification and praise of Allah (100×).',
    ),
    AlMatsuratItem(
      id: 'tahlil_10',
      titleId: 'Tahlil & Tauhid',
      titleEn: 'Tahlil & Affirmation of Oneness',
      repeatCount: 10,
      arabicPagi:
          'لَا إِلَهَ إِلَّا اللَّهُ وَحْدَهُ لَا شَرِيكَ لَهُ لَهُ الْمُلْكُ وَلَهُ الْحَمْدُ وَهُوَ عَلَى كُلِّ شَيْءٍ قَدِيرٌ',
      summaryId: 'Mengesakan Allah Pemilik segala kerajaan dan kekuasaan (10×).',
      summaryEn: 'Affirming Allah\'s absolute oneness and power over all things (10×).',
    ),
    AlMatsuratItem(
      id: 'doa_rabithah',
      titleId: 'Doa Rabithah (Penyatuan Hati)',
      titleEn: 'Supplication of Heart Unity',
      repeatCount: 1,
      isLongDua: true,
      arabicPagi:
          'اللَّهُمَّ إِنَّكَ تَعْلَمُ أَنَّ هَذِهِ الْقُلُوبَ قَدِ اجْتَمَعَتْ عَلَى مَحَبَّتِكَ وَالْتَقَتْ عَلَى طَاعَتِكَ وَتَوَحَّدَتْ عَلَى دَعْوَتِكَ وَتَعَاهَدَتْ عَلَى نُصْرَةِ شَرِيعَتِكَ فَوَثِّقِ اللَّهُمَّ رَابِطَتَهَا وَأَدِمْ وُدَّهَا وَاهْدِهَا سُبُلَهَا',
      summaryId: 'Memohon kekuatan ikatan ukhuwah, keistiqamahan, dan hidayah hati.',
      summaryEn: 'Praying for lasting unity of hearts in love and obedience to Allah.',
    ),
  ];
}
