import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';

/// Represents a supported world language for YouTube Voice Search (BCP-47 locale).
class YouTubeVoiceLanguage {
  final String code; // e.g. 'auto', 'id-ID', 'en-US', 'ja-JP', 'ar-SA', etc.
  final String name; // English/International name
  final String nativeName; // Native script name
  final String flag; // Emoji flag or globe
  final String region;

  const YouTubeVoiceLanguage({
    required this.code,
    required this.name,
    required this.nativeName,
    required this.flag,
    required this.region,
  });

  bool get isAuto => code == 'auto';

  String displayLabel({String appLang = 'id'}) {
    if (isAuto) {
      if (appLang == 'id') return 'Otomatis (Semua Bahasa Dunia)';
      if (appLang == 'hi') return 'ऑटो (दुनिया की सभी भाषाएं)';
      return 'Auto (All World Languages)';
    }
    if (nativeName.toLowerCase() == name.toLowerCase()) {
      return '$name ($code)';
    }
    return '$nativeName • $name';
  }

  String shortBadgeLabel({String appLang = 'id'}) {
    if (isAuto) {
      if (appLang == 'id') return 'Semua Bahasa';
      if (appLang == 'hi') return 'सभी भाषाएं';
      return 'All Languages';
    }
    return nativeName;
  }
}

/// Comprehensive catalog of 85+ world languages supported by Google Speech
/// Recognition (`RecognizerIntent` / `SpeechRecognizer`) and Windows Speech.
class YouTubeVoiceLanguageCatalog {
  static const YouTubeVoiceLanguage autoLanguage = YouTubeVoiceLanguage(
    code: 'auto',
    name: 'Auto-Detect (All World Languages)',
    nativeName: 'Global / Multilingual',
    flag: '🌐',
    region: 'Global',
  );

  static const List<YouTubeVoiceLanguage> worldLanguages = [
    autoLanguage,
    // Southeast Asia & Oceania
    YouTubeVoiceLanguage(
      code: 'id-ID',
      name: 'Indonesian',
      nativeName: 'Bahasa Indonesia',
      flag: '🇮🇩',
      region: 'Asia',
    ),
    YouTubeVoiceLanguage(
      code: 'ms-MY',
      name: 'Malay',
      nativeName: 'Bahasa Melayu',
      flag: '🇲🇾',
      region: 'Asia',
    ),
    YouTubeVoiceLanguage(
      code: 'jv-ID',
      name: 'Javanese',
      nativeName: 'Basa Jawa',
      flag: '🇮🇩',
      region: 'Asia',
    ),
    YouTubeVoiceLanguage(
      code: 'su-ID',
      name: 'Sundanese',
      nativeName: 'Basa Sunda',
      flag: '🇮🇩',
      region: 'Asia',
    ),
    YouTubeVoiceLanguage(
      code: 'fil-PH',
      name: 'Filipino / Tagalog',
      nativeName: 'Filipino',
      flag: '🇵🇭',
      region: 'Asia',
    ),
    YouTubeVoiceLanguage(
      code: 'vi-VN',
      name: 'Vietnamese',
      nativeName: 'Tiếng Việt',
      flag: '🇻🇳',
      region: 'Asia',
    ),
    YouTubeVoiceLanguage(
      code: 'th-TH',
      name: 'Thai',
      nativeName: 'ไทย',
      flag: '🇹🇭',
      region: 'Asia',
    ),
    YouTubeVoiceLanguage(
      code: 'my-MM',
      name: 'Burmese (Myanmar)',
      nativeName: 'မြန်မာ',
      flag: '🇲🇲',
      region: 'Asia',
    ),
    YouTubeVoiceLanguage(
      code: 'km-KH',
      name: 'Khmer (Cambodia)',
      nativeName: 'ខ្មែរ',
      flag: '🇰🇭',
      region: 'Asia',
    ),
    YouTubeVoiceLanguage(
      code: 'lo-LA',
      name: 'Lao',
      nativeName: 'ລາວ',
      flag: '🇱🇦',
      region: 'Asia',
    ),

    // International English
    YouTubeVoiceLanguage(
      code: 'en-US',
      name: 'English (United States)',
      nativeName: 'English (US)',
      flag: '🇺🇸',
      region: 'Americas',
    ),
    YouTubeVoiceLanguage(
      code: 'en-GB',
      name: 'English (United Kingdom)',
      nativeName: 'English (UK)',
      flag: '🇬🇧',
      region: 'Europe',
    ),
    YouTubeVoiceLanguage(
      code: 'en-AU',
      name: 'English (Australia)',
      nativeName: 'English (AU)',
      flag: '🇦🇺',
      region: 'Oceania',
    ),
    YouTubeVoiceLanguage(
      code: 'en-IN',
      name: 'English (India)',
      nativeName: 'English (India)',
      flag: '🇮🇳',
      region: 'Asia',
    ),
    YouTubeVoiceLanguage(
      code: 'en-SG',
      name: 'English (Singapore)',
      nativeName: 'English (SG)',
      flag: '🇸🇬',
      region: 'Asia',
    ),

    // East Asia
    YouTubeVoiceLanguage(
      code: 'ja-JP',
      name: 'Japanese',
      nativeName: '日本語',
      flag: '🇯🇵',
      region: 'Asia',
    ),
    YouTubeVoiceLanguage(
      code: 'ko-KR',
      name: 'Korean',
      nativeName: '한국어',
      flag: '🇰🇷',
      region: 'Asia',
    ),
    YouTubeVoiceLanguage(
      code: 'zh-CN',
      name: 'Chinese (Mandarin Simplified)',
      nativeName: '中文 (普通话)',
      flag: '🇨🇳',
      region: 'Asia',
    ),
    YouTubeVoiceLanguage(
      code: 'zh-TW',
      name: 'Chinese (Traditional Taiwan)',
      nativeName: '中文 (台灣)',
      flag: '🇹🇼',
      region: 'Asia',
    ),
    YouTubeVoiceLanguage(
      code: 'yue-Hant-HK',
      name: 'Chinese (Cantonese Hong Kong)',
      nativeName: '粵語 (香港)',
      flag: '🇭🇰',
      region: 'Asia',
    ),
    YouTubeVoiceLanguage(
      code: 'mn-MN',
      name: 'Mongolian',
      nativeName: 'Монгол',
      flag: '🇲🇳',
      region: 'Asia',
    ),

    // South Asia
    YouTubeVoiceLanguage(
      code: 'hi-IN',
      name: 'Hindi',
      nativeName: 'हिन्दी',
      flag: '🇮🇳',
      region: 'Asia',
    ),
    YouTubeVoiceLanguage(
      code: 'bn-BD',
      name: 'Bengali (Bangladesh)',
      nativeName: 'বাংলা (বাংলাदेश)',
      flag: '🇧🇩',
      region: 'Asia',
    ),
    YouTubeVoiceLanguage(
      code: 'bn-IN',
      name: 'Bengali (India)',
      nativeName: 'বাংলা (ভারত)',
      flag: '🇮🇳',
      region: 'Asia',
    ),
    YouTubeVoiceLanguage(
      code: 'ta-IN',
      name: 'Tamil',
      nativeName: 'தமிழ்',
      flag: '🇮🇳',
      region: 'Asia',
    ),
    YouTubeVoiceLanguage(
      code: 'te-IN',
      name: 'Telugu',
      nativeName: 'తెలుగు',
      flag: '🇮🇳',
      region: 'Asia',
    ),
    YouTubeVoiceLanguage(
      code: 'mr-IN',
      name: 'Marathi',
      nativeName: 'मराठी',
      flag: '🇮🇳',
      region: 'Asia',
    ),
    YouTubeVoiceLanguage(
      code: 'gu-IN',
      name: 'Gujarati',
      nativeName: 'ગુજરાતી',
      flag: '🇮🇳',
      region: 'Asia',
    ),
    YouTubeVoiceLanguage(
      code: 'kn-IN',
      name: 'Kannada',
      nativeName: 'ಕನ್ನಡ',
      flag: '🇮🇳',
      region: 'Asia',
    ),
    YouTubeVoiceLanguage(
      code: 'ml-IN',
      name: 'Malayalam',
      nativeName: 'മലയാളം',
      flag: '🇮🇳',
      region: 'Asia',
    ),
    YouTubeVoiceLanguage(
      code: 'pa-Guru-IN',
      name: 'Punjabi',
      nativeName: 'ਪੰਜਾਬੀ',
      flag: '🇮🇳',
      region: 'Asia',
    ),
    YouTubeVoiceLanguage(
      code: 'ur-PK',
      name: 'Urdu',
      nativeName: 'اردو',
      flag: '🇵🇰',
      region: 'Asia',
    ),
    YouTubeVoiceLanguage(
      code: 'ne-NP',
      name: 'Nepali',
      nativeName: 'नेपाली',
      flag: '🇳🇵',
      region: 'Asia',
    ),
    YouTubeVoiceLanguage(
      code: 'si-LK',
      name: 'Sinhala',
      nativeName: 'සිංහල',
      flag: '🇱🇰',
      region: 'Asia',
    ),

    // Middle East, Central Asia & North Africa
    YouTubeVoiceLanguage(
      code: 'ar-SA',
      name: 'Arabic (Saudi Arabia)',
      nativeName: 'العربية (السعودية)',
      flag: '🇸🇦',
      region: 'Middle East',
    ),
    YouTubeVoiceLanguage(
      code: 'ar-EG',
      name: 'Arabic (Egypt)',
      nativeName: 'العربية (مصر)',
      flag: '🇪🇬',
      region: 'Middle East',
    ),
    YouTubeVoiceLanguage(
      code: 'ar-AE',
      name: 'Arabic (UAE)',
      nativeName: 'العربية (الإمارات)',
      flag: '🇦🇪',
      region: 'Middle East',
    ),
    YouTubeVoiceLanguage(
      code: 'fa-IR',
      name: 'Persian (Farsi)',
      nativeName: 'فارسی',
      flag: '🇮🇷',
      region: 'Middle East',
    ),
    YouTubeVoiceLanguage(
      code: 'tr-TR',
      name: 'Turkish',
      nativeName: 'Türkçe',
      flag: '🇹🇷',
      region: 'Middle East',
    ),
    YouTubeVoiceLanguage(
      code: 'he-IL',
      name: 'Hebrew',
      nativeName: 'עברית',
      flag: '🇮🇱',
      region: 'Middle East',
    ),
    YouTubeVoiceLanguage(
      code: 'uz-UZ',
      name: 'Uzbek',
      nativeName: 'Oʻzbekcha',
      flag: '🇺🇿',
      region: 'Asia',
    ),
    YouTubeVoiceLanguage(
      code: 'kk-KZ',
      name: 'Kazakh',
      nativeName: 'Қазақ тілі',
      flag: '🇰🇿',
      region: 'Asia',
    ),
    YouTubeVoiceLanguage(
      code: 'az-AZ',
      name: 'Azerbaijani',
      nativeName: 'Azərbaycan',
      flag: '🇦🇿',
      region: 'Asia',
    ),
    YouTubeVoiceLanguage(
      code: 'ka-GE',
      name: 'Georgian',
      nativeName: 'ქართული',
      flag: '🇬🇪',
      region: 'Europe',
    ),
    YouTubeVoiceLanguage(
      code: 'hy-AM',
      name: 'Armenian',
      nativeName: 'Հայերեն',
      flag: '🇦🇲',
      region: 'Europe',
    ),

    // Europe & Americas
    YouTubeVoiceLanguage(
      code: 'es-ES',
      name: 'Spanish (Spain)',
      nativeName: 'Español (España)',
      flag: '🇪🇸',
      region: 'Europe',
    ),
    YouTubeVoiceLanguage(
      code: 'es-MX',
      name: 'Spanish (Mexico / Latin America)',
      nativeName: 'Español (México)',
      flag: '🇲🇽',
      region: 'Americas',
    ),
    YouTubeVoiceLanguage(
      code: 'es-AR',
      name: 'Spanish (Argentina)',
      nativeName: 'Español (Argentina)',
      flag: '🇦🇷',
      region: 'Americas',
    ),
    YouTubeVoiceLanguage(
      code: 'pt-BR',
      name: 'Portuguese (Brazil)',
      nativeName: 'Português (Brasil)',
      flag: '🇧🇷',
      region: 'Americas',
    ),
    YouTubeVoiceLanguage(
      code: 'pt-PT',
      name: 'Portuguese (Portugal)',
      nativeName: 'Português (Portugal)',
      flag: '🇵🇹',
      region: 'Europe',
    ),
    YouTubeVoiceLanguage(
      code: 'fr-FR',
      name: 'French',
      nativeName: 'Français',
      flag: '🇫🇷',
      region: 'Europe',
    ),
    YouTubeVoiceLanguage(
      code: 'de-DE',
      name: 'German',
      nativeName: 'Deutsch',
      flag: '🇩🇪',
      region: 'Europe',
    ),
    YouTubeVoiceLanguage(
      code: 'it-IT',
      name: 'Italian',
      nativeName: 'Italiano',
      flag: '🇮🇹',
      region: 'Europe',
    ),
    YouTubeVoiceLanguage(
      code: 'ru-RU',
      name: 'Russian',
      nativeName: 'Русский',
      flag: '🇷🇺',
      region: 'Europe',
    ),
    YouTubeVoiceLanguage(
      code: 'uk-UA',
      name: 'Ukrainian',
      nativeName: 'Українська',
      flag: '🇺🇦',
      region: 'Europe',
    ),
    YouTubeVoiceLanguage(
      code: 'pl-PL',
      name: 'Polish',
      nativeName: 'Polski',
      flag: '🇵🇱',
      region: 'Europe',
    ),
    YouTubeVoiceLanguage(
      code: 'nl-NL',
      name: 'Dutch',
      nativeName: 'Nederlands',
      flag: '🇳🇱',
      region: 'Europe',
    ),
    YouTubeVoiceLanguage(
      code: 'sv-SE',
      name: 'Swedish',
      nativeName: 'Svenska',
      flag: '🇸🇪',
      region: 'Europe',
    ),
    YouTubeVoiceLanguage(
      code: 'no-NO',
      name: 'Norwegian',
      nativeName: 'Norsk',
      flag: '🇳🇴',
      region: 'Europe',
    ),
    YouTubeVoiceLanguage(
      code: 'da-DK',
      name: 'Danish',
      nativeName: 'Dansk',
      flag: '🇩🇰',
      region: 'Europe',
    ),
    YouTubeVoiceLanguage(
      code: 'fi-FI',
      name: 'Finnish',
      nativeName: 'Suomi',
      flag: '🇫🇮',
      region: 'Europe',
    ),
    YouTubeVoiceLanguage(
      code: 'el-GR',
      name: 'Greek',
      nativeName: 'Ελληνικά',
      flag: '🇬🇷',
      region: 'Europe',
    ),
    YouTubeVoiceLanguage(
      code: 'cs-CZ',
      name: 'Czech',
      nativeName: 'Čeština',
      flag: '🇨🇿',
      region: 'Europe',
    ),
    YouTubeVoiceLanguage(
      code: 'ro-RO',
      name: 'Romanian',
      nativeName: 'Română',
      flag: '🇷🇴',
      region: 'Europe',
    ),
    YouTubeVoiceLanguage(
      code: 'hu-HU',
      name: 'Hungarian',
      nativeName: 'Magyar',
      flag: '🇭🇺',
      region: 'Europe',
    ),
    YouTubeVoiceLanguage(
      code: 'sk-SK',
      name: 'Slovak',
      nativeName: 'Slovenčina',
      flag: '🇸🇰',
      region: 'Europe',
    ),
    YouTubeVoiceLanguage(
      code: 'bg-BG',
      name: 'Bulgarian',
      nativeName: 'Български',
      flag: '🇧🇬',
      region: 'Europe',
    ),
    YouTubeVoiceLanguage(
      code: 'hr-HR',
      name: 'Croatian',
      nativeName: 'Hrvatski',
      flag: '🇭🇷',
      region: 'Europe',
    ),
    YouTubeVoiceLanguage(
      code: 'sr-RS',
      name: 'Serbian',
      nativeName: 'Српски',
      flag: '🇷🇸',
      region: 'Europe',
    ),
    YouTubeVoiceLanguage(
      code: 'sl-SI',
      name: 'Slovenian',
      nativeName: 'Slovenščina',
      flag: '🇸🇮',
      region: 'Europe',
    ),
    YouTubeVoiceLanguage(
      code: 'lt-LT',
      name: 'Lithuanian',
      nativeName: 'Lietuvių',
      flag: '🇱🇹',
      region: 'Europe',
    ),
    YouTubeVoiceLanguage(
      code: 'lv-LV',
      name: 'Latvian',
      nativeName: 'Latviešu',
      flag: '🇱🇻',
      region: 'Europe',
    ),
    YouTubeVoiceLanguage(
      code: 'et-EE',
      name: 'Estonian',
      nativeName: 'Eesti',
      flag: '🇪🇪',
      region: 'Europe',
    ),
    YouTubeVoiceLanguage(
      code: 'is-IS',
      name: 'Icelandic',
      nativeName: 'Íslenska',
      flag: '🇮🇸',
      region: 'Europe',
    ),
    YouTubeVoiceLanguage(
      code: 'sq-AL',
      name: 'Albanian',
      nativeName: 'Shqip',
      flag: '🇦🇱',
      region: 'Europe',
    ),
    YouTubeVoiceLanguage(
      code: 'mk-MK',
      name: 'Macedonian',
      nativeName: 'Македонски',
      flag: '🇲🇰',
      region: 'Europe',
    ),
    YouTubeVoiceLanguage(
      code: 'bs-BA',
      name: 'Bosnian',
      nativeName: 'Bosanski',
      flag: '🇧🇦',
      region: 'Europe',
    ),
    YouTubeVoiceLanguage(
      code: 'ca-ES',
      name: 'Catalan',
      nativeName: 'Català',
      flag: '🇪🇸',
      region: 'Europe',
    ),
    YouTubeVoiceLanguage(
      code: 'eu-ES',
      name: 'Basque',
      nativeName: 'Euskara',
      flag: '🇪🇸',
      region: 'Europe',
    ),
    YouTubeVoiceLanguage(
      code: 'gl-ES',
      name: 'Galician',
      nativeName: 'Galego',
      flag: '🇪🇸',
      region: 'Europe',
    ),

    // Africa
    YouTubeVoiceLanguage(
      code: 'sw-KE',
      name: 'Swahili',
      nativeName: 'Kiswahili',
      flag: '🇰🇪',
      region: 'Africa',
    ),
    YouTubeVoiceLanguage(
      code: 'af-ZA',
      name: 'Afrikaans',
      nativeName: 'Afrikaans',
      flag: '🇿🇦',
      region: 'Africa',
    ),
    YouTubeVoiceLanguage(
      code: 'zu-ZA',
      name: 'Zulu',
      nativeName: 'isiZulu',
      flag: '🇿🇦',
      region: 'Africa',
    ),
    YouTubeVoiceLanguage(
      code: 'am-ET',
      name: 'Amharic',
      nativeName: 'አማርኛ',
      flag: '🇪🇹',
      region: 'Africa',
    ),
    YouTubeVoiceLanguage(
      code: 'ha-NG',
      name: 'Hausa',
      nativeName: 'Hausa',
      flag: '🇳🇬',
      region: 'Africa',
    ),
    YouTubeVoiceLanguage(
      code: 'yo-NG',
      name: 'Yoruba',
      nativeName: 'Èdè Yorùbá',
      flag: '🇳🇬',
      region: 'Africa',
    ),
  ];

  static YouTubeVoiceLanguage findByCode(String code) {
    final normalized = code.trim().toLowerCase();
    if (normalized.isEmpty || normalized == 'auto') {
      return autoLanguage;
    }
    for (final lang in worldLanguages) {
      if (lang.code.toLowerCase() == normalized) {
        return lang;
      }
    }
    // Prefix match (e.g. 'id' -> 'id-ID')
    final prefix = normalized.split('-').first;
    for (final lang in worldLanguages) {
      if (!lang.isAuto && lang.code.toLowerCase().startsWith('$prefix-')) {
        return lang;
      }
    }
    return autoLanguage;
  }

  static List<YouTubeVoiceLanguage> search(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return worldLanguages;
    return worldLanguages.where((lang) {
      return lang.name.toLowerCase().contains(q) ||
          lang.nativeName.toLowerCase().contains(q) ||
          lang.code.toLowerCase().contains(q) ||
          lang.region.toLowerCase().contains(q);
    }).toList();
  }
}

/// Service that bridges Flutter with native multi-language speech recognition
/// on Android (Smartphone, Tablet, Android TV) and Windows Desktop.
class YouTubeVoiceSearchService {
  static const MethodChannel _channel = MethodChannel(
    'com.cinevagroup.cinevastream/voice_search',
  );

  Process? _windowsSpeechProcess;

  /// Listens for speech in the specified [locale] (or `'auto'` for automatic
  /// multilingual detection across all world languages) and returns the
  /// recognized text, or `null` if cancelled / no speech detected.
  Future<String?> startVoiceSearch({
    String locale = 'auto',
    String? prompt,
  }) async {
    final normalizedLocale = locale.trim().isEmpty ? 'auto' : locale.trim();

    if (!kIsWeb && Platform.isWindows) {
      return _startWindowsVoiceSearch(locale: normalizedLocale);
    }

    try {
      final result = await _channel.invokeMethod<String>(
        'startVoiceSearch',
        <String, dynamic>{
          'locale': normalizedLocale,
          'prompt': prompt,
        },
      );
      final cleaned = result?.trim();
      if (cleaned == null || cleaned.isEmpty) return null;
      return cleaned;
    } on PlatformException catch (e) {
      debugPrint('YouTubeVoiceSearchService PlatformException: ${e.code} - ${e.message}');
      rethrow;
    } on MissingPluginException {
      return null;
    }
  }

  /// Cancels any active voice recognition session.
  Future<void> stopVoiceSearch() async {
    if (!kIsWeb && Platform.isWindows) {
      _windowsSpeechProcess?.kill();
      _windowsSpeechProcess = null;
      return;
    }
    try {
      await _channel.invokeMethod<void>('stopVoiceSearch');
    } catch (_) {}
  }

  /// Windows Desktop Speech-to-Text via `.NET System.Speech.Recognition`.
  Future<String?> _startWindowsVoiceSearch({required String locale}) async {
    try {
      _windowsSpeechProcess?.kill();
      final escapedLocale = locale == 'auto' ? '' : locale.replaceAll("'", '');
      final psScript = '''
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
try {
  Add-Type -AssemblyName System.Speech
  \$rec = \$null
  if ('$escapedLocale' -ne '') {
    try {
      \$culture = [System.Globalization.CultureInfo]::GetCultureInfo('$escapedLocale')
      \$rec = New-Object System.Speech.Recognition.SpeechRecognitionEngine(\$culture)
    } catch {
      \$rec = New-Object System.Speech.Recognition.SpeechRecognitionEngine
    }
  } else {
    \$rec = New-Object System.Speech.Recognition.SpeechRecognitionEngine
  }
  \$rec.SetInputToDefaultAudioDevice()
  \$rec.LoadGrammar((New-Object System.Speech.Recognition.DictationGrammar))
  \$res = \$rec.Recognize([TimeSpan]::FromSeconds(7))
  if (\$res -ne \$null -and \$res.Text -ne \$null) {
    Write-Output \$res.Text
  }
  \$rec.Dispose()
} catch {
  exit 1
}
''';
      final process = await Process.start(
        'powershell',
        ['-NoProfile', '-NonInteractive', '-Command', psScript],
      );
      _windowsSpeechProcess = process;
      final stdoutText = await process.stdout.transform(utf8.decoder).join();
      final exitCode = await process.exitCode;
      _windowsSpeechProcess = null;

      if (exitCode != 0) {
        return null;
      }
      final recognized = stdoutText.trim();
      return recognized.isEmpty ? null : recognized;
    } catch (e) {
      debugPrint('Windows voice search error: $e');
      return null;
    }
  }
}

final youtubeVoiceSearchServiceProvider = Provider<YouTubeVoiceSearchService>(
  (ref) => YouTubeVoiceSearchService(),
);

/// Persists the user's selected YouTube Voice Search language code (`'auto'` by default,
/// or any of the 85+ world language BCP-47 tags like `'id-ID'`, `'en-US'`, `'ja-JP'`, etc.).
class YouTubeVoiceLanguageNotifier extends StateNotifier<String> {
  static const String _boxName = 'settings';
  static const String _storageKey = 'youtube_voice_search_language_v1';

  YouTubeVoiceLanguageNotifier() : super('auto') {
    _load();
  }

  void _load() {
    try {
      if (!Hive.isBoxOpen(_boxName)) return;
      final box = Hive.box(_boxName);
      final saved = box.get(_storageKey)?.toString().trim();
      if (saved != null && saved.isNotEmpty) {
        state = saved;
      }
    } catch (_) {}
  }

  Future<void> setLanguageCode(String code) async {
    final normalized = code.trim().isEmpty ? 'auto' : code.trim();
    state = normalized;
    try {
      if (!Hive.isBoxOpen(_boxName)) return;
      await Hive.box(_boxName).put(_storageKey, normalized);
    } catch (_) {}
  }
}

final youtubeVoiceLanguageProvider =
    StateNotifierProvider<YouTubeVoiceLanguageNotifier, String>(
  (ref) => YouTubeVoiceLanguageNotifier(),
);
