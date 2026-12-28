import '../../../../core/localization/app_language.dart';

/// Represents a single version entry in the Cineva Release Notes timeline,
/// containing concise core-feature titles (without long sentences) in
/// Indonesian (`id`), English (`en`), and Hindi (`hi`).
class ReleaseNoteEntry {
  final String version;
  final String dateId;
  final String dateEn;
  final String dateHi;
  final List<String> featuresId;
  final List<String> featuresEn;
  final List<String> featuresHi;

  const ReleaseNoteEntry({
    required this.version,
    required this.dateId,
    required this.dateEn,
    required this.dateHi,
    required this.featuresId,
    required this.featuresEn,
    required this.featuresHi,
  });

  String localizedDate(AppLanguage lang) {
    switch (lang) {
      case AppLanguage.id:
        return dateId;
      case AppLanguage.en:
        return dateEn;
      case AppLanguage.hi:
        return dateHi;
    }
  }

  List<String> localizedFeatures(AppLanguage lang) {
    switch (lang) {
      case AppLanguage.id:
        return featuresId;
      case AppLanguage.en:
        return featuresEn;
      case AppLanguage.hi:
        return featuresHi;
    }
  }
}

/// Curated trilingual catalog of Cineva release notes featuring concise core
/// feature highlights only (no verbose paragraphs).
class ReleaseNotesCatalog {
  ReleaseNotesCatalog._();

  static const List<ReleaseNoteEntry> entries = [
    ReleaseNoteEntry(
      version: '1.2.5',
      dateId: 'Des 2026',
      dateEn: 'Dec 2026',
      dateHi: 'दिसंबर 2026',
      featuresId: [
        'Tema Cerah (Light Theme) menyeluruh + logo adaptif & modal peringatan',
        'Cineva Story interaktif ala Wrapped lengkap dengan musik latar',
        'Auto-Next Episode (45d) lintas season online & offline dengan desain minimalis',
        'Skip Intro & timing Next Episode berbasis komunitas (Supabase)',
        'Enkripsi End-to-End (E2EE) untuk chat Watch Party',
        'Pengingat lokal rilis Watchlist (Android background & banner Windows)',
        'Pengumuman & mode maintenance realtime, kontrol provider & health monitor',
        'Redesign poster grid unduhan offline & modal rating bintang 0.5 realtime',
        'Menu Donasi ke Developer (SociaBuzz) dengan konfirmasi sebelum buka browser',
      ],
      featuresEn: [
        'Full Light Theme with adaptive logo, bright amber accent & dev warning',
        'Interactive Wrapped-style Cineva Story with ambient soundtrack',
        'Minimalist Auto-Next Episode (45s) across seasons (online & offline)',
        'Crowd-sourced Skip Intro & Next Episode timing via Supabase',
        'End-to-End Encryption (E2EE) for Watch Party chat',
        'Local Watchlist release reminders (Android worker & Windows banner)',
        'Realtime announcements, maintenance mode, provider control & health monitor',
        'Offline poster grid redesign & realtime 0.5-star rating prompt modal',
        'Developer Donation menu (SociaBuzz) with external-browser confirmation sheet',
      ],
      featuresHi: [
        'अनुकूलित लोगो, चमकीले एम्बर रंग और चेतावनी मोडल के साथ पूर्ण लाइट थीम',
        'बैकग्राउंड संगीत के साथ इंटरैक्टिव Wrapped-स्टाइल Cineva Story',
        'ऑनलाइन और ऑफ़लाइन क्रॉस-सीज़न ऑटो-नेक्स्ट एपिसोड कार्ड (45 सेकंड)',
        'Supabase समुदाय-आधारित Skip Intro और Next Episode टाइमिंग',
        'Watch Party चैट के लिए एंड-टू-एंड एन्क्रिप्शन (E2EE)',
        'वॉचलिस्ट रिलीज़ लोकल रिमाइंडर (Android बैकग्राउंड और Windows बैनर)',
        'रियलटाइम घोषणा, मेंटेनेंस मोड, प्रोवाइडर कंट्रोल और हेल्थ मॉनिटर',
        'ऑफ़लाइन पोस्टर ग्रिड रीडिज़ाइन और रियलटाइम 0.5-स्टार रेटिंग मोडल',
        'ब्राउज़र खोलने से पहले पुष्टि शीट के साथ डेवलपर दान मेनू (SociaBuzz)',
      ],
    ),
    ReleaseNoteEntry(
      version: '1.2.4',
      dateId: 'Des 2026',
      dateEn: 'Dec 2026',
      dateHi: 'दिसंबर 2026',
      featuresId: [
        'Pengaturan Always On Display untuk halaman Unduhan & semua Pemutar',
        'Playback offline & online anti-reset 00:00 dengan byte-range HLS',
        'Failover server unduhan otomatis & re-sync subtitle CC/SDH cadangan',
        'Kontrol double-tap 3 zona + live tutorial interaktif 3 bahasa',
        'Kalkulasi ukuran unduhan akurat 99%–100% & preview seekbar bersih',
        'YouTube Hub anti-stuck (VISIONOS proxy) & kunci kualitas manual',
        'Auto-hide bottom navigation di Beranda & penyempurnaan tema hitam',
      ],
      featuresEn: [
        'Always On Display toggle for active Downloads & all video players',
        'Zero-reset offline & online playback via RFC 8216 byte-range HLS',
        'Automatic backup-server download failover & CC/SDH subtitle re-sync',
        '3-zone double-tap controls + minimalist 3-language live tutorial',
        '99%–100% exact download size engine & clean real-time seekbar preview',
        'YouTube Hub stall-free VISIONOS proxy & locked manual quality',
        'Scroll-reactive Home bottom nav & unified pure-black minimalist UI',
      ],
      featuresHi: [
        'डाउनलोड और सभी वीडियो प्लेयर के लिए Always On Display टॉगल',
        'बाइट-रेंज HLS के साथ 00:00 रीसेट-मुक्त ऑफ़लाइन और ऑनलाइन प्लेबैक',
        'ऑटोमैटिक बैकअप सर्वर डाउनलोड फेलओवर और CC/SDH सबटाइटल री-सिंक',
        '3-ज़ोन डबल-टैप कंट्रोल और 3-भाषी लाइव इंटरैक्टिव ट्यूटोरियल',
        '99%–100% सटीक डाउनलोड साइज इंजन और क्लीन सीकबार प्रीव्यू',
        'YouTube हब स्टॉल-फ्री VISIONOS प्रॉक्सी और लॉक्ड मैनुअल क्वालिटी',
        'होम पर ऑटो-हाइड बॉटम नेविगेशन और एकीकृत ब्लैक मिनिमलिस्ट UI',
      ],
    ),
    ReleaseNoteEntry(
      version: '1.2.3',
      dateId: 'Des 2026',
      dateEn: 'Dec 2026',
      dateHi: 'दिसंबर 2026',
      featuresId: [
        'YouTube Hub bebas iklan dengan feed FYP & autoplay 5 detik',
        'Pencarian suara YouTube multi-bahasa (85+ bahasa dunia)',
        'Panel pengaturan player YouTube: Kualitas, Kecepatan & CC',
        'Mini-Player PiP YouTube dengan resume posisi durasi akurat',
        'Redesign seluruh 34 halaman dengan tema Graphite Screening Room',
        'Immersive Edge-to-Edge di seluruh layar & Android SDK 35+',
        'Layout responsif Tablet/Windows & perbaikan bottom nav bar',
      ],
      featuresEn: [
        'Ad-free YouTube Hub with FYP feed & 5-second inline autoplay',
        'Multi-language YouTube voice search (85+ world languages)',
        'YouTube player settings panel: Quality, Speed & CC subtitles',
        'YouTube PiP mini-player with accurate playback position resume',
        'Full 34-screen Graphite Screening Room UI redesign (Unslop)',
        'App-wide Immersive Edge-to-Edge & Android SDK 35+ support',
        'Responsive Tablet/Windows layouts & flush bottom navigation bar',
      ],
      featuresHi: [
        'विज्ञापन-मुक्त YouTube हब, FYP फ़ीड और 5-सेकंड ऑटोप्ले',
        'बहु-भाषी YouTube वॉयस सर्च (85+ विश्व भाषाएं)',
        'YouTube प्लेयर सेटिंग्स: क्वालिटी, स्पीड और CC सबटाइटल',
        'YouTube PiP मिनी-प्लेयर सटीक टाइमस्टैम्प रेज़्यूमे के साथ',
        'सभी 34 स्क्रीन का Graphite Screening Room आधुनिक रीडिज़ाइन',
        'सभी पेजों पर इमर्सिव Edge-to-Edge और Android SDK 35+',
        'टैबलेट/विंडोज़ रिस्पॉन्सिव लेआउट और बेहतर बॉटम नेविगेशन',
      ],
    ),
    ReleaseNoteEntry(
      version: '1.2.2',
      dateId: 'Nov 2026',
      dateEn: 'Nov 2026',
      dateHi: 'नवंबर 2026',
      featuresId: [
        'Deteksi pertandingan sepak bola Live via Real-Time EPG',
        'Modal turnamen sepak bola & pemetaan channel akurat',
        'Mesin TV Live DASH-to-HLS Bridge & 75 channel berlogo resmi',
        'Platform Vidio, WeTV & Viu dengan prioritas Preferensi Konten',
        'Halaman baru Preferensi Konten & Cadangan Otomatis lokal',
        'Bookmark Momen Adegan & Studio Kartu Kutipan Sinematik',
        'Bagikan Tayangan (Deep Link & Poster) & Watch Party 1.05x',
        'Layar Pembaruan Wajib & Lini Masa Catatan Rilis 3 bahasa',
      ],
      featuresEn: [
        'Real-Time EPG live football match & broadcaster detection',
        'Tournament-styled live football modal & channel switcher',
        'Live TV DASH-to-HLS fMP4 bridge & 75 verified channel logos',
        'Vidio, WeTV & Viu platforms with Content Preference priority',
        'Dedicated Content Preference page & local Auto Backup',
        'Scene Bookmarks & Cinematic Quote Card Studio',
        'Share Title Deep Link with poster & Watch Party 1.05x sync',
        'Mandatory Update screen & trilingual Release Notes timeline',
      ],
      featuresHi: [
        'रियल-टाइम EPG लाइव फुटबॉल मैच और प्रसारण चैनल पहचान',
        'टूर्नामेंट स्टाइल लाइव फुटबॉल मोडल और चैनल स्विचर',
        'लाइव टीवी DASH-to-HLS ब्रिज और 75 आधिकारिक चैनल लोगो',
        'कंटेंट प्राथमिकता के साथ Vidio, WeTV और Viu प्लेटफ़ॉर्म',
        'नया कंटेंट प्राथमिकता पेज और लोकल ऑटो बैकअप',
        'सीन बुकमार्क और सिनेमाई कोट कार्ड स्टूडियो',
        'पोस्टर डीप-लिंक शेयरिंग और Watch Party 1.05x स्मूथ सिंक',
        'अनिवार्य अपडेट स्क्रीन और 3 भाषाओं में रिलीज़ नोट्स टाइमलाइन',
      ],
    ),
    ReleaseNoteEntry(
      version: '1.2.1',
      dateId: 'Nov 2026',
      dateEn: 'Nov 2026',
      dateHi: 'नवंबर 2026',
      featuresId: [
        'Dukungan penuh 3 bahasa (Indonesia, English, Hindi)',
        'Rekomendasi personal "Karena Anda Menonton..."',
        'Cineva Insights & Studio Kartu ID / ATM Member',
        'Bookmark Momen Adegan & Kartu Kutipan Sinematik',
        'Bagikan Tayangan (Deep Link & Poster Otomatis)',
        'Watch Party 1.05x Smooth Micro-Speed Catch-Up',
        '5 katalog regional baru & filter rilis terbaru',
      ],
      featuresEn: [
        'Full trilingual interface (Indonesian, English, Hindi)',
        'Personalized "Because You Watched..." recommendations',
        'Cineva Insights & ID / ATM Member Card Studio',
        'Scene Bookmarks & Cinematic Quote Card',
        'Share Title Deep Link with auto-attached poster',
        'Watch Party 1.05x smooth micro-speed catch-up',
        '5 new regional catalogs & newest-first search filter',
      ],
      featuresHi: [
        '3 भाषाओं का पूर्ण समर्थन (इंडोनेशियाई, अंग्रेजी, हिंदी)',
        '"क्योंकि आपने देखा..." व्यक्तिगत सिफारिशें',
        'Cineva Insights और ID / ATM मेंबर कार्ड स्टूडियो',
        'सीन बुकमार्क और सिनेमाई कोट कार्ड',
        'पोस्टर के साथ शो डीप-लिंक शेयरिंग',
        'Watch Party 1.05x स्मूथ माइक्रो-स्पीड सिंक',
        '5 नए क्षेत्रीय कैटलॉग और नवीनतम खोज फ़िल्टर',
      ],
    ),
    ReleaseNoteEntry(
      version: '1.2.0',
      dateId: 'Nov 2026',
      dateEn: 'Nov 2026',
      dateHi: 'नवंबर 2026',
      featuresId: [
        'Notifikasi chat Watch Party bergaya Dynamic Island',
        'Mini preview 16:9 & indikator waktu pada seekbar',
        'Partikel reaksi emoji melayang real-time',
        'Proteksi PIN 4 digit & deep link ruangan Watch Party',
        'Desain baru halaman Info Aplikasi dengan mosaik poster',
      ],
      featuresEn: [
        'Dynamic Island style Watch Party chat notifications',
        '16:9 seekbar mini preview & floating timecode delta',
        'Real-time floating emoji reaction particles',
        '4-digit Room PIN protection & Watch Party deep links',
        'Redesigned App Info screen with borderless poster mosaic',
      ],
      featuresHi: [
        'Dynamic Island स्टाइल Watch Party चैट नोटिफिकेशन',
        '16:9 सीकबार मिनी प्रीव्यू और टाइमकोड इंडिकेटर',
        'रियल-टाइम फ़्लोटिंग इमोजी रिएक्शन एनिमेशन',
        '4-अंकीय रूम PIN सुरक्षा और Watch Party डीप लिंक',
        'पोस्टर मोज़ेक के साथ नया ऐप जानकारी पेज',
      ],
    ),
    ReleaseNoteEntry(
      version: '1.1.9',
      dateId: 'Okt 2026',
      dateEn: 'Oct 2026',
      dateHi: 'अक्टूबर 2026',
      featuresId: [
        'Lanjutkan menonton lintas perangkat (Device Hand-Off)',
        'Watch Party jarak jauh dengan sinkronisasi otomatis',
        'Panel Live Chat di samping pemutar video',
        'Mesin penerjemah subtitle sinematik alami (NLP)',
        'Sinkronisasi cloud real-time Watchlist & Riwayat',
      ],
      featuresEn: [
        'Cross-device playback continuation (Device Hand-Off)',
        'Remote Watch Party with latency-compensated sync',
        'Side-panel Live Chat inside video player',
        'Natural cinematic subtitle translation engine (NLP)',
        'Real-time cloud sync for Watchlist & Watch History',
      ],
      featuresHi: [
        'क्रॉस-डिवाइस प्लेबैक कंटिन्यूएशन (Device Hand-Off)',
        'ऑटो-सिंक के साथ रिमोट Watch Party',
        'वीडियो प्लेयर के अंदर साइड-पैनल लाइव चैट',
        'प्राकृतिक सिनेमाई सबटाइटल अनुवाद इंजन (NLP)',
        'वॉचलिस्ट और इतिहास के लिए रियल-टाइम क्लाउड सिंक',
      ],
    ),
    ReleaseNoteEntry(
      version: '1.1.8',
      dateId: 'Okt 2026',
      dateEn: 'Oct 2026',
      dateHi: 'अक्टूबर 2026',
      featuresId: [
        'Mesin unduhan offline HLS & perakitan MP4 mandiri',
        'Layout adaptif Tablet, Windows Desktop & Android TV',
        'Navigasi penuh remote D-Pad untuk Android TV',
        'Mode Picture-in-Picture (PiP) & Mini-Player melayang',
        'Skala subtitle otomatis 1080p/4K untuk layar TV',
      ],
      featuresEn: [
        'Offline HLS download engine & standalone MP4 builder',
        'Adaptive layout for Tablet, Windows Desktop & Android TV',
        'Full D-Pad remote navigation for Android TV',
        'Native Picture-in-Picture (PiP) & floating Mini-Player',
        'Automatic 1080p/4K subtitle scaling for TV screens',
      ],
      featuresHi: [
        'ऑफ़लाइन HLS डाउनलोड इंजन और MP4 बिल्डर',
        'टैबलेट, विंडोज डेस्कटॉप और Android TV के लिए अडैप्टिव लेआउट',
        'Android TV के लिए पूर्ण D-Pad रिमोट नेविगेशन',
        'नेटिव Picture-in-Picture (PiP) और फ़्लोटिंग मिनी-प्लेयर',
        'टीवी स्क्रीन के लिए ऑटोमैटिक 1080p/4K सबटाइटल स्केलिंग',
      ],
    ),
    ReleaseNoteEntry(
      version: '1.1.5',
      dateId: 'Sep 2026',
      dateEn: 'Sep 2026',
      dateHi: 'सितंबर 2026',
      featuresId: [
        'Kalender jadwal tayang (Airing Calendar) mingguan',
        'Halaman koleksi franchise & semesta serial TV',
        'Trailer resmi langsung di dalam aplikasi',
        'Penguat volume audio hingga 150% & Sleep Timer',
      ],
      featuresEn: [
        'Weekly Airing Calendar for upcoming releases',
        'Franchise collections & TV Universe hubs',
        'Built-in official trailer player modal',
        'Audio volume booster up to 150% & Sleep Timer',
      ],
      featuresHi: [
        'आगामी रिलीज़ के लिए साप्ताहिक एयरिंग कैलेंडर',
        'फ़्रैंचाइज़ी कलेक्शन और टीवी यूनिवर्स हब',
        'इन-ऐप आधिकारिक ट्रेलर प्लेयर',
        '150% तक ऑडियो वॉल्यूम बूस्टर और स्लीप टाइमर',
      ],
    ),
    ReleaseNoteEntry(
      version: '1.1.0',
      dateId: 'Agu 2026',
      dateEn: 'Aug 2026',
      dateHi: 'अगस्त 2026',
      featuresId: [
        'Multi-server streaming otomatis dengan failover cepat',
        'Kustomisasi ukuran, warna, latar & sinkronisasi subtitle',
        'Cadangkan & pulihkan data Watchlist ke berkas lokal',
        'Pembaruan aplikasi otomatis sesuai arsitektur CPU',
      ],
      featuresEn: [
        'Multi-server smart streaming with instant failover',
        'Custom subtitle size, color, background & time sync',
        'Local file backup & restore for Watchlist and History',
        'In-app auto updater with CPU ABI matching',
      ],
      featuresHi: [
        'त्वरित फ़ेलओवर के साथ मल्टी-सर्वर स्मार्ट स्ट्रीमिंग',
        'सबटाइटल आकार, रंग, बैकग्राउंड और समय सिंक कस्टमाइज़ेशन',
        'वॉचलिस्ट और इतिहास के लिए लोकल फ़ाइल बैकअप और रीस्टोर',
        'CPU आर्किटेक्चर मिलान के साथ इन-ऐप ऑटो अपडेटर',
      ],
    ),
    ReleaseNoteEntry(
      version: '1.0.0',
      dateId: 'Jul 2026',
      dateEn: 'Jul 2026',
      dateHi: 'जुलाई 2026',
      featuresId: [
        'Rilis perdana Cineva untuk Android & Windows Desktop',
        'Katalog film, serial TV, dan saluran Live TV',
        'Pemutar video sinema OLED dengan gestur kecerahan & volume',
        'Pencarian cepat, Watchlist, dan Riwayat Tontonan',
      ],
      featuresEn: [
        'Initial release of Cineva for Android & Windows Desktop',
        'Movies, TV Series, and Live TV channels catalog',
        'OLED cinema video player with brightness & volume gestures',
        'Instant search, Watchlist, and Watch History',
      ],
      featuresHi: [
        'Android और Windows डेस्कटॉप के लिए Cineva की पहली रिलीज़',
        'फ़िल्में, टीवी सीरीज़ और लाइव टीवी चैनल कैटलॉग',
        'ब्राइटनेस और वॉल्यूम जेस्चर के साथ OLED सिनेमा वीडियो प्लेयर',
        'त्वरित खोज, वॉचलिस्ट और देखने का इतिहास',
      ],
    ),
  ];
}
