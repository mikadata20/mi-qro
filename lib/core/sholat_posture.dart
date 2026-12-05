/// Canonical prayer postures matching Tata Cara Sholat steps.
enum SholatPosture {
  takbir,
  qiyamRead,
  ruku,
  itidal,
  qunut,
  sujud1,
  dudukAntaraDuaSujud,
  sujud2,
  tasyahudAwal,
  tasyahudAkhir,
  salam,
  sujudTilawah,
  dzikir;

  String label({required bool isId}) {
    switch (this) {
      case SholatPosture.takbir:
        return isId ? 'Takbiratul Ihram' : 'Takbiratul Ihram';
      case SholatPosture.qiyamRead:
        return isId ? 'Berdiri (Qiyam)' : 'Standing (Qiyam)';
      case SholatPosture.ruku:
        return 'Ruku\'';
      case SholatPosture.itidal:
        return isId ? 'I\'tidal' : 'I\'tidal (Rise)';
      case SholatPosture.qunut:
        return isId ? 'Doa Qunut Subuh' : 'Fajr Qunut';
      case SholatPosture.sujud1:
        return isId ? 'Sujud Pertama' : 'First Sujud';
      case SholatPosture.dudukAntaraDuaSujud:
        return isId ? 'Duduk Antara 2 Sujud' : 'Sitting Between Sujud';
      case SholatPosture.sujud2:
        return isId ? 'Sujud Kedua' : 'Second Sujud';
      case SholatPosture.tasyahudAwal:
        return isId ? 'Tasyahud Awal' : 'First Tashahhud';
      case SholatPosture.tasyahudAkhir:
        return isId ? 'Tasyahud Akhir' : 'Final Tashahhud';
      case SholatPosture.salam:
        return isId ? 'Salam Kanan & Kiri' : 'Salam (Completion)';
      case SholatPosture.sujudTilawah:
        return isId ? 'Sujud Tilawah' : 'Sujud Tilawah';
      case SholatPosture.dzikir:
        return isId ? 'Dzikir Ba\'da Sholat' : 'Post-Prayer Adhkar';
    }
  }

  String shortLabel({required bool isId}) {
    switch (this) {
      case SholatPosture.takbir:
        return 'Takbir';
      case SholatPosture.qiyamRead:
        return 'Qiyam';
      case SholatPosture.ruku:
        return 'Ruku\'';
      case SholatPosture.itidal:
        return 'I\'tidal';
      case SholatPosture.qunut:
        return 'Qunut';
      case SholatPosture.sujud1:
        return 'Sujud 1';
      case SholatPosture.dudukAntaraDuaSujud:
        return isId ? 'Duduk' : 'Sit';
      case SholatPosture.sujud2:
        return 'Sujud 2';
      case SholatPosture.tasyahudAwal:
        return isId ? 'Tasyahud' : 'Tashahhud';
      case SholatPosture.tasyahudAkhir:
        return isId ? 'Tasyahud Akhir' : 'Final Sit';
      case SholatPosture.salam:
        return 'Salam';
      case SholatPosture.sujudTilawah:
        return 'Sajdah';
      case SholatPosture.dzikir:
        return 'Dzikir';
    }
  }

  String get arabicDhikr {
    switch (this) {
      case SholatPosture.takbir:
        return 'اللَّهُ أَكْبَرُ';
      case SholatPosture.qiyamRead:
        return 'قِرَاءَةُ الْفَاتِحَةِ وَالسُّورَةِ';
      case SholatPosture.ruku:
        return 'سُبْحَانَ رَبِّيَ الْعَظِيمِ وَبِحَمْدِهِ';
      case SholatPosture.itidal:
        return 'سَمِعَ اللَّهُ لِمَنْ حَمِدَهُ • رَبَّنَا وَلَكَ الْحَمْدُ';
      case SholatPosture.qunut:
        return 'اللَّهُمَّ اهْدِنِي فِيمَنْ هَدَيْتَ وَعَافِنِي فِيمَنْ عَافَيْتَ';
      case SholatPosture.sujud1:
      case SholatPosture.sujud2:
        return 'سُبْحَانَ رَبِّيَ الْأَعْلَى وَبِحَمْدِهِ';
      case SholatPosture.dudukAntaraDuaSujud:
        return 'رَبِّ اغْفِرْ لِي وَارْحَمْنِي وَاجْبُرْنِي وَارْزُقْنِي';
      case SholatPosture.tasyahudAwal:
        return 'التَّحِيَّاتُ الْمُبَارَكَاتُ الصَّلَوَاتُ الطَّيِّبَاتُ لِلَّهِ';
      case SholatPosture.tasyahudAkhir:
        return 'اللَّهُمَّ صَلِّ عَلَى مُحَمَّدٍ وَعَلَى آلِ مُحَمَّدٍ';
      case SholatPosture.salam:
        return 'السَّلَامُ عَلَيْكُمْ وَرَحْمَةُ اللَّهِ';
      case SholatPosture.sujudTilawah:
        return 'سَجَدَ وَجْهِيَ لِلَّذِي خَلَقَهُ وَشَقَّ سَمْعَهُ وَبَصَرَهُ';
      case SholatPosture.dzikir:
        return 'أَسْتَغْفِرُ اللَّهَ الْعَظِيمَ • اللَّهُمَّ أَنْتَ السَّلَامُ';
    }
  }

  String? get latinCue {
    switch (this) {
      case SholatPosture.takbir:
        return 'Allahu Akbar';
      case SholatPosture.qiyamRead:
        return null;
      case SholatPosture.ruku:
        return 'Subhana Rabbiyal-\'Azhimi wa bihamdih (3x)';
      case SholatPosture.itidal:
        return 'Sami\'allahu liman hamidah • Rabbana lakal-hamd';
      case SholatPosture.qunut:
        return 'Allahummahdini fiman hadait, wa \'afini fiman \'afait...';
      case SholatPosture.sujud1:
      case SholatPosture.sujud2:
        return 'Subhana Rabbiyal-A\'la wa bihamdih (3x)';
      case SholatPosture.dudukAntaraDuaSujud:
        return 'Rabbighfirli warhamni wajburni warfa\'ni warzuqni...';
      case SholatPosture.tasyahudAwal:
        return 'At-tahiyyatul-mubarakatush-shalawatuth-thayyibatu lillah...';
      case SholatPosture.tasyahudAkhir:
        return 'Allahumma shalli \'ala Muhammad wa \'ala ali Muhammad...';
      case SholatPosture.salam:
        return 'Assalamu\'alaikum wa rahmatullah (Kanan & Kiri)';
      case SholatPosture.sujudTilawah:
        return 'Sajada wajhiya lilladzi khalaqahu wa syaqqa sam\'ahu wa basharah';
      case SholatPosture.dzikir:
        return 'Astaghfirullahal-\'Azhim (3x)';
    }
  }
}
