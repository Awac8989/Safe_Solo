import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:safesolo/services/ai_solocare_service.dart';
import 'package:safesolo/services/solocare_voice_service.dart';

void main() {
  group('Nhóm 70 — Vietnamese TTS Engine Preference (Samsung -> Google TTS)', () {
    test('1. SoloCareVoiceService produces clean Vietnamese spoken chunks', () {
      final msg = SoloCareMessage(
        role: 'assistant',
        content: 'Hãy gọi 115 ngay nếu khó thở, đo SpO2 và giữ bình tĩnh nhé!',
        timestamp: DateTime(2026, 12, 9),
        mode: SoloCareMode.companion,
        spokenScript: 'Bạn hãy uống nước ấm, nghỉ ngơi và gọi 115 nếu có dấu hiệu bất thường nhé!',
      );
      final chunks = SoloCareVoiceService.instance.buildStructuredSpeechChunks(msg);
      expect(chunks, isNotEmpty);
      expect(chunks.join(' '), contains('một một năm'));
      expect(chunks.join(' '), contains('uống nước ấm'));
    });

    test('2. AndroidManifest declares com.google.android.tts package query and EmergencyAlarmHelper binds it for vi-VN', () {
      final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
      expect(manifest, contains('com.google.android.tts'));
      expect(manifest, contains('android.intent.action.TTS_SERVICE'));

      final helper = File('android/app/src/main/kotlin/com/example/safesolo/EmergencyAlarmHelper.kt').readAsStringSync();
      expect(helper, contains('GOOGLE_TTS_ENGINE = "com.google.android.tts"'));
      expect(helper, contains('ensureTtsEngineForLocale'));
      expect(helper, contains('KEY_FEATURE_NOT_INSTALLED'));
      expect(helper, contains('applyLocaleAndVoice'));

      final mainAct = File('android/app/src/main/kotlin/com/example/safesolo/MainActivity.kt').readAsStringSync();
      expect(mainAct, contains('RecognizerIntent.EXTRA_LANGUAGE_PREFERENCE'));
    });
  });
}
