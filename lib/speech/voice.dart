import 'package:flutter/foundation.dart';

/// How natural a voice sounds, going by what the device says about it.
enum VoiceQuality { plain, basic, normal, enhanced, premium }

/// One of the device's own voices.
@immutable
class Voice {
  const Voice({
    required this.name,
    required this.locale,
    required this.quality,
    this.identifier,
  });

  final String name;

  /// Such as "en-GB".
  final String locale;
  final VoiceQuality quality;

  /// Only Apple's voices have one.
  final String? identifier;

  String get id => identifier ?? name;

  /// The name without the quality Apple puts behind it: "Ava (Premium)".
  String get shortName => name.replaceFirst(RegExp(r' \(.*\)$'), '');

  String get accent {
    final parts = locale.toLowerCase().split(RegExp('[-_]'));
    if (parts.contains('gbsct') || parts.contains('scotland')) {
      return 'Scottish';
    }
    return switch (parts.elementAtOrNull(1)) {
      'us' => 'American',
      'gb' => 'British',
      'au' => 'Australian',
      'ca' => 'Canadian',
      'ie' => 'Irish',
      'in' => 'Indian',
      'ng' => 'Nigerian',
      'nz' => 'New Zealand',
      'za' => 'South African',
      _ => locale,
    };
  }
}

/// The English voices in the speech engine's list that work offline.
List<Voice> readVoices(Object? list) => [
  if (list is List<Object?>)
    for (final v in list.whereType<Map<Object?, Object?>>())
      if ('${v['locale']}'.toLowerCase().startsWith('en') &&
          v['network_required'] != '1' &&
          !'${v['features']}'.contains('notInstalled') &&
          !_isNovelty('${v['identifier']}'))
        Voice(
          name: '${v['name']}',
          locale: '${v['locale']}',
          identifier: v['identifier'] as String?,
          quality: switch (v['quality']) {
            'very high' || 'premium' => VoiceQuality.premium,
            'high' || 'enhanced' => VoiceQuality.enhanced,
            'normal' => VoiceQuality.normal,
            // Apple's built-in ones. Siri's are as small as the others, but
            // made for conversation.
            'default' when !'${v['identifier']}'.contains('.siri_') =>
              VoiceQuality.plain,
            _ => VoiceQuality.basic,
          },
        ),
];

/// Apple's singing cellos, and robots from the last century.
bool _isNovelty(String identifier) =>
    identifier.startsWith('com.apple.speech.synthesis.voice.') ||
    identifier.startsWith('com.apple.eloquence.');

/// What Ana uses unless told otherwise.
Voice? bestVoice(List<Voice> voices) {
  int score(Voice v) =>
      v.quality.index * 2 + (v.locale.toLowerCase() == 'en-us' ? 1 : 0);
  return ([
    ...voices,
  ]..sort((a, b) => score(b).compareTo(score(a)))).firstOrNull;
}
