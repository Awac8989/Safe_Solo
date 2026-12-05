import 'package:flutter/material.dart';

import 'ai_solocare_service.dart';
import 'native_alarm_bridge.dart';
import 'watch_sync_manager.dart';

/// Hồ sơ giọng đọc ngữ cảnh chuyên môn & vui vẻ cho SoloCare AI 4.0 & Hero Tactical AI.
enum SoloCareVoiceProfile {
  cheerfulCompanion,
  emergencyCpr,
  calmReassurance,
  clinicalFirstAid,
  medicationPharmacist,
  stealthSafety,
  generalCare,
}

extension SoloCareVoiceProfileX on SoloCareVoiceProfile {
  String get apiValue {
    switch (this) {
      case SoloCareVoiceProfile.cheerfulCompanion:
        return 'CHEERFUL_COMPANION';
      case SoloCareVoiceProfile.emergencyCpr:
        return 'EMERGENCY_CPR';
      case SoloCareVoiceProfile.calmReassurance:
        return 'CALM_REASSURANCE';
      case SoloCareVoiceProfile.clinicalFirstAid:
        return 'CLINICAL_FIRST_AID';
      case SoloCareVoiceProfile.medicationPharmacist:
        return 'MEDICATION_PHARMACIST';
      case SoloCareVoiceProfile.stealthSafety:
        return 'STEALTH_SAFETY';
      case SoloCareVoiceProfile.generalCare:
        return 'GENERAL_CARE';
    }
  }

  String get labelVi {
    switch (this) {
      case SoloCareVoiceProfile.cheerfulCompanion:
        return 'Vui vẻ · Tươi sáng';
      case SoloCareVoiceProfile.emergencyCpr:
        return 'Cấp cứu khẩn cấp';
      case SoloCareVoiceProfile.calmReassurance:
        return 'Trấn an · Hít thở';
      case SoloCareVoiceProfile.clinicalFirstAid:
        return 'Lâm sàng y khoa';
      case SoloCareVoiceProfile.medicationPharmacist:
        return 'Dược sĩ DrugShield';
      case SoloCareVoiceProfile.stealthSafety:
        return 'An ninh kín đáo';
      case SoloCareVoiceProfile.generalCare:
        return 'Đồng hành tự nhiên';
    }
  }

  String get shortBadge {
    switch (this) {
      case SoloCareVoiceProfile.cheerfulCompanion:
        return 'Giọng Vui vẻ';
      case SoloCareVoiceProfile.emergencyCpr:
        return 'Giọng Cấp cứu';
      case SoloCareVoiceProfile.calmReassurance:
        return 'Giọng Trấn an';
      case SoloCareVoiceProfile.clinicalFirstAid:
        return 'Giọng Y khoa';
      case SoloCareVoiceProfile.medicationPharmacist:
        return 'Giọng Dược lý';
      case SoloCareVoiceProfile.stealthSafety:
        return 'Giọng Kín đáo';
      case SoloCareVoiceProfile.generalCare:
        return 'Giọng Tự nhiên';
    }
  }

  String get descriptionVi {
    switch (this) {
      case SoloCareVoiceProfile.cheerfulCompanion:
        return 'Tươi tắn, giàu năng lượng, nhấn nhá tự nhiên khi trò chuyện, tư vấn & hướng dẫn app';
      case SoloCareVoiceProfile.emergencyCpr:
        return 'Dứt khoát, nhấn mạnh khẩu lệnh sinh tử và chỉ dẫn gọi 115 ngay';
      case SoloCareVoiceProfile.calmReassurance:
        return 'Trầm ấm, chậm rãi, ngắt nhịp sâu giúp hạ nhịp tim & giảm hoảng loạn';
      case SoloCareVoiceProfile.clinicalFirstAid:
        return 'Rành mạch chuẩn y khoa theo từng bước sơ cứu & lưu ý chống chỉ định';
      case SoloCareVoiceProfile.medicationPharmacist:
        return 'Cẩn trọng, nhấn rõ cảnh báo dị ứng thuốc, liều dùng và tương tác';
      case SoloCareVoiceProfile.stealthSafety:
        return 'Ngắn gọn, tông thấp; khuyến cáo dùng tai nghe khi gặp tình huống nhạy cảm';
      case SoloCareVoiceProfile.generalCare:
        return 'Ấm áp, tự nhiên cho hỏi đáp sinh hoạt và điều khiển SafeSolo';
    }
  }

  double get baseSpeechRate {
    switch (this) {
      case SoloCareVoiceProfile.cheerfulCompanion:
        return 1.01;
      case SoloCareVoiceProfile.emergencyCpr:
        return 0.96;
      case SoloCareVoiceProfile.calmReassurance:
        return 0.80;
      case SoloCareVoiceProfile.clinicalFirstAid:
        return 0.90;
      case SoloCareVoiceProfile.medicationPharmacist:
        return 0.88;
      case SoloCareVoiceProfile.stealthSafety:
        return 0.92;
      case SoloCareVoiceProfile.generalCare:
        return 0.94;
    }
  }

  double get basePitch {
    switch (this) {
      case SoloCareVoiceProfile.cheerfulCompanion:
        return 1.12;
      case SoloCareVoiceProfile.emergencyCpr:
        return 1.04;
      case SoloCareVoiceProfile.calmReassurance:
        return 0.91;
      case SoloCareVoiceProfile.clinicalFirstAid:
        return 0.98;
      case SoloCareVoiceProfile.medicationPharmacist:
        return 0.96;
      case SoloCareVoiceProfile.stealthSafety:
        return 0.88;
      case SoloCareVoiceProfile.generalCare:
        return 1.00;
    }
  }

  int get pauseMs {
    switch (this) {
      case SoloCareVoiceProfile.cheerfulCompanion:
        return 190;
      case SoloCareVoiceProfile.emergencyCpr:
        return 260;
      case SoloCareVoiceProfile.calmReassurance:
        return 520;
      case SoloCareVoiceProfile.clinicalFirstAid:
        return 360;
      case SoloCareVoiceProfile.medicationPharmacist:
        return 360;
      case SoloCareVoiceProfile.stealthSafety:
        return 240;
      case SoloCareVoiceProfile.generalCare:
        return 300;
    }
  }

  String get nativeUsageType {
    switch (this) {
      case SoloCareVoiceProfile.cheerfulCompanion:
        return 'cheerful';
      case SoloCareVoiceProfile.emergencyCpr:
        return 'emergency';
      case SoloCareVoiceProfile.calmReassurance:
        return 'calm';
      case SoloCareVoiceProfile.stealthSafety:
        return 'stealth';
      case SoloCareVoiceProfile.clinicalFirstAid:
      case SoloCareVoiceProfile.medicationPharmacist:
        return 'clinical';
      case SoloCareVoiceProfile.generalCare:
        return 'general';
    }
  }

  Color get accentColor {
    switch (this) {
      case SoloCareVoiceProfile.cheerfulCompanion:
        return const Color(0xFFF59E0B);
      case SoloCareVoiceProfile.emergencyCpr:
        return const Color(0xFFDC2626);
      case SoloCareVoiceProfile.calmReassurance:
        return const Color(0xFF0284C7);
      case SoloCareVoiceProfile.clinicalFirstAid:
        return const Color(0xFF059669);
      case SoloCareVoiceProfile.medicationPharmacist:
        return const Color(0xFF7C3AED);
      case SoloCareVoiceProfile.stealthSafety:
        return const Color(0xFFD97706);
      case SoloCareVoiceProfile.generalCare:
        return const Color(0xFF10B981);
    }
  }

  IconData get icon {
    switch (this) {
      case SoloCareVoiceProfile.cheerfulCompanion:
        return Icons.sentiment_very_satisfied_rounded;
      case SoloCareVoiceProfile.emergencyCpr:
        return Icons.emergency_rounded;
      case SoloCareVoiceProfile.calmReassurance:
        return Icons.self_improvement_rounded;
      case SoloCareVoiceProfile.clinicalFirstAid:
        return Icons.medical_services_rounded;
      case SoloCareVoiceProfile.medicationPharmacist:
        return Icons.medication_rounded;
      case SoloCareVoiceProfile.stealthSafety:
        return Icons.hearing_rounded;
      case SoloCareVoiceProfile.generalCare:
        return Icons.record_voice_over_rounded;
    }
  }

  static SoloCareVoiceProfile? fromApi(String? raw) {
    switch ((raw ?? '').trim().toUpperCase()) {
      case 'CHEERFUL_COMPANION':
      case 'CHEERFUL':
      case 'FUNNY':
      case 'PLAYFUL':
        return SoloCareVoiceProfile.cheerfulCompanion;
      case 'EMERGENCY_CPR':
      case 'EMERGENCY':
      case 'CRITICAL':
        return SoloCareVoiceProfile.emergencyCpr;
      case 'CALM_REASSURANCE':
      case 'CALM':
      case 'BREATHING':
        return SoloCareVoiceProfile.calmReassurance;
      case 'CLINICAL_FIRST_AID':
      case 'FIRST_AID':
      case 'CLINICAL':
        return SoloCareVoiceProfile.clinicalFirstAid;
      case 'MEDICATION_PHARMACIST':
      case 'MEDICATION':
      case 'PHARMACIST':
        return SoloCareVoiceProfile.medicationPharmacist;
      case 'STEALTH_SAFETY':
      case 'STEALTH':
      case 'SECURITY':
        return SoloCareVoiceProfile.stealthSafety;
      case 'GENERAL_CARE':
      case 'GENERAL':
        return SoloCareVoiceProfile.generalCare;
      default:
        return null;
    }
  }
}

/// Bộ điều phối giọng đọc y khoa theo ngữ cảnh cho SoloCare AI 3.0 & Hero Tactical Co-Pilot.
class SoloCareVoiceService extends ChangeNotifier {
  SoloCareVoiceService._internal();
  static final SoloCareVoiceService instance = SoloCareVoiceService._internal();

  bool _listenerBound = false;
  bool _isSpeaking = false;
  String? _speakingMessageKey;
  SoloCareVoiceProfile _activeProfile = SoloCareVoiceProfile.generalCare;
  SoloCareVoiceProfile? _manualProfileOverride; // null = Tự động chọn theo ngữ cảnh
  double _speedMultiplier = 1.0; // 0.85x | 1.0x | 1.15x
  String? _selectedVoiceName;
  List<Map<String, dynamic>> _availableVoices = const [];
  int _currentChunkIndex = 0;
  int _totalChunks = 0;
  List<String> _activeChunks = const [];

  bool get isSpeaking => _isSpeaking;
  String? get speakingMessageKey => _speakingMessageKey;
  SoloCareVoiceProfile get activeProfile => _activeProfile;
  SoloCareVoiceProfile? get manualProfileOverride => _manualProfileOverride;
  double get speedMultiplier => _speedMultiplier;
  String? get selectedVoiceName => _selectedVoiceName;
  List<Map<String, dynamic>> get availableVoices => List.unmodifiable(_availableVoices);
  int get currentChunkIndex => _currentChunkIndex;
  int get totalChunks => _totalChunks;
  String get currentChunkPreview {
    if (_activeChunks.isEmpty) return '';
    final safeIdx = _currentChunkIndex.clamp(0, _activeChunks.length - 1);
    return _activeChunks[safeIdx];
  }

  void ensureBound() {
    if (_listenerBound) return;
    _listenerBound = true;
    NativeAlarmBridge.instance.addAiTtsListener(_handleNativeTtsEvent);
  }

  void _handleNativeTtsEvent(Map<String, dynamic> event) {
    final state = (event['state'] ?? '').toString();
    switch (state) {
      case 'chunk_started':
        _isSpeaking = true;
        _currentChunkIndex = (event['chunkIndex'] as num?)?.toInt() ?? _currentChunkIndex;
        _totalChunks = (event['totalChunks'] as num?)?.toInt() ?? _totalChunks;
        notifyListeners();
        break;
      case 'completed':
      case 'stopped':
      case 'error':
        _isSpeaking = false;
        _speakingMessageKey = null;
        _currentChunkIndex = 0;
        _totalChunks = 0;
        _activeChunks = const [];
        notifyListeners();
        break;
    }
  }

  Future<void> refreshAvailableVoices({String language = 'vi-VN'}) async {
    if (WatchSyncManager.kIsTesting) return;
    ensureBound();
    final voices = await NativeAlarmBridge.instance.getAvailableAiVoices(language: language);
    _availableVoices = voices;
    notifyListeners();
  }

  void setManualProfileOverride(SoloCareVoiceProfile? profile) {
    _manualProfileOverride = profile;
    if (profile != null) {
      _activeProfile = profile;
    }
    notifyListeners();
  }

  void setSpeedMultiplier(double multiplier) {
    _speedMultiplier = multiplier.clamp(0.80, 1.25);
    notifyListeners();
  }

  void cycleSpeedMultiplier() {
    if (_speedMultiplier < 0.92) {
      _speedMultiplier = 1.0;
    } else if (_speedMultiplier < 1.08) {
      _speedMultiplier = 1.15;
    } else {
      _speedMultiplier = 0.85;
    }
    notifyListeners();
  }

  void setSelectedVoiceName(String? voiceName) {
    _selectedVoiceName = (voiceName != null && voiceName.trim().isNotEmpty) ? voiceName.trim() : null;
    notifyListeners();
  }

  /// Tự động suy luận ngữ cảnh giọng đọc chuyên môn phù hợp nhất từ phản hồi AI.
  SoloCareVoiceProfile inferVoiceProfile(SoloCareMessage message) {
    if (_manualProfileOverride != null) return _manualProfileOverride!;

    final fromBackend = SoloCareVoiceProfileX.fromApi(message.voiceProfile);
    if (fromBackend != null) return fromBackend;

    final lower = '${message.triageTitle} ${message.content} ${message.spokenScript}'.toLowerCase();

    if (message.suggest115 ||
        message.triageLevel == 'RED_CALL_115_NOW' ||
        lower.contains('ép tim') ||
        lower.contains('cpr') ||
        lower.contains('đột quỵ') ||
        lower.contains('ngừng thở') ||
        lower.contains('sốc phản vệ') ||
        lower.contains('máu phun')) {
      return SoloCareVoiceProfile.emergencyCpr;
    }

    if (lower.contains('bám đuôi') ||
        lower.contains('theo dõi') ||
        lower.contains('khống chế') ||
        lower.contains('đe dọa') ||
        lower.contains('cuộc gọi thoát hiểm') ||
        lower.contains('duress')) {
      return SoloCareVoiceProfile.stealthSafety;
    }

    if (message.suggestBreathing ||
        lower.contains('4-7-8') ||
        lower.contains('5-4-3-2-1') ||
        lower.contains('hoảng loạn') ||
        lower.contains('hít sâu') ||
        lower.contains('khó ngủ') ||
        lower.contains('lo âu')) {
      return SoloCareVoiceProfile.calmReassurance;
    }

    if (message.allergyWarning.isNotEmpty ||
        message.mode == SoloCareMode.medication ||
        lower.contains('dị ứng thuốc') ||
        lower.contains('tương tác thuốc') ||
        lower.contains('paracetamol') ||
        lower.contains('ibuprofen') ||
        lower.contains('drugshield')) {
      return SoloCareVoiceProfile.medicationPharmacist;
    }

    if (message.mode == SoloCareMode.wound ||
        message.triageLevel == 'YELLOW_SEE_DOCTOR_24H' ||
        message.triageLevel == 'GREEN_HOME_CARE' ||
        message.contraindications.isNotEmpty ||
        lower.contains('sơ cứu') ||
        lower.contains('bỏng') ||
        lower.contains('cầm máu') ||
        lower.contains('heimlich') ||
        lower.contains('gãy xương') ||
        lower.contains('ngộ độc')) {
      return SoloCareVoiceProfile.clinicalFirstAid;
    }

    // Nhóm 47: Tự động bật giọng Vui vẻ · Tươi sáng cho hội thoại tự nhiên / vui nhộn / tư vấn SafeSolo
    // (nhưng vẫn giữ generalCare cho tin nhắn trung tính không mang persona/dấu hiệu vui vẻ để tương thích ngược).
    final isExplicitCheerful = message.personaStyle.toUpperCase() == 'FUNNY_FRIENDLY' ||
        message.moodTone.toUpperCase() == 'CHEERFUL_PLAYFUL' ||
        lower.contains('😄') ||
        lower.contains('😂') ||
        lower.contains('🤣') ||
        lower.contains('🎉') ||
        lower.contains('haha') ||
        lower.contains('hehe') ||
        lower.contains('hê lô') ||
        lower.contains('đố vui') ||
        lower.contains('chuyện cười') ||
        lower.contains('truyện cười') ||
        lower.contains('safefeed') ||
        lower.contains('tối nay ăn gì') ||
        lower.contains('xả stress');
    if (isExplicitCheerful) {
      return SoloCareVoiceProfile.cheerfulCompanion;
    }

    return SoloCareVoiceProfile.generalCare;
  }

  /// Chuẩn hóa văn bản y khoa tiếng Việt để Android TTS phát âm chuẩn chuyên môn, không đọc ký tự rác/emoji.
  static String normalizeMedicalVietnameseForSpeech(String raw) {
    if (raw.trim().isEmpty) return '';
    var text = raw;

    // 1. Gỡ code block, URL, Markdown
    text = text.replaceAll(RegExp(r'```[\s\S]*?```'), ' ');
    text = text.replaceAll(RegExp(r'https?://\S+'), ' ');
    text = text.replaceAll(RegExp(r'\[([^\]]+)\]\([^)]+\)'), r'$1');
    text = text.replaceAll(RegExp(r'^#{1,6}\s*', multiLine: true), '');
    text = text.replaceAll(RegExp(r'[*_`~>|]+'), ' ');

    // 2. Gỡ toàn bộ Emoji, biểu tượng cảm xúc dạng chữ & ký tự tượng hình Unicode để TTS không bị vấp
    text = text.replaceAll(RegExp(r'[\uD83C-\uDBFF][\uDC00-\uDFFF]'), ' ');
    text = text.replaceAll(RegExp(r'[\u2600-\u27BF\uFE0F\u200D•▪►◆◇✓✔✕✖⚠🚨🆘❤️💚💊🩹🔥🧊🧘📞📲🛡️⚡✨🤖📋🎙️🔊🔇]'), ' ');
    text = text.replaceAll(RegExp(r'(?:=\)\)+|:-\)|:\)|:D|=D|\^\^)'), ' ');

    // 3. Chuyển danh sách đánh số đầu dòng thành "Bước X:" cho tự nhiên như điều phối viên y tế
    text = text.replaceAllMapped(
      RegExp(r'(^|\n)\s*([1-9])\.\s+'),
      (m) => '${m.group(1)}Bước ${m.group(2)}: ',
    );
    text = text.replaceAll(RegExp(r'(^|\n)\s*[-–—]\s+'), '\n');

    // 4. Mở rộng thuật ngữ y khoa & cấp cứu sang phát âm tiếng Việt chuẩn chuyên môn
    final replacements = <MapEntry<RegExp, String>>[
      MapEntry(RegExp(r'\bBE-?FAST\b', caseSensitive: false), 'quy tắc nhận diện đột quỵ BE-FAST'),
      MapEntry(RegExp(r'\bF\.A\.S\.T\.?\b', caseSensitive: false), 'quy tắc nhận diện đột quỵ FAST'),
      MapEntry(RegExp(r'\bCPR\b', caseSensitive: false), 'ép tim ngoài lồng ngực Xi-Pi-A'),
      MapEntry(RegExp(r'\bAED\b', caseSensitive: false), 'máy khử rung tim tự động A-E-Đê'),
      MapEntry(RegExp(r'\bSpO[2₂]\b', caseSensitive: false), 'nồng độ ô-xy máu ét-pê-ô-hai'),
      MapEntry(RegExp(r'\bBPM\b', caseSensitive: false), 'nhịp mỗi phút'),
      MapEntry(RegExp(r'\bHRV\b', caseSensitive: false), 'biến thiên nhịp tim'),
      MapEntry(RegExp(r'\bSBAR\b', caseSensitive: false), 'phiếu bàn giao y tế ét-ba'),
      MapEntry(RegExp(r'\bNSAIDs?\b', caseSensitive: false), 'thuốc kháng viêm không steroid'),
      MapEntry(RegExp(r'\bPHTLS\b', caseSensitive: false), 'chuẩn cấp cứu chấn thương ngoại viện'),
      MapEntry(RegExp(r'\bAHA\b'), 'Hiệp hội Tim mạch Hoa Kỳ'),
      MapEntry(RegExp(r'\bRICE\b'), 'nghỉ ngơi, chườm lạnh, băng ép và kê cao chi'),
      MapEntry(RegExp(r'\bDrugShield\b', caseSensitive: false), 'lá chắn an toàn thuốc DrugShield'),
      MapEntry(RegExp(r'\b4-7-8\b'), 'bốn, bảy, tám'),
      MapEntry(RegExp(r'\b5-4-3-2-1\b'), 'năm, bốn, ba, hai, một'),
      MapEntry(RegExp(r'\b30:2\b'), 'ba mươi nhịp ép tim, hai hơi thổi ngạt'),
      MapEntry(RegExp(r'\b100\s*[-–]\s*120\b'), 'một trăm đến một trăm hai mươi'),
      MapEntry(RegExp(r'\b115\b'), 'một một năm'),
      MapEntry(RegExp(r'\b113\b'), 'một một ba'),
      MapEntry(RegExp(r'\b114\b'), 'một một bốn'),
      MapEntry(RegExp(r'(\d+)\s*°\s*C\b', caseSensitive: false), r'$1 độ Xê'),
      MapEntry(RegExp(r'(\d+)\s*mmHg\b', caseSensitive: false), r'$1 mi-li-mét thủy ngân'),
      MapEntry(RegExp(r'(\d+)\s*mg\b', caseSensitive: false), r'$1 mi-li-gam'),
      MapEntry(RegExp(r'(\d+)\s*ml\b', caseSensitive: false), r'$1 mi-li-lít'),
      MapEntry(RegExp(r'(\d+)\s*cm\b', caseSensitive: false), r'$1 xen-ti-mét'),
      MapEntry(RegExp(r'(\d+)\s*km/h\b', caseSensitive: false), r'$1 ki-lô-mét trên giờ'),
      MapEntry(RegExp(r'(\d+)\s*%'), r'$1 phần trăm'),
      // Nhóm 47: Chuẩn hóa tên tính năng SafeSolo giúp giọng đọc Việt phát âm tròn vành rõ chữ
      MapEntry(RegExp(r'\bSafeFeed\b', caseSensitive: false), 'Sếp Phít'),
      MapEntry(RegExp(r'\bSafeCall\b', caseSensitive: false), 'Sếp Côn'),
      MapEntry(RegExp(r'\bSafeID\b', caseSensitive: false), 'Sếp Ai Đi'),
      MapEntry(RegExp(r'\bSafeSolo\b', caseSensitive: false), 'Sếp Sô Lô'),
      MapEntry(RegExp(r'\bNight\s*Shield\b', caseSensitive: false), 'Khiên Đêm'),
      MapEntry(RegExp(r'\bBreak-?Glass\b', caseSensitive: false), 'Két Sinh Tử'),
      MapEntry(RegExp(r'\bDuress\s*PIN\b', caseSensitive: false), 'mã pin khẩn bí mật'),
      MapEntry(RegExp(r'\bPhoneMotionGuard\b', caseSensitive: false), 'bộ lọc chống báo ngã giả năm tầng'),
    ];

    for (final entry in replacements) {
      text = text.replaceAllMapped(entry.key, (match) {
        if (entry.value.contains(r'$1') && match.groupCount >= 1) {
          return entry.value.replaceAll(r'$1', match.group(1) ?? '');
        }
        return entry.value;
      });
    }

    // 5. Chuẩn hóa dấu câu & khoảng trắng để ngắt nghỉ tự nhiên
    text = text.replaceAll(RegExp(r'\n+'), '. ');
    text = text.replaceAll(RegExp(r'\s*[·•|]\s*'), ', ');
    text = text.replaceAll(RegExp(r'\.\s*\.+'), '. ');
    text = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    return text;
  }

  /// Xây dựng chuỗi đoạn đọc y khoa có thứ tự ưu tiên sinh tồn (Cảnh báo đỏ -> Dị ứng -> Nội dung -> Chống chỉ định).
  List<String> buildStructuredSpeechChunks(
    SoloCareMessage message, {
    SoloCareVoiceProfile? profile,
  }) {
    final resolvedProfile = profile ?? inferVoiceProfile(message);
    final sections = <String>[];

    if (resolvedProfile == SoloCareVoiceProfile.stealthSafety) {
      sections.add('Chế độ đọc kín an ninh. Khuyến cáo giảm âm lượng hoặc dùng tai nghe.');
    }

    if (message.triageLevel == 'RED_CALL_115_NOW' || message.suggest115) {
      final title = normalizeMedicalVietnameseForSpeech(message.triageTitle);
      sections.add(
        title.isNotEmpty
            ? 'Cảnh báo khẩn cấp mức đỏ. $title. Hãy gọi ngay cấp cứu một một năm.'
            : 'Cảnh báo khẩn cấp mức đỏ. Hãy gọi ngay cấp cứu một một năm.',
      );
    }

    if (message.allergyWarning.trim().isNotEmpty) {
      sections.add(
        'Cảnh báo an toàn thuốc và dị ứng: ${normalizeMedicalVietnameseForSpeech(message.allergyWarning)}',
      );
    }

    final mainBody = message.spokenScript.trim().isNotEmpty
        ? normalizeMedicalVietnameseForSpeech(message.spokenScript)
        : normalizeMedicalVietnameseForSpeech(message.content);
    if (mainBody.isNotEmpty) {
      sections.add(mainBody);
    }

    if (message.contraindications.isNotEmpty) {
      final joinedDonts = message.contraindications
          .map(normalizeMedicalVietnameseForSpeech)
          .where((s) => s.isNotEmpty)
          .join('. ');
      if (joinedDonts.isNotEmpty) {
        sections.add('Lưu ý chống chỉ định, tuyệt đối không làm: $joinedDonts.');
      }
    }

    final chunks = <String>[];
    for (final sec in sections) {
      chunks.addAll(_splitIntoReadableChunks(sec, maxLen: 230));
    }
    return chunks.where((c) => c.trim().isNotEmpty).toList();
  }

  static List<String> _splitIntoReadableChunks(String text, {int maxLen = 230}) {
    final clean = text.trim();
    if (clean.isEmpty) return const [];
    if (clean.length <= maxLen) return [clean];

    final sentences = clean.split(RegExp(r'(?<=[.!?])\s+'));
    final chunks = <String>[];
    final buf = StringBuffer();

    for (final rawS in sentences) {
      final s = rawS.trim();
      if (s.isEmpty) continue;
      if (buf.isNotEmpty && buf.length + s.length + 1 > maxLen) {
        chunks.add(buf.toString().trim());
        buf.clear();
      }
      if (s.length > maxLen) {
        final words = s.split(' ');
        final wordBuf = StringBuffer();
        for (final w in words) {
          if (wordBuf.isNotEmpty && wordBuf.length + w.length + 1 > maxLen) {
            chunks.add(wordBuf.toString().trim());
            wordBuf.clear();
          }
          if (wordBuf.isNotEmpty) wordBuf.write(' ');
          wordBuf.write(w);
        }
        if (wordBuf.isNotEmpty) chunks.add(wordBuf.toString().trim());
      } else {
        if (buf.isNotEmpty) buf.write(' ');
        buf.write(s);
      }
    }
    if (buf.isNotEmpty) chunks.add(buf.toString().trim());
    return chunks;
  }

  /// Đọc một tin nhắn SoloCare AI bằng hồ sơ giọng đọc ngữ cảnh chuyên môn.
  Future<bool> speakMessage(
    SoloCareMessage message, {
    required String messageKey,
    String language = 'vi-VN',
    SoloCareVoiceProfile? profileOverride,
  }) async {
    ensureBound();
    if (_isSpeaking && _speakingMessageKey == messageKey) {
      await stop();
      return false;
    }

    final profile = profileOverride ?? inferVoiceProfile(message);
    final chunks = buildStructuredSpeechChunks(message, profile: profile);
    if (chunks.isEmpty) return false;

    _activeProfile = profile;
    _speakingMessageKey = messageKey;
    _activeChunks = chunks;
    _currentChunkIndex = 0;
    _totalChunks = chunks.length;
    _isSpeaking = true;
    notifyListeners();

    final effectiveRate = (profile.baseSpeechRate * _speedMultiplier).clamp(0.65, 1.35);
    final ok = await NativeAlarmBridge.instance.speakAiText(
      chunks.join(' '),
      language: language,
      speechRate: effectiveRate,
      pitch: profile.basePitch,
      pauseMs: profile.pauseMs,
      voiceName: _selectedVoiceName,
      usageType: profile.nativeUsageType,
      chunks: chunks,
    );

    if (!ok) {
      _isSpeaking = false;
      _speakingMessageKey = null;
      _activeChunks = const [];
      _totalChunks = 0;
      notifyListeners();
    }
    return ok;
  }

  /// Đọc nhanh khẩu lệnh lâm sàng (dùng cho Hero Tactical AI Co-Pilot, Hít thở 4-7-8, CPR Coach).
  Future<bool> speakClinicalCue(
    String rawText, {
    SoloCareVoiceProfile profile = SoloCareVoiceProfile.clinicalFirstAid,
    String keyTag = 'clinical_cue',
    String language = 'vi-VN',
  }) async {
    ensureBound();
    final normalized = normalizeMedicalVietnameseForSpeech(rawText);
    if (normalized.isEmpty) return false;
    final chunks = _splitIntoReadableChunks(normalized, maxLen: 220);

    _activeProfile = profile;
    _speakingMessageKey = keyTag;
    _activeChunks = chunks;
    _currentChunkIndex = 0;
    _totalChunks = chunks.length;
    _isSpeaking = true;
    notifyListeners();

    final effectiveRate = (profile.baseSpeechRate * _speedMultiplier).clamp(0.65, 1.35);
    final ok = await NativeAlarmBridge.instance.speakAiText(
      normalized,
      language: language,
      speechRate: effectiveRate,
      pitch: profile.basePitch,
      pauseMs: profile.pauseMs,
      voiceName: _selectedVoiceName,
      usageType: profile.nativeUsageType,
      chunks: chunks,
    );
    if (!ok) {
      _isSpeaking = false;
      _speakingMessageKey = null;
      _activeChunks = const [];
      _totalChunks = 0;
      notifyListeners();
    }
    return ok;
  }

  Future<void> stop() async {
    _isSpeaking = false;
    _speakingMessageKey = null;
    _currentChunkIndex = 0;
    _totalChunks = 0;
    _activeChunks = const [];
    notifyListeners();
    await NativeAlarmBridge.instance.stopAiSpeech();
  }

  @visibleForTesting
  void simulateNativeTtsEventForTest(Map<String, dynamic> event) {
    _handleNativeTtsEvent(event);
  }
}
