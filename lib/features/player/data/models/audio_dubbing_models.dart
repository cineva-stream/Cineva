import 'package:media_kit/media_kit.dart';

import '../../../../core/localization/app_strings.dart';
import 'provider_stream_models.dart';

/// Identifies where an audio option originates and how it should be activated.
enum AudioTrackSourceType {
  /// Embedded track exposed directly by `media_kit` / `libmpv` on the current stream.
  embedded,

  /// External `#EXT-X-MEDIA:TYPE=AUDIO` rendition parsed from an HLS master playlist.
  hlsRendition,

  /// Alternate dubbed / dual-audio / multi-audio stream from another link or provider.
  dubbedProviderStream,
}

/// Parsed `#EXT-X-MEDIA:TYPE=AUDIO` rendition from an HLS master `.m3u8` playlist.
class HlsAudioRendition {
  final String? groupId;
  final String? name;
  final String? language;
  final String? uri;
  final bool isDefault;
  final bool autoSelect;
  final String? channels;

  const HlsAudioRendition({
    this.groupId,
    this.name,
    this.language,
    this.uri,
    this.isDefault = false,
    this.autoSelect = false,
    this.channels,
  });

  String get normalizedLanguage =>
      AudioLanguageHelper.normalizeLanguageCode(language ?? name);

  String get displaySeed {
    final trimmedName = name?.trim();
    if (trimmedName != null && trimmedName.isNotEmpty) return trimmedName;
    final trimmedLang = language?.trim();
    if (trimmedLang != null && trimmedLang.isNotEmpty) return trimmedLang;
    return 'unknown';
  }
}

/// Unified representation of a selectable audio track or discovered dubbing source
/// for movies and TV series.
class DiscoveredAudioOption {
  final String id;
  final String languageCode;
  final String rawLabel;
  final AudioTrackSourceType sourceType;
  final bool isOriginal;
  final bool isDubbing;
  final bool isDualAudio;
  final bool isMultiAudio;
  final String? providerName;
  final String? qualityLabel;
  final String? channels;
  final AudioTrack? embeddedTrack;
  final HlsAudioRendition? hlsRendition;
  final RegularVideoLinks? streamLink;
  final VideoProvider? provider;

  const DiscoveredAudioOption({
    required this.id,
    required this.languageCode,
    required this.rawLabel,
    required this.sourceType,
    this.isOriginal = false,
    this.isDubbing = false,
    this.isDualAudio = false,
    this.isMultiAudio = false,
    this.providerName,
    this.qualityLabel,
    this.channels,
    this.embeddedTrack,
    this.hlsRendition,
    this.streamLink,
    this.provider,
  });

  /// Whether this option represents an instant track switch on the current playback stream.
  bool get isInstantSwitch =>
      sourceType == AudioTrackSourceType.embedded ||
      sourceType == AudioTrackSourceType.hlsRendition;

  /// Returns a clean, localized human-readable label for this audio option.
  String localizedLabel(AppStrings s) {
    final langName = AudioLanguageHelper.localizedLanguageName(
      languageCode,
      s,
      fallback: rawLabel,
    );

    if (isMultiAudio && languageCode == 'multi') {
      return s.playerAudioMultiLabel;
    }
    if (isDualAudio && languageCode == 'multi') {
      return s.playerAudioDualLabel;
    }

    if (isOriginal) {
      return '$langName (${s.playerAudioOriginalLabel})';
    }
    if (isDualAudio) {
      return '$langName (${s.playerAudioDualLabel})';
    }
    if (isMultiAudio) {
      return '$langName (${s.playerAudioMultiLabel})';
    }
    if (isDubbing) {
      return '$langName (${s.playerAudioDubbingLabel})';
    }
    return langName;
  }

  /// Optional secondary metadata line (provider name, quality, or channel info).
  String? localizedSubtitle(AppStrings s) {
    final parts = <String>[];
    if (sourceType == AudioTrackSourceType.dubbedProviderStream) {
      if (providerName != null && providerName!.trim().isNotEmpty) {
        parts.add(providerName!.trim());
      }
      if (qualityLabel != null &&
          qualityLabel!.trim().isNotEmpty &&
          qualityLabel!.toLowerCase() != 'auto') {
        parts.add(qualityLabel!.trim());
      }
    } else {
      final cleanRaw = rawLabel.trim();
      final langName = AudioLanguageHelper.localizedLanguageName(
        languageCode,
        s,
        fallback: '',
      );
      if (cleanRaw.isNotEmpty &&
          cleanRaw.toLowerCase() != langName.toLowerCase() &&
          cleanRaw.toLowerCase() != languageCode.toLowerCase() &&
          cleanRaw.length <= 42) {
        parts.add(cleanRaw);
      }
      if (channels != null && channels!.trim().isNotEmpty) {
        parts.add(channels!.trim());
      }
    }
    if (parts.isEmpty) return null;
    return parts.join(' • ');
  }
}

/// Language normalization, dubbing keyword detection, and HLS `#EXT-X-MEDIA:TYPE=AUDIO`
/// parsing utilities for Cineva's multi-audio engine.
class AudioLanguageHelper {
  AudioLanguageHelper._();

  static const Map<String, String> _isoAliasMap = {
    // Indonesian
    'id': 'id',
    'in': 'id',
    'ind': 'id',
    'indo': 'id',
    'indonesia': 'id',
    'indonesian': 'id',
    'bahasa indonesia': 'id',
    'bahasa': 'id',
    // English
    'en': 'en',
    'eng': 'en',
    'english': 'en',
    'inggris': 'en',
    // Hindi
    'hi': 'hi',
    'hin': 'hi',
    'hindi': 'hi',
    // Japanese
    'ja': 'ja',
    'jp': 'ja',
    'jpn': 'ja',
    'japanese': 'ja',
    'jepang': 'ja',
    // Korean
    'ko': 'ko',
    'kr': 'ko',
    'kor': 'ko',
    'korean': 'ko',
    'korea': 'ko',
    // Chinese / Mandarin / Cantonese
    'zh': 'zh',
    'zho': 'zh',
    'chi': 'zh',
    'cmn': 'zh',
    'yue': 'zh',
    'chinese': 'zh',
    'mandarin': 'zh',
    'cantonese': 'zh',
    // Italian
    'it': 'it',
    'ita': 'it',
    'italian': 'it',
    'italiano': 'it',
    'italia': 'it',
    // Spanish
    'es': 'es',
    'spa': 'es',
    'spanish': 'es',
    'espanol': 'es',
    'español': 'es',
    'latino': 'es',
    'castellano': 'es',
    'spanyol': 'es',
    // French
    'fr': 'fr',
    'fra': 'fr',
    'fre': 'fr',
    'french': 'fr',
    'francais': 'fr',
    'français': 'fr',
    'prancis': 'fr',
    // German
    'de': 'de',
    'deu': 'de',
    'ger': 'de',
    'german': 'de',
    'deutsch': 'de',
    'jerman': 'de',
    // Portuguese
    'pt': 'pt',
    'por': 'pt',
    'portuguese': 'pt',
    'portugues': 'pt',
    'português': 'pt',
    'brazilian': 'pt',
    // Russian
    'ru': 'ru',
    'rus': 'ru',
    'russian': 'ru',
    'rusia': 'ru',
    // Arabic
    'ar': 'ar',
    'ara': 'ar',
    'arabic': 'ar',
    'arab': 'ar',
    // Tamil
    'ta': 'ta',
    'tam': 'ta',
    'tamil': 'ta',
    // Telugu
    'te': 'te',
    'tel': 'te',
    'telugu': 'te',
    // Malayalam
    'ml': 'ml',
    'mal': 'ml',
    'malayalam': 'ml',
    // Bengali
    'bn': 'bn',
    'ben': 'bn',
    'bengali': 'bn',
    // Thai
    'th': 'th',
    'tha': 'th',
    'thai': 'th',
    // Turkish
    'tr': 'tr',
    'tur': 'tr',
    'turkish': 'tr',
    'turki': 'tr',
    // Vietnamese
    'vi': 'vi',
    'vie': 'vi',
    'vietnamese': 'vi',
    // Malay
    'ms': 'ms',
    'msa': 'ms',
    'may': 'ms',
    'malay': 'ms',
    'melayu': 'ms',
    // Filipino / Tagalog
    'tl': 'tl',
    'fil': 'tl',
    'tagalog': 'tl',
    'filipino': 'tl',
    // Polish
    'pl': 'pl',
    'pol': 'pl',
    'polish': 'pl',
    // Dutch
    'nl': 'nl',
    'nld': 'nl',
    'dut': 'nl',
    'dutch': 'nl',
  };

  /// Returns `true` for `media_kit` pseudo-tracks (`auto`, `no`) that are not real streams.
  static bool isPseudoTrack(AudioTrack track) {
    final id = track.id.trim().toLowerCase();
    return id.isEmpty || id == 'auto' || id == 'no';
  }

  /// Filters out `auto` and `no` pseudo-tracks from `media_kit`'s audio track list.
  static List<AudioTrack> filterRealAudioTracks(List<AudioTrack> tracks) {
    return tracks.where((t) => !isPseudoTrack(t)).toList();
  }

  /// Normalizes ISO-639-1/2/3 codes, BCP-47 tags (e.g. `en-US`, `pt-BR`, `id-ID`),
  /// or free-text language labels into a canonical 2-letter code (`id`, `en`, `hi`, ...),
  /// `'multi'` for multi/dual audio, or `'unknown'`.
  static String normalizeLanguageCode(String? raw) {
    if (raw == null) return 'unknown';
    final cleaned = raw.trim().toLowerCase();
    if (cleaned.isEmpty ||
        cleaned == 'und' ||
        cleaned == 'unknown' ||
        cleaned == 'auto' ||
        cleaned == 'no') {
      return 'unknown';
    }

    // Direct alias hit
    final direct = _isoAliasMap[cleaned];
    if (direct != null) return direct;

    // BCP-47 hyphen/underscore prefix (e.g. en-us, id_ID, zh-hant)
    final primarySubtag = cleaned.split(RegExp(r'[-_]')).first;
    final subtagHit = _isoAliasMap[primarySubtag];
    if (subtagHit != null) return subtagHit;

    // Token scan for descriptive labels such as "Indonesian (Dub)", "Hindi 5.1", "Eng Dub"
    final detected = detectLanguagesFromText(cleaned);
    if (detected.isNotEmpty) {
      return detected.first;
    }

    if (isDualAudioText(cleaned) || isMultiAudioText(cleaned)) {
      return 'multi';
    }

    return 'unknown';
  }

  /// Extracts all recognizable language codes from free-text server/link/track descriptions
  /// (e.g. `"4KHDHub Hindi + English Dual Audio"`, `"Indo Dub 1080p"`, `"AnimeKai (Dub)"`).
  static List<String> detectLanguagesFromText(String? text) {
    if (text == null || text.trim().isEmpty) return const [];
    final lower = text.toLowerCase();
    final found = <String>[];

    void addCode(String code) {
      if (!found.contains(code)) found.add(code);
    }

    // Explicit multi-word phrases first
    if (lower.contains('bahasa indonesia') ||
        lower.contains('sulih suara') ||
        RegExp(r'\b(indo|indonesian|indonesia)\b').hasMatch(lower) ||
        RegExp(r'\b(id|ind)[\s._-]*(dub|audio)\b').hasMatch(lower) ||
        RegExp(r'\b(dub)[\s._-]*(id|ind|indo)\b').hasMatch(lower)) {
      addCode('id');
    }

    if (RegExp(r'\b(hindi|hin)\b').hasMatch(lower) ||
        RegExp(r'\bhi[\s._-]*(dub|audio)\b').hasMatch(lower)) {
      addCode('hi');
    }

    if (RegExp(r'\b(english|eng)\b').hasMatch(lower) ||
        RegExp(r'\ben[\s._-]*(dub|audio)\b').hasMatch(lower)) {
      addCode('en');
    }

    if (RegExp(r'\b(japanese|jpn|jap)\b').hasMatch(lower)) {
      addCode('ja');
    }

    if (RegExp(r'\b(korean|kor)\b').hasMatch(lower)) {
      addCode('ko');
    }

    if (RegExp(r'\b(chinese|mandarin|cantonese|zho|cmn)\b').hasMatch(lower)) {
      addCode('zh');
    }

    if (RegExp(r'\b(italian|italiano|ita)\b').hasMatch(lower)) {
      addCode('it');
    }

    if (RegExp(r'\b(spanish|espanol|español|latino|castellano|spa)\b')
        .hasMatch(lower)) {
      addCode('es');
    }

    if (RegExp(r'\b(french|francais|français|fra|fre|vff|vfq)\b')
        .hasMatch(lower)) {
      addCode('fr');
    }

    if (RegExp(r'\b(german|deutsch|deu|ger)\b').hasMatch(lower)) {
      addCode('de');
    }

    if (RegExp(r'\b(portuguese|portugues|português|pt-br|dublado)\b')
        .hasMatch(lower)) {
      addCode('pt');
    }

    if (RegExp(r'\b(russian|rus)\b').hasMatch(lower)) {
      addCode('ru');
    }

    if (RegExp(r'\b(arabic|ara)\b').hasMatch(lower)) {
      addCode('ar');
    }

    if (RegExp(r'\b(tamil|tam)\b').hasMatch(lower)) {
      addCode('ta');
    }

    if (RegExp(r'\b(telugu|tel)\b').hasMatch(lower)) {
      addCode('te');
    }

    if (RegExp(r'\b(malayalam)\b').hasMatch(lower)) {
      addCode('ml');
    }

    if (RegExp(r'\b(bengali|bangla)\b').hasMatch(lower)) {
      addCode('bn');
    }

    if (RegExp(r'\b(thai|tha)\b').hasMatch(lower)) {
      addCode('th');
    }

    if (RegExp(r'\b(turkish|turki|tur)\b').hasMatch(lower)) {
      addCode('tr');
    }

    if (RegExp(r'\b(vietnamese|viet)\b').hasMatch(lower)) {
      addCode('vi');
    }

    if (RegExp(r'\b(malay|melayu)\b').hasMatch(lower)) {
      addCode('ms');
    }

    if (RegExp(r'\b(tagalog|filipino)\b').hasMatch(lower)) {
      addCode('tl');
    }

    // Flag emojis sometimes returned by aggregators / scrapers
    if (text.contains('🇮🇩')) addCode('id');
    if (text.contains('🇮🇳')) addCode('hi');
    if (text.contains('🇺🇸') || text.contains('🇬🇧')) addCode('en');
    if (text.contains('🇯🇵')) addCode('ja');
    if (text.contains('🇰🇷')) addCode('ko');
    if (text.contains('🇮🇹')) addCode('it');
    if (text.contains('🇪🇸') || text.contains('🇲🇽')) addCode('es');
    if (text.contains('🇫🇷')) addCode('fr');
    if (text.contains('🇩🇪')) addCode('de');
    if (text.contains('🇧🇷') || text.contains('🇵🇹')) addCode('pt');
    if (text.contains('🇷🇺')) addCode('ru');

    return found;
  }

  /// Detects explicit dubbing indicators in a link/server/track label.
  static bool isExplicitDubText(String? text) {
    if (text == null || text.trim().isEmpty) return false;
    final lower = text.toLowerCase();
    return RegExp(
      r'\b(dub|dubbed|dubbing|sulih suara|dublado|vff|vfq)\b',
    ).hasMatch(lower);
  }

  /// Detects dual-audio indicators in a link/server/track label.
  static bool isDualAudioText(String? text) {
    if (text == null || text.trim().isEmpty) return false;
    final lower = text.toLowerCase();
    return RegExp(r'\b(dual[\s._-]*audio|dual)\b').hasMatch(lower);
  }

  /// Detects multi-audio indicators in a link/server/track label.
  static bool isMultiAudioText(String? text) {
    if (text == null || text.trim().isEmpty) return false;
    final lower = text.toLowerCase();
    return RegExp(r'\b(multi[\s._-]*audio|multi[\s._-]*lang|multi)\b')
        .hasMatch(lower);
  }

  /// Parses `#EXT-X-MEDIA:TYPE=AUDIO` lines from an HLS master `.m3u8` playlist.
  static List<HlsAudioRendition> parseHlsAudioRenditions(
    String playlistContent, {
    required String masterPlaylistUrl,
    required String Function(String rawUri, String baseUrl) resolveUrl,
  }) {
    if (playlistContent.isEmpty || !playlistContent.contains('#EXT-X-MEDIA:')) {
      return const [];
    }

    final renditions = <HlsAudioRendition>[];
    final seenKeys = <String>{};

    for (final rawLine in playlistContent.split('\n')) {
      final line = rawLine.trim();
      if (!line.startsWith('#EXT-X-MEDIA:')) continue;

      final attrs = _parseHlsAttributes(
        line.substring('#EXT-X-MEDIA:'.length),
      );
      final type = attrs['TYPE']?.toUpperCase();
      if (type != 'AUDIO') continue;

      final rawUri = attrs['URI'];
      final resolvedUri = (rawUri != null && rawUri.isNotEmpty)
          ? resolveUrl(rawUri, masterPlaylistUrl)
          : null;
      final groupId = attrs['GROUP-ID'];
      final name = attrs['NAME'];
      final language = attrs['LANGUAGE'];
      final isDefault = attrs['DEFAULT']?.toUpperCase() == 'YES';
      final autoSelect = attrs['AUTOSELECT']?.toUpperCase() == 'YES';
      final channels = attrs['CHANNELS'];

      final dedupeKey =
          '${(language ?? '').toLowerCase()}|${(name ?? '').toLowerCase()}|${resolvedUri ?? ''}';
      if (!seenKeys.add(dedupeKey)) continue;

      renditions.add(
        HlsAudioRendition(
          groupId: groupId,
          name: name,
          language: language,
          uri: resolvedUri,
          isDefault: isDefault,
          autoSelect: autoSelect,
          channels: channels,
        ),
      );
    }

    return renditions;
  }

  static Map<String, String> _parseHlsAttributes(String attributeString) {
    final result = <String, String>{};
    final regex = RegExp(r'([A-Z0-9-]+)=("([^"]*)"|([^,]*))');
    for (final match in regex.allMatches(attributeString)) {
      final key = match.group(1);
      final quotedValue = match.group(3);
      final bareValue = match.group(4);
      if (key != null) {
        result[key] = (quotedValue ?? bareValue ?? '').trim();
      }
    }
    return result;
  }

  /// Returns a localized language name in Indonesian, English, or Hindi.
  static String localizedLanguageName(
    String code,
    AppStrings s, {
    String fallback = '',
  }) {
    final norm = code.trim().toLowerCase();
    switch (norm) {
      case 'id':
        return s.tr('Bahasa Indonesia', 'Indonesian', 'इंडोनेशियाई');
      case 'en':
        return s.tr('Bahasa Inggris', 'English', 'अंग्रेज़ी');
      case 'hi':
        return s.tr('Bahasa Hindi', 'Hindi', 'हिन्दी');
      case 'ja':
        return s.tr('Bahasa Jepang', 'Japanese', 'जापानी');
      case 'ko':
        return s.tr('Bahasa Korea', 'Korean', 'कोरियाई');
      case 'zh':
        return s.tr('Bahasa Mandarin', 'Chinese', 'चीनी');
      case 'it':
        return s.tr('Bahasa Italia', 'Italian', 'इतालवी');
      case 'es':
        return s.tr('Bahasa Spanyol', 'Spanish', 'स्पेनिश');
      case 'fr':
        return s.tr('Bahasa Prancis', 'French', 'फ़्रेंच');
      case 'de':
        return s.tr('Bahasa Jerman', 'German', 'जर्मन');
      case 'pt':
        return s.tr('Bahasa Portugis', 'Portuguese', 'पुर्तगाली');
      case 'ru':
        return s.tr('Bahasa Rusia', 'Russian', 'रूसी');
      case 'ar':
        return s.tr('Bahasa Arab', 'Arabic', 'अरबी');
      case 'ta':
        return s.tr('Bahasa Tamil', 'Tamil', 'तमिल');
      case 'te':
        return s.tr('Bahasa Telugu', 'Telugu', 'तेलुगु');
      case 'ml':
        return s.tr('Bahasa Malayalam', 'Malayalam', 'मलयालम');
      case 'bn':
        return s.tr('Bahasa Bengali', 'Bengali', 'बंगाली');
      case 'th':
        return s.tr('Bahasa Thailand', 'Thai', 'थाई');
      case 'tr':
        return s.tr('Bahasa Turki', 'Turkish', 'तुर्की');
      case 'vi':
        return s.tr('Bahasa Vietnam', 'Vietnamese', 'वियतनामी');
      case 'ms':
        return s.tr('Bahasa Melayu', 'Malay', 'मलय');
      case 'tl':
        return s.tr('Bahasa Filipina', 'Filipino', 'फ़िलिपिनो');
      case 'pl':
        return s.tr('Bahasa Polandia', 'Polish', 'पोलिश');
      case 'nl':
        return s.tr('Bahasa Belanda', 'Dutch', 'डच');
      case 'multi':
        return s.playerAudioMultiLabel;
      default:
        final cleanFallback = fallback.trim();
        if (cleanFallback.isNotEmpty) return cleanFallback;
        return s.playerAudioDefaultTrack;
    }
  }
}
