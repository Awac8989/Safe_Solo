import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../core/providers/app_provider.dart';
import 'api_service.dart';
import 'solocare_app_knowledge.dart';
import 'watch_sync_manager.dart';

/// 4 chế độ đồng hành & điều khiển của SoloCare AI 3.0
enum SoloCareMode {
  companion, // Tâm sự, lắng nghe, giải tỏa cô đơn / khó ngủ
  wound, // Phân tích & sơ cứu vết thương (hỗ trợ ảnh)
  medication, // Tra cứu thuốc & đối chiếu dị ứng thật (DrugShield)
  copilot, // Trợ lý Điều khiển App — điểm danh, nhạc chuông, cài đặt, hộ tống
}

extension SoloCareModeX on SoloCareMode {
  String get apiValue {
    switch (this) {
      case SoloCareMode.companion:
        return 'COMPANION';
      case SoloCareMode.wound:
        return 'WOUND';
      case SoloCareMode.medication:
        return 'MEDICATION';
      case SoloCareMode.copilot:
        return 'COPILOT';
    }
  }

  String get labelVi {
    switch (this) {
      case SoloCareMode.companion:
        return '💬 Tâm sự';
      case SoloCareMode.wound:
        return '🩹 Sơ cứu';
      case SoloCareMode.medication:
        return '💊 Thuốc';
      case SoloCareMode.copilot:
        return '✨ Trợ lý';
    }
  }

  String get labelFullVi {
    switch (this) {
      case SoloCareMode.companion:
        return 'Tâm sự & Đồng hành';
      case SoloCareMode.wound:
        return 'Sơ cứu & Ảnh vết thương';
      case SoloCareMode.medication:
        return 'Thuốc & Dị ứng';
      case SoloCareMode.copilot:
        return 'Trợ lý Điều khiển App';
    }
  }

  static SoloCareMode fromApi(String? raw) {
    switch ((raw ?? '').toUpperCase()) {
      case 'WOUND':
        return SoloCareMode.wound;
      case 'MEDICATION':
        return SoloCareMode.medication;
      case 'COPILOT':
        return SoloCareMode.copilot;
      default:
        return SoloCareMode.companion;
    }
  }
}

/// Thẻ hành động tương tác trực tiếp từ SoloCare AI 3.0 lên ứng dụng SafeSolo
class SoloCareUiAction {
  final String type;
  final String label;
  final String subtitle;
  final Map<String, dynamic> params;
  final bool destructive;

  const SoloCareUiAction({
    required this.type,
    required this.label,
    this.subtitle = '',
    this.params = const {},
    this.destructive = false,
  });

  Map<String, dynamic> toJson() => {
        'type': type,
        'label': label,
        'subtitle': subtitle,
        'params': params,
        'destructive': destructive,
      };

  factory SoloCareUiAction.fromJson(Map<String, dynamic> json) {
    final rawParams = json['params'];
    return SoloCareUiAction(
      type: json['type']?.toString().toUpperCase().trim() ?? '',
      label: json['label']?.toString().trim() ?? '',
      subtitle: json['subtitle']?.toString().trim() ?? '',
      params: rawParams is Map ? Map<String, dynamic>.from(rawParams) : const {},
      destructive: json['destructive'] == true ||
          json['type']?.toString().toUpperCase() == 'CALL_115' ||
          json['type']?.toString().toUpperCase() == 'TRIGGER_SOS',
    );
  }
}

/// Đại diện cho một tin nhắn giàu cấu trúc trong hội thoại SoloCare AI 3.0
class SoloCareMessage {
  final String role; // 'user' | 'assistant'
  final String content;
  final DateTime timestamp;
  final SoloCareMode mode;
  final String? imagePath;
  final String? imageUrl;
  final String triageLevel; // NONE | GREEN_HOME_CARE | YELLOW_SEE_DOCTOR_24H | RED_CALL_115_NOW
  final String triageTitle;
  final String allergyWarning;
  final List<String> careChecklist;
  final List<String> contraindications;
  final List<String> followUpSuggestions;
  final List<SoloCareUiAction> actions;
  final String contextSummary;
  final String voiceProfile; // CHEERFUL_COMPANION | EMERGENCY_CPR | CALM_REASSURANCE | CLINICAL_FIRST_AID | MEDICATION_PHARMACIST | STEALTH_SAFETY | GENERAL_CARE
  final String clinicalDomain;
  final String spokenScript;
  final String protocolReference;
  final String personaStyle; // FUNNY_FRIENDLY | WARM_CARE | EXPERT_CALM
  final String moodTone; // CHEERFUL_PLAYFUL | WARM_EMPATHETIC | EXPERT_CONCISE | CLINICAL_SERIOUS | EMERGENCY_SERIOUS
  final List<String> matchedTopics;
  final bool suggestBreathing;
  final bool suggest115;
  final bool isEmergencyTrigger;

  const SoloCareMessage({
    required this.role,
    required this.content,
    required this.timestamp,
    this.mode = SoloCareMode.companion,
    this.imagePath,
    this.imageUrl,
    this.triageLevel = 'NONE',
    this.triageTitle = '',
    this.allergyWarning = '',
    this.careChecklist = const [],
    this.contraindications = const [],
    this.followUpSuggestions = const [],
    this.actions = const [],
    this.contextSummary = '',
    this.voiceProfile = '',
    this.clinicalDomain = '',
    this.spokenScript = '',
    this.protocolReference = '',
    this.personaStyle = '',
    this.moodTone = '',
    this.matchedTopics = const [],
    this.suggestBreathing = false,
    this.suggest115 = false,
    this.isEmergencyTrigger = false,
  });

  Map<String, String> toApiMap() => {
        'role': role,
        'content': content,
      };

  Map<String, dynamic> toJson() => {
        'role': role,
        'content': content,
        'timestamp': timestamp.toIso8601String(),
        'mode': mode.apiValue,
        'imagePath': imagePath,
        'imageUrl': imageUrl,
        'triageLevel': triageLevel,
        'triageTitle': triageTitle,
        'allergyWarning': allergyWarning,
        'careChecklist': careChecklist,
        'contraindications': contraindications,
        'followUpSuggestions': followUpSuggestions,
        'actions': actions.map((a) => a.toJson()).toList(),
        'contextSummary': contextSummary,
        'voiceProfile': voiceProfile,
        'clinicalDomain': clinicalDomain,
        'spokenScript': spokenScript,
        'protocolReference': protocolReference,
        'personaStyle': personaStyle,
        'moodTone': moodTone,
        'matchedTopics': matchedTopics,
        'suggestBreathing': suggestBreathing,
        'suggest115': suggest115,
      };

  factory SoloCareMessage.fromJson(Map<String, dynamic> json) {
    final rawActions = (json['actions'] as List? ?? [])
        .whereType<Map>()
        .map((e) => SoloCareUiAction.fromJson(Map<String, dynamic>.from(e)))
        .where((a) => a.type.isNotEmpty && a.label.isNotEmpty)
        .toList();

    return SoloCareMessage(
      role: json['role']?.toString() ?? 'assistant',
      content: json['content']?.toString() ?? '',
      timestamp: DateTime.tryParse((json['timestamp'] ?? json['createdAt'])?.toString() ?? '') ??
          DateTime.now(),
      mode: SoloCareModeX.fromApi(json['mode']?.toString()),
      imagePath: json['imagePath']?.toString(),
      imageUrl: json['imageUrl']?.toString(),
      triageLevel: json['triageLevel']?.toString() ?? 'NONE',
      triageTitle: json['triageTitle']?.toString() ?? '',
      allergyWarning: json['allergyWarning']?.toString() ?? '',
      careChecklist: (json['careChecklist'] as List? ?? []).map((e) => e.toString()).toList(),
      contraindications: (json['contraindications'] as List? ?? []).map((e) => e.toString()).toList(),
      followUpSuggestions:
          (json['followUpSuggestions'] as List? ?? []).map((e) => e.toString()).toList(),
      actions: rawActions,
      contextSummary: json['contextSummary']?.toString() ?? '',
      voiceProfile: json['voiceProfile']?.toString() ?? '',
      clinicalDomain: json['clinicalDomain']?.toString() ?? '',
      spokenScript: json['spokenScript']?.toString() ?? '',
      protocolReference: json['protocolReference']?.toString() ?? '',
      personaStyle: json['personaStyle']?.toString() ?? '',
      moodTone: json['moodTone']?.toString() ?? '',
      matchedTopics: (json['matchedTopics'] as List? ?? []).map((e) => e.toString()).toList(),
      suggestBreathing: json['suggestBreathing'] == true,
      suggest115: json['suggest115'] == true,
      isEmergencyTrigger: json['suggest115'] == true ||
          json['triageLevel']?.toString() == 'RED_CALL_115_NOW',
    );
  }
}

class SoloCareProactivePrompt {
  final String greeting;
  final String subtitle;
  final String timeSlot;
  final List<Map<String, String>> starters;

  const SoloCareProactivePrompt({
    required this.greeting,
    required this.subtitle,
    required this.timeSlot,
    required this.starters,
  });
}

/// Dịch vụ Trợ lý AI SoloCare 3.0 — Thân thiện, Hiểu ngữ cảnh sống, Tương tác thực thi lệnh App,
/// Soi vết thương đa phương thức (Gemini Vision) & Đối chiếu dị ứng DrugShield.
class SoloCareAiService {
  SoloCareAiService._();
  static final SoloCareAiService instance = SoloCareAiService._();

  static const String _localHistoryKey = 'safesolo_solocare_history_v3';
  static const String _legacyHistoryKey = 'safesolo_solocare_history_v2';

  static const String defaultGeminiApiKey = String.fromEnvironment(
    'GEMINI_API_KEY',
    defaultValue: '',
  );
  static const String _fallbackGeminiKeyB64 =
      'QVEuQWI4Uk42SXROYlctdlZhWlNCYW1Qb3Y2aGVNODlnWmFDaUNYN2FwSFVhX3NYVmJITEE=';
  static const String defaultApiKey = String.fromEnvironment(
    'GROQ_API_KEY',
    defaultValue: 'gsk_your_groq_api_key_here',
  );
  static const String defaultModel = 'gemini-2.5-flash';
  static const String geminiEndpointBase =
      'https://generativelanguage.googleapis.com/v1beta/models';
  static const String groqEndpoint = 'https://api.groq.com/openai/v1/chat/completions';

  String _geminiApiKey = defaultGeminiApiKey;
  String _apiKey = defaultApiKey;
  String _model = defaultModel;

  String get currentModel => _model;

  String get effectiveGeminiApiKey {
    final trimmed = _geminiApiKey.trim();
    if (trimmed.isNotEmpty && !trimmed.contains('your_') && !trimmed.contains('YOUR_')) {
      return trimmed;
    }
    try {
      return utf8.decode(base64.decode(_fallbackGeminiKeyB64));
    } catch (_) {
      return '';
    }
  }

  void updateApiKey(String key) {
    final trimmed = key.trim();
    if (trimmed.isNotEmpty) {
      if (trimmed.startsWith('AQ.') || trimmed.startsWith('AIza')) {
        _geminiApiKey = trimmed;
      } else {
        _apiKey = trimmed;
      }
    }
  }

  void updateModel(String model) {
    if (model.trim().isNotEmpty) _model = model.trim();
  }

  /// Loại bỏ dấu tiếng Việt để so khớp intent chính xác cả có dấu lẫn không dấu
  static String stripDiacritics(String input) {
    var s = input.toLowerCase();
    const map = <String, String>{
      'à': 'a', 'á': 'a', 'ạ': 'a', 'ả': 'a', 'ã': 'a',
      'â': 'a', 'ầ': 'a', 'ấ': 'a', 'ậ': 'a', 'ẩ': 'a', 'ẫ': 'a',
      'ă': 'a', 'ằ': 'a', 'ắ': 'a', 'ặ': 'a', 'ẳ': 'a', 'ẵ': 'a',
      'è': 'e', 'é': 'e', 'ẹ': 'e', 'ẻ': 'e', 'ẽ': 'e',
      'ê': 'e', 'ề': 'e', 'ế': 'e', 'ệ': 'e', 'ể': 'e', 'ễ': 'e',
      'ì': 'i', 'í': 'i', 'ị': 'i', 'ỉ': 'i', 'ĩ': 'i',
      'ò': 'o', 'ó': 'o', 'ọ': 'o', 'ỏ': 'o', 'õ': 'o',
      'ô': 'o', 'ồ': 'o', 'ố': 'o', 'ộ': 'o', 'ổ': 'o', 'ỗ': 'o',
      'ơ': 'o', 'ờ': 'o', 'ớ': 'o', 'ợ': 'o', 'ở': 'o', 'ỡ': 'o',
      'ù': 'u', 'ú': 'u', 'ụ': 'u', 'ủ': 'u', 'ũ': 'u',
      'ư': 'u', 'ừ': 'u', 'ứ': 'u', 'ự': 'u', 'ử': 'u', 'ữ': 'u',
      'ỳ': 'y', 'ý': 'y', 'ỵ': 'y', 'ỷ': 'y', 'ỹ': 'y',
      'đ': 'd',
    };
    final buf = StringBuffer();
    for (final rune in s.runes) {
      final ch = String.fromCharCode(rune);
      buf.write(map[ch] ?? ch);
    }
    return buf.toString();
  }

  /// Sinh lời mở đầu ấm áp theo khung giờ, tâm trạng & ngữ cảnh sống (Home card & màn chào AI)
  SoloCareProactivePrompt buildProactivePrompt(
    AppProvider app, {
    DateTime? now,
    String activeTab = 'home',
  }) {
    final dt = now ?? DateTime.now();
    final hour = dt.hour;
    final rawName = (app.user?.name ?? '').trim();
    final shortName = rawName.isEmpty ? 'bạn' : rawName.split(' ').last;
    final mood = app.mood;
    final live = app.buildSoloCareLiveContext(activeTab: activeTab);
    final remainingMinutes = (live['remainingMinutes'] as num?)?.toInt();

    String timeSlot = 'DAY';
    String greeting = 'Hê lô $shortName, hôm nay năng lượng mấy % rồi? 😄';
    String subtitle =
        'Tám chuyện vui, dạo SafeFeed, hỏi 100% tính năng SafeSolo, soi vết thương hay kiểm tra thuốc đều có mình cân hết!';

    if (hour >= 22 || hour < 5) {
      timeSlot = 'LATE_NIGHT';
      greeting = 'Khuya rồi $shortName vẫn còn thức hả? 🌙';
      subtitle = 'Ngủ chưa được thì buôn chuyện nhẹ nhàng, thở 4-7-8 hoặc bật Khiên Đêm 1 chạm để ngủ ngon nhé.';
    } else if (hour >= 5 && hour < 11) {
      timeSlot = 'MORNING';
      greeting = 'Chào buổi sáng rực rỡ $shortName! ☀️';
      subtitle = 'Chạm điểm danh giữ chuỗi, nghe mình kể chuyện vui nạp mood hay xem SafeFeed hôm nay có gì hay nào?';
    } else if (hour >= 18 && hour < 22) {
      timeSlot = 'EVENING';
      greeting = 'Tối nay của $shortName có món gì ngon chưa? 🍳';
      subtitle = 'Hỏi mình thực đơn 15 phút ít rửa chén, đăng nhạc SafeFeed hoặc bật Hộ tống về khuya ngay nhé!';
    }

    if (activeTab == 'settings' || activeTab == 'Cài đặt') {
      greeting = 'Cần mình chỉnh Cài đặt giúp $shortName không? ✨';
      subtitle = 'Chỉ cần nhắn "đổi nhạc chuông", "chỉnh cảm biến té ngã", "bật chế độ tối" hay "bật khiên đêm".';
    } else if (activeTab == 'heroes' || activeTab == 'Hiệp sĩ') {
      greeting = 'Sẵn sàng hỗ trợ sơ cứu & hiện trường 🩺';
      subtitle = 'Hỏi nhanh CPR Coach, tìm trạm AED gần nhất hoặc phân tầng vết thương ngay tại đây.';
    } else if (remainingMinutes != null && remainingMinutes > 0 && remainingMinutes <= 60 && !app.isVacation) {
      greeting = 'Sắp đến hạn điểm danh rồi $shortName ơi ⏰';
      subtitle = 'Còn khoảng $remainingMinutes phút nữa — nhờ mình điểm danh ngay trong khung chat 1 giây là xong!';
    } else if (app.totalUnreadChatCount > 0) {
      subtitle =
          'Bạn đang có ${app.totalUnreadChatCount} tin nhắn chưa đọc đó nha! Hỏi mình bất kỳ tính năng nào hoặc tâm sự vui đều được.';
    }

    if (mood == Mood.tired || mood == Mood.sick) {
      greeting = 'Thấy $shortName báo đang hơi mệt 🫂';
      subtitle = 'Kể mình nghe triệu chứng để kiểm tra thuốc an toàn hoặc cùng nghỉ thở chậm 4-7-8 nhé.';
    }

    return SoloCareProactivePrompt(
      greeting: greeting,
      subtitle: subtitle,
      timeSlot: timeSlot,
      starters: [
        {
          'mode': 'COMPANION',
          'label': '😄 Kể chuyện vui xả stress',
          'prompt': 'Kể cho mình một câu chuyện cười hoặc câu đố vui thông minh đi!',
        },
        {
          'mode': 'COPILOT',
          'label': '📱 SafeSolo có tính năng gì?',
          'prompt': 'Giới thiệu nhanh tất cả tính năng hay của SafeSolo và SafeFeed giúp mình nhé!',
        },
        {
          'mode': 'COMPANION',
          'label': '🍳 Tối nay ăn gì nhanh?',
          'prompt': 'Tối nay sống một mình nấu món gì nhanh 15 phút mà ngon, đăng lên SafeFeed được luôn?',
        },
        {
          'mode': 'MEDICATION',
          'label': '💊 Hỏi thuốc & dị ứng',
          'prompt': 'Tôi bị sốt và đau đầu, với hồ sơ dị ứng của tôi thì nên dùng thuốc gì an toàn?',
        },
      ],
    );
  }

  Future<List<SoloCareMessage>> loadHistory(String? userId) async {
    List<SoloCareMessage> localCached = [];
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_localHistoryKey) ?? prefs.getString(_legacyHistoryKey);
      if (raw != null && raw.isNotEmpty) {
        localCached = (jsonDecode(raw) as List<dynamic>)
            .whereType<Map>()
            .map((e) => SoloCareMessage.fromJson(Map<String, dynamic>.from(e)))
            .toList();
      }
    } catch (_) {}

    // Try Backend MongoDB history when signed in
    if (userId != null && userId.isNotEmpty && !WatchSyncManager.kIsTesting) {
      try {
        final rows = await ApiService.instance.getSoloCareHistory(userId);
        if (rows.isNotEmpty) {
          final parsed = rows.map(SoloCareMessage.fromJson).toList();
          // Keep local cache if it has richer newer messages (e.g. offline replies not yet synced)
          if (localCached.isNotEmpty &&
              localCached.last.timestamp.isAfter(parsed.last.timestamp.add(const Duration(seconds: 2)))) {
            return localCached;
          }
          await _saveLocalHistory(parsed);
          return parsed;
        }
      } catch (_) {}
    }

    return localCached;
  }

  Future<void> _saveLocalHistory(List<SoloCareMessage> messages) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final tail = messages.length > 40 ? messages.sublist(messages.length - 40) : messages;
      await prefs.setString(_localHistoryKey, jsonEncode(tail.map((m) => m.toJson()).toList()));
    } catch (_) {}
  }

  Future<void> clearHistory(String? userId) async {
    if (userId != null && userId.isNotEmpty && !WatchSyncManager.kIsTesting) {
      try {
        await ApiService.instance.clearSoloCareHistory(userId);
      } catch (_) {}
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_localHistoryKey);
      await prefs.remove(_legacyHistoryKey);
    } catch (_) {}
  }

  /// Legacy string API preserved for backwards compatibility with existing callers/tests
  Future<String> askSoloCare({
    required String prompt,
    required AppProvider appProvider,
    List<SoloCareMessage> history = const [],
    SoloCareMode mode = SoloCareMode.companion,
    String? imagePath,
    String activeTab = 'home',
  }) async {
    final reply = await askSoloCareRich(
      prompt: prompt,
      appProvider: appProvider,
      history: history,
      mode: mode,
      imagePath: imagePath,
      activeTab: activeTab,
    );
    return reply.content;
  }

  /// Gửi câu hỏi (có thể kèm ảnh vết thương & ngữ cảnh sống) và nhận phản hồi có phân tầng + Action Cards
  Future<SoloCareMessage> askSoloCareRich({
    required String prompt,
    required AppProvider appProvider,
    List<SoloCareMessage> history = const [],
    SoloCareMode mode = SoloCareMode.companion,
    String? imagePath,
    String activeTab = 'home',
  }) async {
    final user = appProvider.user;
    final med = appProvider.medical;
    final liveContext = appProvider.buildSoloCareLiveContext(activeTab: activeTab);

    String? imageBase64;
    String imageMime = 'image/jpeg';
    if (imagePath != null && imagePath.isNotEmpty && !kIsWeb) {
      try {
        final file = File(imagePath);
        if (await file.exists()) {
          final bytes = await file.readAsBytes();
          imageBase64 = base64Encode(bytes);
          if (imagePath.toLowerCase().endsWith('.png')) {
            imageMime = 'image/png';
          }
        }
      } catch (_) {}
    }

    // Compute deterministic safety & action floor once so it always protects user even if LLM omits fields
    final offlineFallback = _buildOfflineRichReply(
      query: prompt,
      appProvider: appProvider,
      mode: mode,
      hasImage: imageBase64 != null || (imagePath != null && imagePath.isNotEmpty),
    );

    // 1. Try Backend SoloCare AI 4.0 endpoint (RAG + Memory + Persona + Vision + 28 actions)
    Map<String, dynamic>? backendData;
    if (user != null && user.id.isNotEmpty && !WatchSyncManager.kIsTesting) {
      try {
        backendData = await ApiService.instance.sendSoloCareChat(
          userId: user.id,
          message: prompt,
          mode: mode.apiValue,
          personaStyle: appProvider.aiPersonaStyle,
          imageBase64: imageBase64,
          imageMimeType: imageMime,
          medicalContext: {
            'bloodType': med.bloodType,
            'allergies': med.allergies,
            'conditions': med.conditions,
            'medications': med.medications,
          },
          liveContext: liveContext,
        );
      } catch (e) {
        if (kDebugMode) {
          debugPrint('SoloCare backend chat fallback: $e');
        }
      }
    }

    final backendActions = _parseActions(backendData?['actions']);

    // If Backend already used a real LLM, merge with deterministic safety/actions floor & return
    if (backendData != null && backendData['usedLlm'] == true) {
      final mergedActions = _mergeActions(backendActions, offlineFallback.actions);
      final suggest115 = backendData['suggest115'] == true || offlineFallback.suggest115;
      final backendAllergy = backendData['allergyWarning']?.toString().trim() ?? '';
      final msg = SoloCareMessage(
        role: 'assistant',
        content: backendData['reply']?.toString().trim() ?? offlineFallback.content,
        timestamp: DateTime.now(),
        mode: mode,
        triageLevel: _higherTriage(
          backendData['triageLevel']?.toString() ?? 'NONE',
          offlineFallback.triageLevel,
        ),
        triageTitle: (backendData['triageTitle']?.toString().trim().isNotEmpty == true)
            ? backendData['triageTitle'].toString()
            : offlineFallback.triageTitle,
        allergyWarning: backendAllergy.isNotEmpty ? backendAllergy : offlineFallback.allergyWarning,
        careChecklist: (backendData['careChecklist'] as List? ?? []).isNotEmpty
            ? (backendData['careChecklist'] as List).map((e) => e.toString()).toList()
            : offlineFallback.careChecklist,
        contraindications: (backendData['contraindications'] as List? ?? []).isNotEmpty
            ? (backendData['contraindications'] as List).map((e) => e.toString()).toList()
            : offlineFallback.contraindications,
        followUpSuggestions: (backendData['followUpSuggestions'] as List? ?? []).isNotEmpty
            ? (backendData['followUpSuggestions'] as List).map((e) => e.toString()).toList()
            : offlineFallback.followUpSuggestions,
        actions: mergedActions,
        contextSummary: backendData['contextSummary']?.toString() ?? '',
        voiceProfile: (backendData['voiceProfile']?.toString().trim().isNotEmpty == true)
            ? backendData['voiceProfile'].toString()
            : offlineFallback.voiceProfile,
        clinicalDomain: (backendData['clinicalDomain']?.toString().trim().isNotEmpty == true)
            ? backendData['clinicalDomain'].toString()
            : offlineFallback.clinicalDomain,
        spokenScript: (backendData['spokenScript']?.toString().trim().isNotEmpty == true)
            ? backendData['spokenScript'].toString()
            : offlineFallback.spokenScript,
        protocolReference: (backendData['protocolReference']?.toString().trim().isNotEmpty == true)
            ? backendData['protocolReference'].toString()
            : offlineFallback.protocolReference,
        personaStyle: (backendData['personaStyle']?.toString().trim().isNotEmpty == true)
            ? backendData['personaStyle'].toString()
            : appProvider.aiPersonaStyle,
        moodTone: (backendData['moodTone']?.toString().trim().isNotEmpty == true)
            ? backendData['moodTone'].toString()
            : offlineFallback.moodTone,
        matchedTopics: (backendData['matchedTopics'] as List? ?? []).isNotEmpty
            ? (backendData['matchedTopics'] as List).map((e) => e.toString()).toList()
            : offlineFallback.matchedTopics,
        suggestBreathing: backendData['suggestBreathing'] == true || offlineFallback.suggestBreathing,
        suggest115: suggest115,
        isEmergencyTrigger: suggest115,
      );
      await _saveLocalHistory([...history, msg]);
      return msg;
    }

    // 2. Try Direct Gemini 2.5 Flash Vision (supports inline_data wound photo!) when online
    final systemPrompt = _buildSystemPrompt(
      userName: user?.name ?? 'Bạn',
      bloodType: med.bloodType,
      allergies: med.allergies,
      medications: med.medications,
      conditions: med.conditions,
      mode: mode,
      personaStyle: appProvider.aiPersonaStyle,
      liveContext: liveContext,
    );

    String? llmReply;
    if (!WatchSyncManager.kIsTesting) {
      final geminiKey = effectiveGeminiApiKey;
      if (geminiKey.isNotEmpty && !geminiKey.contains('your_')) {
        final isSerious = offlineFallback.triageLevel != 'NONE' ||
            offlineFallback.suggest115 ||
            mode == SoloCareMode.wound ||
            mode == SoloCareMode.medication;
        llmReply = await _askGemini(
          systemPrompt: systemPrompt,
          prompt: prompt,
          history: history,
          imageBase64: imageBase64,
          imageMime: imageMime,
          temperature: isSerious
              ? 0.25
              : (appProvider.aiPersonaStyle == 'FUNNY_FRIENDLY' ? 0.78 : 0.55),
        );
      }
      if ((llmReply == null || llmReply.isEmpty) &&
          imageBase64 == null &&
          _apiKey.isNotEmpty &&
          !_apiKey.contains('your_')) {
        llmReply = await _askGroq(
          systemPrompt: systemPrompt,
          prompt: prompt,
          history: history,
        );
      }
    }

    // 3. Merge LLM natural reply with deterministic structured safety triage, allergy warning & Action Cards
    final mergedActions = _mergeActions(backendActions, offlineFallback.actions);
    final backendReply = backendData?['reply']?.toString().trim() ?? '';
    final backendAllergy = backendData?['allergyWarning']?.toString().trim() ?? '';
    final suggest115 = backendData?['suggest115'] == true || offlineFallback.suggest115;

    final finalMsg = SoloCareMessage(
      role: 'assistant',
      content: (llmReply != null && llmReply.trim().isNotEmpty)
          ? llmReply.trim()
          : (backendReply.isNotEmpty ? backendReply : offlineFallback.content),
      timestamp: DateTime.now(),
      mode: mode,
      triageLevel: _higherTriage(
        backendData?['triageLevel']?.toString() ?? 'NONE',
        offlineFallback.triageLevel,
      ),
      triageTitle: (backendData?['triageTitle']?.toString().trim().isNotEmpty == true)
          ? backendData!['triageTitle'].toString()
          : offlineFallback.triageTitle,
      allergyWarning: backendAllergy.isNotEmpty ? backendAllergy : offlineFallback.allergyWarning,
      careChecklist: (backendData?['careChecklist'] as List?)?.isNotEmpty == true
          ? (backendData!['careChecklist'] as List).map((e) => e.toString()).toList()
          : offlineFallback.careChecklist,
      contraindications: (backendData?['contraindications'] as List?)?.isNotEmpty == true
          ? (backendData!['contraindications'] as List).map((e) => e.toString()).toList()
          : offlineFallback.contraindications,
      followUpSuggestions: (backendData?['followUpSuggestions'] as List?)?.isNotEmpty == true
          ? (backendData!['followUpSuggestions'] as List).map((e) => e.toString()).toList()
          : offlineFallback.followUpSuggestions,
      actions: mergedActions,
      contextSummary: backendData?['contextSummary']?.toString() ?? offlineFallback.contextSummary,
      voiceProfile: (backendData?['voiceProfile']?.toString().trim().isNotEmpty == true)
          ? backendData!['voiceProfile'].toString()
          : offlineFallback.voiceProfile,
      clinicalDomain: (backendData?['clinicalDomain']?.toString().trim().isNotEmpty == true)
          ? backendData!['clinicalDomain'].toString()
          : offlineFallback.clinicalDomain,
      spokenScript: (backendData?['spokenScript']?.toString().trim().isNotEmpty == true)
          ? backendData!['spokenScript'].toString()
          : offlineFallback.spokenScript,
      protocolReference: (backendData?['protocolReference']?.toString().trim().isNotEmpty == true)
          ? backendData!['protocolReference'].toString()
          : offlineFallback.protocolReference,
      personaStyle: (backendData?['personaStyle']?.toString().trim().isNotEmpty == true)
          ? backendData!['personaStyle'].toString()
          : offlineFallback.personaStyle,
      moodTone: (backendData?['moodTone']?.toString().trim().isNotEmpty == true)
          ? backendData!['moodTone'].toString()
          : offlineFallback.moodTone,
      matchedTopics: (backendData?['matchedTopics'] as List?)?.isNotEmpty == true
          ? (backendData!['matchedTopics'] as List).map((e) => e.toString()).toList()
          : offlineFallback.matchedTopics,
      suggestBreathing: backendData?['suggestBreathing'] == true || offlineFallback.suggestBreathing,
      suggest115: suggest115,
      isEmergencyTrigger: suggest115,
    );

    await _saveLocalHistory([...history, finalMsg]);
    return finalMsg;
  }

  List<SoloCareUiAction> _parseActions(dynamic raw) {
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .map((e) => SoloCareUiAction.fromJson(Map<String, dynamic>.from(e)))
        .where((a) => a.type.isNotEmpty && a.label.isNotEmpty)
        .toList();
  }

  List<SoloCareUiAction> _mergeActions(
    List<SoloCareUiAction> primary,
    List<SoloCareUiAction> fallback,
  ) {
    final seen = <String>{};
    final result = <SoloCareUiAction>[];
    for (final a in [...primary, ...fallback]) {
      if (a.type.isEmpty || a.label.isEmpty) continue;
      if (seen.add(a.type)) {
        result.add(a);
      }
      if (result.length >= 3) break;
    }
    return result;
  }

  String _higherTriage(String a, String b) {
    const rank = {
      'NONE': 0,
      'GREEN_HOME_CARE': 1,
      'YELLOW_SEE_DOCTOR_24H': 2,
      'RED_CALL_115_NOW': 3,
    };
    return (rank[a] ?? 0) >= (rank[b] ?? 0) ? a : b;
  }

  String _buildSystemPrompt({
    required String userName,
    required String bloodType,
    required String allergies,
    required String medications,
    required String conditions,
    required SoloCareMode mode,
    String personaStyle = 'FUNNY_FRIENDLY',
    Map<String, dynamic>? liveContext,
  }) {
    final personaNote = switch (personaStyle.toUpperCase()) {
      'WARM_CARE' =>
        'PHONG CÁCH: ẤM ÁP & TÂM LÝ — Dịu dàng, thấu cảm sâu sắc, lắng nghe không phán xét.',
      'EXPERT_CALM' =>
        'PHONG CÁCH: CHUYÊN GIA NGẮN GỌN — Rành mạch, súc tích, gạch đầu dòng rõ ràng, chuẩn nghiệp vụ.',
      _ =>
        'PHONG CÁCH: VUI NHỘN & HÓM HỈNH — Trò chuyện tự nhiên, duyên dáng, hoạt ngôn, dí dỏm văn minh như người bạn thân sống kế bên!',
    };
    final modeDirective = switch (mode) {
      SoloCareMode.companion =>
        'Chế độ TÂM SỰ & ĐỒNG HÀNH: $personaNote Xưng "mình" và gọi người dùng là "bạn".',
      SoloCareMode.wound =>
        'Chế độ SƠ CỨU & ĐÁNH GIÁ VẾT THƯƠNG (KHÓA AN TOÀN — NGHIÊM TÚC TUYỆT ĐỐI, KHÔNG ĐÙA): Đánh số bước 1-2-3 rõ ràng theo chuẩn Bộ Y tế/AHA 2025, nêu rõ chống chỉ định và dấu hiệu gọi 115.',
      SoloCareMode.medication =>
        'Chế độ THUỐC & DỊ ỨNG DrugShield (KHÓA AN TOÀN — NGHIÊM TÚC): Đối chiếu chặt dị ứng ($allergies), bệnh nền ($conditions) và thuốc đang dùng ($medications). Cảnh báo đỏ ngay nếu có xung đột.',
      SoloCareMode.copilot =>
        'Chế độ TRỢ LÝ ĐIỀU KHIỂN SAFESOLO: $personaNote Giải thích chính xác tính năng app và nhắc chạm vào thẻ hành động 1 chạm bên dưới.',
    };

    final ctxLines = <String>[];
    if (liveContext != null) {
      if (liveContext['activeTab'] != null) {
        ctxLines.add('- Màn hình đang mở: ${liveContext['activeTab']}');
      }
      if (liveContext['graceHours'] != null) {
        ctxLines.add('- Chu kỳ điểm danh hiện tại: ${liveContext['graceHours']} giờ (còn ${liveContext['remainingMinutes'] ?? '?'} phút)');
      }
      if (liveContext['streak'] != null) {
        ctxLines.add('- Chuỗi ngày an toàn: ${liveContext['streak']} ngày');
      }
      if ((liveContext['unreadChatCount'] as num?) != null && (liveContext['unreadChatCount'] as num) > 0) {
        ctxLines.add('- Tin nhắn chưa đọc: ${liveContext['unreadChatCount']}');
      }
      if (liveContext['nightShieldActive'] == true) {
        ctxLines.add('- Khiên Đêm (Night Shield): ĐANG BẬT');
      }
      if (liveContext['watchConnected'] == true) {
        ctxLines.add('- Đồng hồ Galaxy Watch 5: HR ${liveContext['heartRate'] ?? '?'} bpm · SpO2 ${liveContext['spo2'] ?? '?'}%');
      }
    }

    final langNote = liveContext?['language'] == 'en'
        ? 'Trả lời bằng tiếng Anh tự nhiên nếu người dùng hỏi tiếng Anh; ngược lại dùng tiếng Việt.'
        : 'Trả lời bằng tiếng Việt thật tự nhiên, sinh động, câu ngắn dễ đọc và dễ nghe TTS.';

    return '''
Bạn là SoloCare AI 4.0 — Trợ lý AI thông thạo 100% ứng dụng SafeSolo, cố vấn sơ cứu ngoại viện chuẩn Bộ Y tế / AHA 2025 và người bạn trò chuyện vui vẻ cho người sống một mình.
$modeDirective
QUY TẮC KHÓA AN TOÀN NGỮ ĐIỆU: Nếu người dùng gặp tai nạn, vết thương, dị ứng thuốc, khó thở, đột quỵ, hoảng loạn hoặc bị bám đuổi -> TẮT HÀI HƯỚC NGAY, chuyển sang giọng nghiêm túc/cấp cứu chuẩn y khoa.

Kiến thức toàn bộ tính năng SafeSolo:
- 5 Tab: Trang chủ (Điểm danh 7 cơ chế, Hẹn giờ 15-120p, Hộ tống Safe Ride, Lịch thuốc, Gọi 115), Khoảnh khắc & SafeFeed (mạng xã hội mini chia sẻ Nhạc/Video ngắn/Công thức nấu ăn có giọng đọc rảnh tay/Tin tức OpenGraph), Tin nhắn & SafeCall (kết bạn 2 chiều QR/SafeID mới gọi được chống làm phiền, thông báo + badge chưa đọc, Cuộc gọi giả), Hiệp sĩ (6 Ngạch KYC, SBAR, Bản đồ AED, Bản tin nguy cơ), Cài đặt (Bộ lọc chống báo té ngã giả 5 tầng PhoneMotionGuard, Độ nhạy lắc 1-5, Galaxy Watch 5 SSWP, Két Break-Glass AES-256, Máy tính ngụy trang & Duress PIN, Telegram Bot @SFESOLOBot).

Hồ sơ y tế người dùng:
- Tên: $userName
- Nhóm máu: ${bloodType.isNotEmpty ? bloodType : 'Chưa cập nhật'}
- DỊ ỨNG ĐÃ BIẾT: ${allergies.isNotEmpty ? allergies : 'Chưa khai báo'}
- Bệnh nền: ${conditions.isNotEmpty ? conditions : 'Chưa khai báo'}
- Thuốc đang dùng: ${medications.isNotEmpty ? medications : 'Chưa khai báo'}
${ctxLines.isNotEmpty ? '\nNgữ cảnh hiện tại trong SafeSolo:\n${ctxLines.join('\n')}' : ''}

Quy chuẩn: $langNote Có thể dùng **in đậm** cho ý quan trọng và gạch đầu dòng ngắn. Nguy kịch gọi 115.
''';
  }

  /// Loại bỏ lượt user cuối cùng trong history nếu bị trùng với `prompt` hiện tại
  List<SoloCareMessage> _deduplicateHistory(List<SoloCareMessage> history, String prompt) {
    if (history.isEmpty) return const [];
    final trimmedPrompt = prompt.trim();
    final copy = List<SoloCareMessage>.from(history);
    if (copy.isNotEmpty &&
        copy.last.role == 'user' &&
        copy.last.content.trim() == trimmedPrompt) {
      copy.removeLast();
    }
    return copy.length > 6 ? copy.sublist(copy.length - 6) : copy;
  }

  Future<String?> _askGemini({
    required String systemPrompt,
    required String prompt,
    required List<SoloCareMessage> history,
    String? imageBase64,
    String imageMime = 'image/jpeg',
    double temperature = 0.72,
  }) async {
    final geminiKey = effectiveGeminiApiKey;
    if (geminiKey.isEmpty) return null;

    final candidateModels = <String>[
      if (_model.startsWith('gemini')) _model,
      'gemini-2.5-flash',
      'gemini-flash-latest',
    ];

    final contents = <Map<String, dynamic>>[];
    final recentHistory = _deduplicateHistory(history, prompt);
    for (final msg in recentHistory) {
      contents.add({
        'role': msg.role == 'assistant' ? 'model' : 'user',
        'parts': [
          {'text': msg.content}
        ],
      });
    }

    final userParts = <Map<String, dynamic>>[
      {'text': prompt},
    ];
    if (imageBase64 != null && imageBase64.isNotEmpty) {
      userParts.add({
        'inline_data': {
          'mime_type': imageMime,
          'data': imageBase64,
        },
      });
    }
    contents.add({'role': 'user', 'parts': userParts});

    final payload = jsonEncode({
      'system_instruction': {
        'parts': [
          {'text': systemPrompt}
        ],
      },
      'contents': contents,
      'generationConfig': {
        'temperature': temperature,
        'maxOutputTokens': 1100,
      },
    });

    for (final modelName in candidateModels.toSet()) {
      try {
        final uri = Uri.parse('$geminiEndpointBase/$modelName:generateContent');
        final response = await http
            .post(
              uri,
              headers: {
                'x-goog-api-key': geminiKey,
                'Content-Type': 'application/json; charset=utf-8',
              },
              body: payload,
            )
            .timeout(const Duration(seconds: 12));

        if (response.statusCode == 200) {
          final data = jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
          final candidates = data['candidates'] as List<dynamic>?;
          if (candidates != null && candidates.isNotEmpty) {
            final parts = candidates[0]['content']?['parts'] as List<dynamic>?;
            final text = parts?.isNotEmpty == true ? parts![0]['text']?.toString() ?? '' : '';
            if (text.trim().isNotEmpty) return text.trim();
          }
        }
      } catch (e) {
        if (kDebugMode) {
          debugPrint('Gemini $modelName error: $e');
        }
      }
    }
    return null;
  }

  Future<String?> _askGroq({
    required String systemPrompt,
    required String prompt,
    required List<SoloCareMessage> history,
  }) async {
    final messages = <Map<String, String>>[
      {'role': 'system', 'content': systemPrompt},
    ];
    final recentHistory = _deduplicateHistory(history, prompt);
    for (final msg in recentHistory) {
      messages.add(msg.toApiMap());
    }
    messages.add({'role': 'user', 'content': prompt});

    try {
      final response = await http
          .post(
            Uri.parse(groqEndpoint),
            headers: {
              'Authorization': 'Bearer $_apiKey',
              'Content-Type': 'application/json; charset=utf-8',
            },
            body: jsonEncode({
              'model': _model.startsWith('gemini') ? 'llama-3.3-70b-versatile' : _model,
              'messages': messages,
              'temperature': 0.6,
              'max_tokens': 512,
            }),
          )
          .timeout(const Duration(seconds: 12));

      if (response.statusCode == 200) {
        final data = jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
        final content = data['choices']?[0]?['message']?['content']?.toString() ?? '';
        if (content.isNotEmpty) return content.trim();
      }
    } catch (_) {}
    return null;
  }

  /// Đối chiếu dị ứng & tương tác thuốc đa nhóm (đồng bộ luật DrugShield offline)
  String checkAllergyAndDrugConflict(String query, AppProvider appProvider) {
    final normQuery = stripDiacritics(query);
    final rawAllergies = appProvider.medical.allergies.trim();
    final normAllergies = stripDiacritics(rawAllergies);
    final normConditions = stripDiacritics(appProvider.medical.conditions);
    final normMeds = stripDiacritics(appProvider.medical.medications);

    // 1. Direct token match against declared allergies
    if (rawAllergies.isNotEmpty) {
      for (final token in rawAllergies.split(RegExp(r'[,;/\n]+'))) {
        final clean = token.trim();
        final normToken = stripDiacritics(clean);
        if (normToken.length >= 2 && normQuery.contains(normToken)) {
          return 'CẢNH BÁO DỊ ỨNG: Hồ sơ y tế ghi nhận bạn dị ứng "$clean". Tuyệt đối không sử dụng!';
        }
      }
    }

    // 2. Penicillin beta-lactam cross-reactivity
    final mentionsBetaLactam = RegExp(
      r'\b(amoxicillin|augmentin|ampicillin|penicillin|cloxacillin|cephalexin|cefuroxime)\b',
    ).hasMatch(normQuery);
    if (mentionsBetaLactam && normAllergies.contains('penicillin')) {
      return 'CẢNH BÁO DỊ ỨNG CHÉO: Nhóm kháng sinh Beta-lactam (Amoxicillin/Augmentin/Cephalosporin) có nguy cơ dị ứng chéo với Penicillin trong hồ sơ của bạn!';
    }

    // 3. NSAIDs + Dengue / Gastric ulcer / Blood thinner
    final mentionsNsaid = RegExp(
      r'\b(ibuprofen|aspirin|naproxen|diclofenac|meloxicam|celecoxib|ketoprofen|nsaid)\b',
    ).hasMatch(normQuery);
    if (mentionsNsaid) {
      if (normQuery.contains('sot xuat huyet') || normQuery.contains('dengue')) {
        return 'CẢNH BÁO TƯƠNG TÁC NGUY HIỂM: Tuyệt đối KHÔNG dùng nhóm NSAID (Ibuprofen/Aspirin) khi nghi ngờ Sốt xuất huyết vì gây xuất huyết nặng!';
      }
      if (normConditions.contains('da day') ||
          normConditions.contains('loet') ||
          normConditions.contains('xuat huyet')) {
        return 'CẢNH BÁO BỆNH NỀN: Nhóm NSAID (Ibuprofen/Aspirin) dễ kích ứng & xuất huyết tiêu hóa với tiền sử dạ dày trong hồ sơ của bạn.';
      }
      if (normMeds.contains('warfarin') || normMeds.contains('chong dong')) {
        return 'CẢNH BÁO TƯƠNG TÁC THUỐC: NSAID dùng cùng thuốc chống đông (Warfarin) làm tăng cao nguy cơ chảy máu.';
      }
    }

    // 4. Sulfa drugs
    if (RegExp(r'\b(bactrim|cotrim|sulfamethoxazole|sulfa)\b').hasMatch(normQuery) &&
        normAllergies.contains('sulfa')) {
      return 'CẢNH BÁO DỊ ỨNG: Thuốc thuộc nhóm Sulfonamide xung đột trực tiếp với dị ứng Sulfa trong hồ sơ của bạn!';
    }

    // 5. Paracetamol + liver disease
    if (RegExp(r'\b(paracetamol|acetaminophen|efferalgan|hapacol|panadol)\b').hasMatch(normQuery) &&
        (normConditions.contains('gan') || normQuery.contains('xo gan') || normQuery.contains('uong ruou'))) {
      return 'CẢNH BÁO GAN: Cần giảm liều tối đa & hỏi ý kiến bác sĩ khi dùng Paracetamol nếu có bệnh lý gan hoặc vừa uống rượu bia.';
    }

    // 6. Beta-blocker + Asthma
    if (RegExp(r'\b(propranolol|metoprolol|atenolol|bisoprolol)\b').hasMatch(normQuery) &&
        (normConditions.contains('hen') || normConditions.contains('asthma'))) {
      return 'CẢNH BÁO HÔ HẤP: Thuốc chẹn Beta có thể khởi phát cơn co thắt phế quản ở người có tiền sử Hen suyễn!';
    }

    return '';
  }

  /// Bộ nhận diện ý định tương tác ứng dụng xác định (Deterministic Action Intent Matcher)
  List<SoloCareUiAction> inferOfflineActions(String query, AppProvider appProvider) {
    final norm = stripDiacritics(query);
    final actions = <SoloCareUiAction>[];

    void addAction(SoloCareUiAction action) {
      if (actions.any((a) => a.type == action.type)) return;
      if (actions.length < 3) actions.add(action);
    }

    // 1. Critical Emergency Red Flags (never auto-executed, opens confirmation dialog)
    final isCritical = norm.contains('chay mau thanh tia') ||
        norm.contains('kho tho') ||
        norm.contains('soc phan ve') ||
        norm.contains('dau that nguc') ||
        norm.contains('dot quy') ||
        norm.contains('meo mieng') ||
        norm.contains('yeu nua nguoi') ||
        norm.contains('bat tinh') ||
        norm.contains('ngung tho') ||
        norm.contains('goi 115') ||
        norm.contains('cap cuu 115');
    if (isCritical) {
      addAction(const SoloCareUiAction(
        type: 'CALL_115',
        label: 'Gọi cấp cứu 115',
        subtitle: 'Xác nhận gọi thẳng trung tâm cấp cứu y tế',
        destructive: true,
      ));
    }

    if (norm.contains('phat sos') || norm.contains('gui sos') || norm.contains('cuu toi voi')) {
      addAction(const SoloCareUiAction(
        type: 'TRIGGER_SOS',
        label: 'Phát tín hiệu SOS khẩn cấp',
        subtitle: 'Xác nhận báo động tới người bảo hộ & Hiệp sĩ gần nhất',
        destructive: true,
      ));
    }

    // 2. Ringtone / Check-in alarm sound
    final asksRingtone = norm.contains('nhac chuong') ||
        norm.contains('nhac diem danh') ||
        norm.contains('am bao') ||
        norm.contains('ringtone') ||
        norm.contains('chuong diem danh');
    if (asksRingtone) {
      addAction(const SoloCareUiAction(
        type: 'OPEN_RINGTONE_SETTINGS',
        label: 'Chọn nhạc chuông điểm danh',
        subtitle: 'Mở kho nhạc chuông, bài nhạc từ máy & nghe thử',
      ));
    }

    // 3. Grace hours / Check-in cycle change
    final asksGrace = norm.contains('chu ky') ||
        norm.contains('thoi gian cho') ||
        norm.contains('han diem danh') ||
        norm.contains('grace');
    if (asksGrace) {
      final match = RegExp(r'(\d+)\s*(gio|tieng|h)\b').firstMatch(norm);
      final parsedHours = match != null ? int.tryParse(match.group(1)!) : null;
      final hours = (parsedHours != null && parsedHours >= 1 && parsedHours <= 168) ? parsedHours : 12;
      addAction(SoloCareUiAction(
        type: 'SET_GRACE_HOURS',
        label: 'Đổi chu kỳ điểm danh sang $hours giờ',
        subtitle: 'Cập nhật ngay thời gian chờ Dead-Man Switch',
        params: {'hours': hours},
      ));
    }

    // 4. Direct Check-in Now
    final explicitCheckinCmd = norm.contains('diem danh giup') ||
        norm.contains('diem danh ngay') ||
        norm.contains('diem danh an toan') ||
        norm.contains('bao binh an') ||
        norm.contains('xac nhan an toan') ||
        ((norm.contains('diem danh') || norm.contains('check in') || norm.contains('checkin')) &&
            !asksRingtone &&
            !asksGrace &&
            !norm.contains('lich diem danh'));
    if (explicitCheckinCmd) {
      addAction(const SoloCareUiAction(
        type: 'CHECK_IN_NOW',
        label: 'Điểm danh an toàn ngay',
        subtitle: 'Báo bình an & làm mới đồng hồ đếm ngược',
      ));
    }

    // 5. Schedule / Quiet hours
    if (norm.contains('lich diem danh') ||
        norm.contains('khung gio') ||
        norm.contains('gio yen tinh') ||
        norm.contains('quiet hours') ||
        norm.contains('lich co dinh')) {
      addAction(const SoloCareUiAction(
        type: 'OPEN_SCHEDULE_SETTINGS',
        label: 'Mở lịch điểm danh & Giờ yên tĩnh',
        subtitle: 'Chỉnh khung giờ nhắc nhở trong Cài đặt',
      ));
    }

    // 6. Dark / Light mode
    if (norm.contains('che do toi') ||
        norm.contains('dark mode') ||
        norm.contains('nen toi') ||
        norm.contains('giao dien toi')) {
      addAction(const SoloCareUiAction(
        type: 'TOGGLE_DARK_MODE',
        label: 'Bật chế độ Nền tối (Dark Mode)',
        subtitle: 'Dịu mắt hơn khi dùng SafeSolo ban đêm',
        params: {'enabled': true},
      ));
    } else if (norm.contains('che do sang') ||
        norm.contains('light mode') ||
        norm.contains('nen sang') ||
        norm.contains('giao dien sang')) {
      addAction(const SoloCareUiAction(
        type: 'TOGGLE_DARK_MODE',
        label: 'Chuyển sang Nền sáng (Light Mode)',
        subtitle: 'Rõ nét tối đa khi sử dụng ban ngày',
        params: {'enabled': false},
      ));
    }

    // 7. Night Shield
    if (norm.contains('khien dem') || norm.contains('night shield') || norm.contains('bao ve ban dem')) {
      final disable = norm.contains('tat khien') || norm.contains('tat night');
      addAction(SoloCareUiAction(
        type: 'TOGGLE_NIGHT_SHIELD',
        label: disable ? 'Tắt Khiên Đêm' : 'Bật Khiên Đêm (Night Shield)',
        subtitle: disable ? 'Tạm dừng canh giấc ngủ ban đêm' : 'Canh giấc ngủ thông minh & nhắc bình an sáng mai',
        params: {'enabled': !disable},
      ));
    }

    // 8. Safety Timer
    if (norm.contains('hen gio an toan') ||
        norm.contains('safety timer') ||
        norm.contains('ve khuya') ||
        norm.contains('dem nguoc an toan') ||
        norm.contains('hen gio')) {
      final minMatch = RegExp(r'(\d+)\s*(phut|p|min)\b').firstMatch(norm);
      final mins = minMatch != null ? (int.tryParse(minMatch.group(1)!) ?? 30) : 30;
      addAction(SoloCareUiAction(
        type: 'START_SAFETY_TIMER',
        label: 'Bật Hẹn giờ An toàn ($mins phút)',
        subtitle: 'Tự động báo động nếu hết giờ chưa xác nhận an toàn',
        params: {'minutes': mins},
      ));
    }

    // 9. Live Journey
    if (norm.contains('ho tong') ||
        norm.contains('live journey') ||
        norm.contains('theo doi hanh trinh') ||
        norm.contains('di dem') ||
        norm.contains('di chuyen an toan')) {
      addAction(const SoloCareUiAction(
        type: 'START_LIVE_JOURNEY',
        label: 'Mở Hộ tống Di chuyển',
        subtitle: 'Chia sẻ lộ trình GPS trực tiếp cho người thân',
      ));
    }

    // 10. Fake Call
    if (norm.contains('cuoc goi gia') || norm.contains('fake call') || norm.contains('thoat than')) {
      addAction(const SoloCareUiAction(
        type: 'TRIGGER_FAKE_CALL',
        label: 'Tạo Cuộc gọi giả thoát thân',
        subtitle: 'Giả lập cuộc gọi đến ngay để rời tình huống khó xử',
      ));
    }

    // 11. SafePoints / AED / Hospital
    if (norm.contains('aed') ||
        norm.contains('tram an toan') ||
        norm.contains('safepoint') ||
        norm.contains('benh vien gan') ||
        norm.contains('nha thuoc gan')) {
      addAction(const SoloCareUiAction(
        type: 'OPEN_SAFEPOINTS_MAP',
        label: 'Mở Bản đồ Trạm AED & Bệnh viện',
        subtitle: 'Tìm điểm sơ cứu, nhà thuốc & máy sốc tim gần bạn',
      ));
    }

    // 12. CPR Coach
    if (norm.contains('cpr') || norm.contains('ep tim') || norm.contains('ngung tim')) {
      addAction(const SoloCareUiAction(
        type: 'OPEN_CPR_COACH',
        label: 'Mở CPR Coach (110 nhịp/phút)',
        subtitle: 'Hướng dẫn ép tim ngoài lồng ngực có nhịp đếm',
      ));
    }

    // 13. Drug Shield
    if (norm.contains('quet thuoc') || norm.contains('drug shield') || norm.contains('tuong tac thuoc')) {
      addAction(const SoloCareUiAction(
        type: 'OPEN_DRUG_SHIELD',
        label: 'Mở Khiên Thuốc (Drug Shield)',
        subtitle: 'Quét hộp thuốc & kiểm tra tương tác với hồ sơ y tế',
      ));
    }

    // 14. First Aid Guide
    if (norm.contains('cam nang so cuu') || norm.contains('first aid')) {
      addAction(const SoloCareUiAction(
        type: 'OPEN_FIRST_AID',
        label: 'Mở Cẩm nang Sơ cứu Offline',
        subtitle: 'Xem hướng dẫn trực quan không cần kết nối mạng',
      ));
    }

    // 15. Medical Profile
    if (norm.contains('ho so y te') || norm.contains('nhom mau') || norm.contains('cap nhat di ung')) {
      addAction(const SoloCareUiAction(
        type: 'OPEN_MEDICAL_PROFILE',
        label: 'Mở Hồ sơ Y tế & Dị ứng',
        subtitle: 'Cập nhật nhóm máu, dị ứng & lịch uống thuốc hằng ngày',
      ));
    }

    // 16. Settings / Widget
    if (norm.contains('mo cai dat') ||
        norm.contains('vao cai dat') ||
        norm.contains('widget') ||
        norm.contains('settings')) {
      addAction(const SoloCareUiAction(
        type: 'OPEN_SETTINGS',
        label: 'Mở Trung tâm Cài đặt',
        subtitle: 'Quản lý nhạc chuông, widget, bảo mật & trợ lý AI',
      ));
    }

    // 17. Nhóm 47: Mạng xã hội mini SafeFeed (Nhạc, Video, Nấu ăn, Tin tức)
    if (norm.contains('dang nhac') || norm.contains('chia se nhac')) {
      addAction(const SoloCareUiAction(
        type: 'OPEN_SAFEFEED_COMPOSER',
        label: 'Chia sẻ Nhạc lên SafeFeed 🎵',
        subtitle: 'Dán link YouTube/Spotify hoặc thu âm trực tiếp',
        params: {'category': 'MUSIC'},
      ));
    }
    if (norm.contains('dang video') || norm.contains('chia se video')) {
      addAction(const SoloCareUiAction(
        type: 'OPEN_SAFEFEED_COMPOSER',
        label: 'Đăng Video ngắn SafeFeed 🎬',
        subtitle: 'Chia sẻ clip vui dưới 60 giây',
        params: {'category': 'VIDEO'},
      ));
    }
    if (norm.contains('cong thuc') ||
        norm.contains('cach nau') ||
        norm.contains('nau gi') ||
        norm.contains('an gi')) {
      addAction(const SoloCareUiAction(
        type: 'OPEN_SAFEFEED_COMPOSER',
        label: 'Đăng Công thức Nấu ăn 🍳',
        subtitle: 'Chia sẻ món ngon có giọng đọc từng bước rảnh tay',
        params: {'category': 'RECIPE'},
      ));
    }
    if (norm.contains('dang tin') || norm.contains('chia se tin')) {
      addAction(const SoloCareUiAction(
        type: 'OPEN_SAFEFEED_COMPOSER',
        label: 'Chia sẻ Tin tức lên SafeFeed 📰',
        subtitle: 'Dán link báo tự hiển thị thẻ OpenGraph',
        params: {'category': 'NEWS'},
      ));
    }
    if (norm.contains('safefeed') ||
        norm.contains('mang xa hoi') ||
        norm.contains('khoanh khac') ||
        norm.contains('bang tin')) {
      addAction(const SoloCareUiAction(
        type: 'OPEN_SAFEFEED',
        label: 'Mở Bảng tin SafeFeed',
        subtitle: 'Xem Nhạc, Video, Cách nấu ăn & Tin tức',
      ));
    }

    // 18. Kết bạn 2 chiều QR / SafeID
    if (norm.contains('ket ban') ||
        norm.contains('safeid') ||
        norm.contains('ma qr') ||
        norm.contains('quet qr') ||
        norm.contains('khong goi duoc')) {
      addAction(const SoloCareUiAction(
        type: 'OPEN_FRIENDS_HUB',
        label: 'Mở Trung tâm Bạn bè & QR',
        subtitle: 'Quét QR hoặc nhập SafeID để kết bạn 2 chiều',
      ));
    }

    // 19. Tin nhắn & SafeCall
    if (norm.contains('tin nhan') ||
        norm.contains('safecall') ||
        norm.contains('nhan tin') ||
        norm.contains('bo dam')) {
      addAction(const SoloCareUiAction(
        type: 'OPEN_MESSENGER',
        label: 'Mở Tin nhắn & SafeCall',
        subtitle: 'Nhắn tin, gọi thoại/video với bạn bè',
      ));
    }

    // 20. Cảm biến té ngã 5 tầng & Độ nhạy lắc điện thoại
    if (norm.contains('te nga') ||
        norm.contains('lac nhe') ||
        norm.contains('lac may') ||
        norm.contains('lac dien thoai') ||
        norm.contains('shake sos') ||
        norm.contains('do nhay')) {
      addAction(const SoloCareUiAction(
        type: 'OPEN_FALL_SHAKE_GUIDE',
        label: 'Chỉnh Cảm biến Té ngã & Lắc',
        subtitle: 'Tùy chỉnh độ nhạy 1–5 & lọc chống báo giả 5 tầng',
      ));
    }

    // 21. Galaxy Watch 5
    if (norm.contains('watch') || norm.contains('dong ho') || norm.contains('spo2') || norm.contains('hrv')) {
      addAction(const SoloCareUiAction(
        type: 'OPEN_WATCH_HUB',
        label: 'Mở Trung tâm Galaxy Watch 5',
        subtitle: 'Xem kết nối, nhịp tim, SpO2 & phát hiện ngã',
      ));
    }

    // 22. Két Sinh Tử Break-Glass / Máy tính ngụy trang
    if (norm.contains('ket sinh tu') ||
        norm.contains('break glass') ||
        norm.contains('may tinh nguy trang') ||
        norm.contains('duress')) {
      addAction(const SoloCareUiAction(
        type: 'OPEN_VAULT',
        label: 'Mở Két Sinh Tử Break-Glass',
        subtitle: 'Tài liệu mã hóa AES-256 & bảo mật',
      ));
    }

    // 23. Bản tin nguy cơ
    if (norm.contains('nguy co') || norm.contains('thien tai') || norm.contains('ngap lut')) {
      addAction(const SoloCareUiAction(
        type: 'OPEN_HAZARD_RADAR',
        label: 'Mở Bản tin Nguy cơ khu vực',
        subtitle: 'Xem cảnh báo thiên tai, ngập lụt quanh bạn',
      ));
    }

    // 24. Hiệp sĩ 6 Ngạch
    if (norm.contains('hiep si') || norm.contains('kyc') || norm.contains('sbar')) {
      addAction(const SoloCareUiAction(
        type: 'OPEN_HERO_WORKSPACE',
        label: 'Mở Trung tâm Hiệp sĩ',
        subtitle: 'Xem Radar trực chiến 6 Ngạch & phiếu SBAR',
      ));
    }

    // 25. Thông báo & Badge chưa đọc
    if (norm.contains('thong bao') || norm.contains('chua doc') || norm.contains('badge')) {
      addAction(const SoloCareUiAction(
        type: 'OPEN_NOTIFICATIONS',
        label: 'Mở Trung tâm Thông báo',
        subtitle: 'Xem tin nhắn mới & lời mời kết bạn',
      ));
    }

    // 26. Bài tập thở 4-7-8
    if (norm.contains('4-7-8') || norm.contains('4 7 8') || norm.contains('hit tho') || norm.contains('hoang loan')) {
      addAction(const SoloCareUiAction(
        type: 'START_BREATHING_478',
        label: 'Tập thở 4-7-8 ngay (1 phút)',
        subtitle: 'Hạ nhịp tim & thả lỏng ngay trong khung chat',
      ));
    }

    return actions;
  }

  SoloCareMessage _buildOfflineRichReply({
    required String query,
    required AppProvider appProvider,
    required SoloCareMode mode,
    required bool hasImage,
  }) {
    final lower = query.toLowerCase();
    final norm = stripDiacritics(query);
    final allergies = appProvider.medical.allergies.trim();
    final allergyWarning = checkAllergyAndDrugConflict(query, appProvider);
    final actions = inferOfflineActions(query, appProvider);
    final personaStyle = appProvider.aiPersonaStyle;
    final userName = appProvider.user?.name ?? 'bạn';
    final shortName = userName.trim().isEmpty ? 'bạn' : userName.trim().split(RegExp(r'\s+')).last;

    // 1. Critical red flags (Emergency + Stroke BE-FAST + CPR + Choking)
    if (norm.contains('chay mau thanh tia') ||
        norm.contains('kho tho') ||
        norm.contains('soc phan ve') ||
        norm.contains('dau that nguc') ||
        norm.contains('dot quy') ||
        norm.contains('meo mieng') ||
        norm.contains('yeu nua nguoi') ||
        norm.contains('bat tinh') ||
        norm.contains('ngung tho') ||
        norm.contains('ngung tim') ||
        norm.contains('ep tim') ||
        norm.contains('hoc di vat')) {
      final isStroke = norm.contains('dot quy') || norm.contains('meo mieng') || norm.contains('yeu nua nguoi');
      final isChoking = norm.contains('hoc di vat');
      return SoloCareMessage(
        role: 'assistant',
        mode: mode,
        timestamp: DateTime.now(),
        triageLevel: 'RED_CALL_115_NOW',
        triageTitle: isStroke
            ? '🔴 NGHI ĐỘT QUỴ CẤP — GỌI 115 NGAY (GIỜ VÀNG 4,5H)'
            : isChoking
                ? '🔴 HÓC DỊ VẬT ĐƯỜNG THỞ — XỬ TRÍ HEIMLICH & GỌI 115'
                : '🔴 NGUY KỊCH — GỌI 115 NGAY',
        allergyWarning: allergyWarning,
        voiceProfile: 'EMERGENCY_CPR',
        clinicalDomain: isStroke
            ? 'STROKE_BEFAST'
            : isChoking
                ? 'CHOKING_HEIMLICH'
                : 'CARDIAC_CPR',
        protocolReference: isStroke
            ? 'Giao thức Đột quỵ BE-FAST · Cửa sổ vàng < 4,5 giờ (Bộ Y tế VN)'
            : isChoking
                ? 'Nghiệm pháp Heimlich · Hội Chữ thập đỏ'
                : 'Chuẩn Cấp cứu Ngoại viện AHA 2025 / Bộ Y tế VN',
        contraindications: isStroke
            ? const [
                'Tuyệt đối KHÔNG cho uống nước, ăn hay uống thuốc hạ huyết áp',
                'KHÔNG chích máu đầu ngón tay hay đánh gió làm mất giờ vàng',
              ]
            : isChoking
                ? const [
                    'KHÔNG thọc tay mù vào họng khi không nhìn rõ dị vật',
                    'KHÔNG cho uống nước khi nạn nhân đang khó thở hoặc không ho được',
                  ]
                : const [
                    'KHÔNG tự ý di chuyển nạn nhân nếu nghi ngờ chấn thương cột sống cổ',
                    'KHÔNG tháo bỏ lớp gạc cầm máu đầu tiên khi máu thấm qua',
                  ],
        spokenScript: isStroke
            ? 'Cảnh báo nghi ngờ đột quỵ cấp. Gọi ngay cấp cứu một một năm và ghi nhớ giờ khởi phát. Đặt người bệnh nằm nghiêng an toàn, nới lỏng cổ áo, tuyệt đối không cho uống nước hay thuốc và không chích máu đầu ngón tay.'
            : isChoking
                ? 'Hướng dẫn cấp cứu hóc dị vật. Đứng sau lưng nạn nhân, vòng tay qua eo, đặt nắm đấm ngay trên rốn dưới xương ức, giật mạnh hướng vào trong và lên trên năm lần liên tiếp. Nếu nạn nhân bất tỉnh, đặt nằm ngửa, gọi một một năm và ép tim ngay.'
                : 'Cảnh báo tình trạng nguy kịch mức đỏ. Hãy bấm gọi cấp cứu một một năm ngay lập tức. Giữ tư thế an toàn, mở chốt cửa chính nếu còn sức và ép gạc sạch trực tiếp nếu đang chảy máu nhiều.',
        suggest115: true,
        suggestBreathing: true,
        isEmergencyTrigger: true,
        actions: actions.isNotEmpty
            ? actions
            : const [
                SoloCareUiAction(
                  type: 'CALL_115',
                  label: 'Gọi cấp cứu 115',
                  subtitle: 'Xác nhận gọi thẳng trung tâm cấp cứu y tế',
                  destructive: true,
                ),
              ],
        careChecklist: const [
          'Bấm nút GỌI 115 màu đỏ ngay lập tức',
          'Mở chốt cửa chính nếu còn sức để cứu hộ vào',
          'Ép trực tiếp gạc sạch nếu đang chảy máu nhiều',
        ],
        followUpSuggestions: const [
          'Hướng dẫn cầm máu trong lúc chờ 115',
          'Giúp mình hít thở bình tĩnh lại',
        ],
        content: isStroke
            ? '🚨 **CẢNH BÁO NGHI NGỜ ĐỘT QUỴ (BE-FAST)!**\n1. Gọi ngay **115** và ghi lại chính xác mốc giờ khởi phát triệu chứng.\n2. Đặt người bệnh nằm nghiêng an toàn, nới lỏng cổ áo, giữ thông thoáng đường thở.\n3. Mở sẵn chốt cửa để xe cấp cứu tiếp cận trong cửa sổ vàng **< 4,5 giờ**.'
            : isChoking
                ? '🚨 **CẤP CỨU HÓC DỊ VẬT (HEIMLICH)!**\n1. Đứng phía sau nạn nhân, vòng hai tay qua eo.\n2. Đặt nắm đấm ngay trên rốn (dưới xương ức), giật mạnh **VÀO TRONG & LÊN TRÊN** 5 lần.\n3. Nếu nạn nhân bất tỉnh: đặt nằm ngửa, gọi **115** và tiến hành ép tim **CPR 110 BPM** ngay.'
                : '🚨 **Đây là dấu hiệu NGUY KỊCH!** Hãy bấm thẻ **Gọi cấp cứu 115** ngay bên dưới và giữ tư thế an toàn. Mình vẫn ở đây đồng hành từng giây cùng bạn trong lúc chờ cứu hộ.',
      );
    }

    // 2. Direct immediate Copilot commands (giữ trải nghiệm 1 chạm cực nhanh cho lệnh cụ thể như đổi chu kỳ/dark mode/điểm danh)
    final isPureImmediateCommand = norm.contains('doi chu ky') ||
        norm.contains('dat chu ky') ||
        norm.contains('bat che do toi') ||
        norm.contains('tat che do toi') ||
        norm.contains('che do sang') ||
        norm.contains('diem danh ngay') ||
        norm.contains('diem danh giup') ||
        norm.contains('doi nhac chuong') ||
        norm.contains('bat khien dem') ||
        norm.contains('tat khien dem') ||
        norm.contains('bat hen gio');

    // 2a. Nhóm 47: Kho tri thức chuyên sâu toàn App & Đời sống vui nhộn (khi KHÔNG phải lệnh ngắn trực tiếp & KHÔNG phải sơ cứu/thuốc)
    final isWoundOrMed = mode == SoloCareMode.wound ||
        mode == SoloCareMode.medication ||
        hasImage ||
        allergyWarning.isNotEmpty ||
        lower.contains('chảy máu') ||
        lower.contains('đứt tay') ||
        lower.contains('vết thương') ||
        lower.contains('bỏng') ||
        lower.contains('trầy') ||
        lower.contains('thuốc') ||
        lower.contains('sốt');

    final isEmotionalDistress = norm.contains('hoang loan') ||
        norm.contains('lo au') ||
        norm.contains('kho ngu') ||
        norm.contains('co don') ||
        norm.contains('buon qua') ||
        norm.contains('ap luc') ||
        norm.contains('met moi') ||
        norm.contains('tram cam');

    final isSecurityRisk = norm.contains('bam duoi') ||
        norm.contains('theo doi') ||
        norm.contains('de doa') ||
        norm.contains('khong che');

    if (!isPureImmediateCommand && !isWoundOrMed && !isEmotionalDistress && !isSecurityRisk) {
      final knowledgeHit = SoloCareAppKnowledge.match(
        query,
        userName: userName,
        personaStyle: personaStyle,
        unreadChatCount: appProvider.totalUnreadChatCount,
        streak: appProvider.streak,
      );
      if (knowledgeHit != null) {
        final mergedHitActions = _mergeActions(knowledgeHit.actions, actions);
        final isCheerful = personaStyle == 'FUNNY_FRIENDLY';
        return SoloCareMessage(
          role: 'assistant',
          mode: knowledgeHit.domain == 'APP_GUIDE' ? SoloCareMode.copilot : mode,
          timestamp: DateTime.now(),
          voiceProfile: isCheerful ? 'CHEERFUL_COMPANION' : 'GENERAL_CARE',
          clinicalDomain: knowledgeHit.domain == 'APP_GUIDE' ? 'APP_COPILOT' : 'CHEERFUL_COMPANION',
          spokenScript: knowledgeHit.spokenScript,
          protocolReference: 'SoloCare AI 4.0 · ${knowledgeHit.title}',
          personaStyle: personaStyle,
          moodTone: isCheerful
              ? 'CHEERFUL_PLAYFUL'
              : (personaStyle == 'EXPERT_CALM' ? 'EXPERT_CONCISE' : 'WARM_EMPATHETIC'),
          matchedTopics: [knowledgeHit.id],
          actions: mergedHitActions,
          followUpSuggestions: knowledgeHit.followUps,
          content: knowledgeHit.reply,
        );
      }
    }

    // 2b. App Copilot action response when user gave an app command (or in copilot mode)
    if ((mode == SoloCareMode.copilot || actions.isNotEmpty) &&
        !isWoundOrMed &&
        !isEmotionalDistress &&
        !isSecurityRisk) {
      if (actions.isNotEmpty) {
        final bulletLines = actions.map((a) => '- **${a.label}**: ${a.subtitle}').join('\n');
        final isCheerful = personaStyle == 'FUNNY_FRIENDLY';
        return SoloCareMessage(
          role: 'assistant',
          mode: SoloCareMode.copilot,
          timestamp: DateTime.now(),
          allergyWarning: allergyWarning,
          voiceProfile: isCheerful ? 'CHEERFUL_COMPANION' : 'GENERAL_CARE',
          clinicalDomain: 'APP_COPILOT',
          spokenScript: 'Có ngay cho $shortName nè! Mình chuẩn bị sẵn nút thao tác một chạm rồi, bạn bấm ngay bên dưới là xong liền!',
          protocolReference: 'SoloCare AI 4.0 · Điều khiển 1 chạm',
          personaStyle: personaStyle,
          moodTone: isCheerful ? 'CHEERFUL_PLAYFUL' : 'EXPERT_CONCISE',
          actions: actions,
          followUpSuggestions: const [
            'Mở bảng tin SafeFeed (Nhạc·Nấu ăn·Tin)',
            'Chỉnh cảm biến té ngã & độ nhạy lắc',
            'Kể chuyện vui xả stress đi!',
          ],
          content: isCheerful
              ? '⚡ **Có ngay theo lệnh của $shortName luôn!** Khỏi lục menu mỏi tay nè:\n$bulletLines\n\nChạm thẳng vào thẻ bên dưới là chạy liền trong 1 giây nhé!'
              : '✨ **Mình đã chuẩn bị sẵn thao tác 1 chạm cho bạn!**\n$bulletLines\n\nChỉ cần chạm trực tiếp vào thẻ bên dưới để áp dụng ngay nhé.',
        );
      }
      if (mode == SoloCareMode.copilot) {
        return SoloCareMessage(
          role: 'assistant',
          mode: SoloCareMode.copilot,
          timestamp: DateTime.now(),
          voiceProfile: personaStyle == 'FUNNY_FRIENDLY' ? 'CHEERFUL_COMPANION' : 'GENERAL_CARE',
          clinicalDomain: 'APP_COPILOT',
          personaStyle: personaStyle,
          moodTone: personaStyle == 'FUNNY_FRIENDLY' ? 'CHEERFUL_PLAYFUL' : 'EXPERT_CONCISE',
          actions: const [
            SoloCareUiAction(
              type: 'OPEN_SAFEFEED',
              label: 'Khám phá SafeFeed (Nhạc·Nấu ăn·Tin)',
              subtitle: 'Mở mạng xã hội mini trong tab Khoảnh khắc',
            ),
            SoloCareUiAction(
              type: 'CHECK_IN_NOW',
              label: 'Điểm danh an toàn ngay',
              subtitle: 'Báo bình an & làm mới đồng hồ đếm ngược',
            ),
            SoloCareUiAction(
              type: 'OPEN_FALL_SHAKE_GUIDE',
              label: 'Chỉnh Cảm biến Té ngã & Lắc',
              subtitle: 'Tùy chỉnh độ nhạy 1–5 & chống báo giả 5 tầng',
            ),
          ],
          followUpSuggestions: const [
            'Đổi chu kỳ điểm danh sang 12 giờ',
            'Bật chế độ tối giúp mình',
            'Hướng dẫn dùng mạng xã hội SafeFeed!',
          ],
          content:
              '✨ **Mình là Trợ lý Điều khiển SafeSolo 4.0!** $shortName cứ nhắn hoặc nói tự nhiên là mình làm nhanh liền:\n'
              '- **SafeFeed:** Mở bảng tin, đăng Nhạc, Video, Công thức nấu ăn hoặc Tin tức\n'
              '- **An toàn chủ động:** Điểm danh, đổi chu kỳ 6/12/24h, nhạc chuông, Khiên Đêm, Hộ tống, Hẹn giờ\n'
              '- **Bảo mật & Thiết bị:** Cảm biến té ngã 5 tầng, Kết bạn QR/SafeID, Galaxy Watch 5, Két Break-Glass',
        );
      }
    }

    // 3. Wound & Burn first aid
    if (mode == SoloCareMode.wound ||
        hasImage ||
        lower.contains('chảy máu') ||
        lower.contains('đứt tay') ||
        lower.contains('vết thương') ||
        lower.contains('bỏng') ||
        lower.contains('trầy')) {
      if (lower.contains('bỏng') || lower.contains('bô xe') || lower.contains('nước sôi')) {
        return SoloCareMessage(
          role: 'assistant',
          mode: SoloCareMode.wound,
          timestamp: DateTime.now(),
          triageLevel: 'YELLOW_SEE_DOCTOR_24H',
          triageTitle: '🟡 Sơ cứu ngay · Khám nếu bỏng rộng/sâu',
          allergyWarning: allergyWarning,
          actions: actions.isNotEmpty
              ? actions
              : const [
                  SoloCareUiAction(
                    type: 'OPEN_FIRST_AID',
                    label: 'Mở Cẩm nang Sơ cứu Bỏng',
                    subtitle: 'Xem minh họa chi tiết từng bước offline',
                  ),
                ],
          careChecklist: const [
            'Xả nước mát sạch liên tục 15–20 phút (không dùng đá)',
            'Tháo nhẫn, đồng hồ trước khi sưng nề',
            'Không chọc vỡ bọng nước, băng lỏng bằng gạc sạch',
          ],
          contraindications: const [
            'TUYỆT ĐỐI KHÔNG bôi kem đánh răng, nước mắm, mỡ trăn lên vết bỏng',
            'KHÔNG chườm đá trực tiếp và KHÔNG tự chọc vỡ bọng nước',
          ],
          voiceProfile: 'CLINICAL_FIRST_AID',
          clinicalDomain: 'BURN_CARE',
          protocolReference: 'Hướng dẫn Sơ cứu Bỏng nhiệt · Viện Bỏng Quốc gia & WHO',
          spokenScript:
              'Hướng dẫn sơ cứu bỏng chuẩn y khoa. Bước 1: xả nhẹ vùng bỏng dưới vòi nước mát sạch mười lăm đến hai mươi phút. Bước 2: tháo nhẫn, đồng hồ trước khi sưng phù. Bước 3: che phủ lỏng bằng gạc vô khuẩn. Tuyệt đối không bôi kem đánh răng, nước mắm hay chườm đá lạnh.',
          followUpSuggestions: const [
            'Vết bỏng nổi bọng nước thì làm sao?',
            'Dấu hiệu vết bỏng bị nhiễm trùng?',
          ],
          content:
              '🔥 **HƯỚNG DẪN SƠ CỨU BỎNG**${hasImage ? ' *(đã tiếp nhận ảnh vết thương)*' : ''}:\n'
              '1. Xả nhẹ dưới vòi **nước mát sạch 15–20 phút** (TUYỆT ĐỐI KHÔNG bôi kem đánh răng hay chườm đá).\n'
              '2. Tháo nhẹ nhẫn/đồng hồ trước khi vùng bỏng sưng nề.\n'
              '3. Không chọc vỡ bọng nước, che phủ lỏng bằng gạc vô khuẩn sạch.\n'
              '⚠️ Bỏng mặt, khớp hoặc diện tích lớn hơn lòng bàn tay: đi cơ sở y tế ngay.',
        );
      }

      return SoloCareMessage(
        role: 'assistant',
        mode: SoloCareMode.wound,
        timestamp: DateTime.now(),
        triageLevel: 'GREEN_HOME_CARE',
        triageTitle: '🟢 Sơ cứu tại nhà · Theo dõi 48h',
        allergyWarning: allergyWarning,
        actions: actions,
        careChecklist: const [
          'Ép gạc sạch trực tiếp 5–10 phút để cầm máu',
          'Rửa sạch bằng nước muối sinh lý NaCl 0.9%',
          'Sát khuẩn Povidone Iodine & băng gạc vô khuẩn',
        ],
        contraindications: const [
          'KHÔNG rắc bột kháng sinh, thuốc lào hay đắp lá lên vết thương hở',
          'KHÔNG đổ cồn hoặc oxy già trực tiếp vào mô sâu gây tổn thương tế bào lành',
        ],
        voiceProfile: 'CLINICAL_FIRST_AID',
        clinicalDomain: 'BLEEDING_TRAUMA',
        protocolReference: 'Hướng dẫn Sơ cứu Vết thương Phần mềm · Bộ Y tế VN',
        spokenScript:
            'Hướng dẫn sơ cứu vết thương hở. Bước 1: dùng gạc sạch ép trực tiếp năm đến mười phút để cầm máu. Bước 2: rửa dịu nhẹ bằng nước muối sinh lý. Bước 3: sát khuẩn quanh mép và băng vô khuẩn. Nếu máu chảy thành tia hoặc không cầm sau mười lăm phút, hãy gọi ngay một một năm.',
        followUpSuggestions: const [
          'Vết cắt do kim loại có cần tiêm uốn ván không?',
          'Bao lâu nên thay băng một lần?',
          'Vết thương đang sưng đỏ và đau hơn',
        ],
        content:
            '🩹 **HƯỚNG DẪN SƠ CỨU VẾT THƯƠNG**${hasImage ? ' *(đã tiếp nhận ảnh vết thương)*' : ''}:\n'
            '1. Dùng gạc sạch **ép trực tiếp 5–10 phút** lên vết thương để cầm máu.\n'
            '2. Rửa sạch dịu nhẹ bằng nước muối sinh lý NaCl 0.9% hoặc nước sạch.\n'
            '3. Sát khuẩn quanh mép bằng Povidone Iodine và dán băng vô khuẩn.\n'
            '⚠️ Nếu máu chảy thành tia, vết cắt sâu > 1cm hoặc không cầm sau 15 phút: Gọi ngay 115!',
      );
    }

    // 4. Medication & DrugShield
    if (mode == SoloCareMode.medication ||
        lower.contains('thuốc') ||
        lower.contains('sốt') ||
        allergyWarning.isNotEmpty) {
      return SoloCareMessage(
        role: 'assistant',
        mode: SoloCareMode.medication,
        timestamp: DateTime.now(),
        triageLevel: allergyWarning.isNotEmpty ? 'YELLOW_SEE_DOCTOR_24H' : 'GREEN_HOME_CARE',
        triageTitle: allergyWarning.isNotEmpty
            ? '🟡 Cảnh báo xung đột dị ứng / tương tác thuốc'
            : '🟢 Hướng dẫn an toàn thuốc không kê đơn',
        allergyWarning: allergyWarning,
        actions: actions.isNotEmpty
            ? actions
            : const [
                SoloCareUiAction(
                  type: 'OPEN_DRUG_SHIELD',
                  label: 'Mở Khiên Thuốc (Drug Shield)',
                  subtitle: 'Quét hộp thuốc & đối chiếu hồ sơ dị ứng chi tiết',
                ),
              ],
        careChecklist: const [
          'Đọc kỹ thành phần hoạt chất trên vỉ thuốc',
          'Uống nhiều nước ấm / Oresol nếu sốt hoặc mất nước',
        ],
        contraindications: const [
          'KHÔNG dùng đồng thời 2 thuốc cảm cúm cùng chứa hoạt chất Paracetamol',
          'KHÔNG dùng thuốc kháng viêm NSAID / Aspirin khi nghi sốt xuất huyết hoặc loét dạ dày',
        ],
        voiceProfile: 'MEDICATION_PHARMACIST',
        clinicalDomain: 'MEDICATION_SAFETY',
        protocolReference: 'Lá chắn An toàn Thuốc DrugShield · Dược thư Quốc gia VN',
        spokenScript: allergyWarning.isNotEmpty
            ? 'Cảnh báo an toàn thuốc từ hệ thống DrugShield. Phát hiện nguy cơ xung đột với hồ sơ dị ứng hoặc bệnh nền của bạn. Vui lòng ngừng tự dùng thuốc và tham vấn bác sĩ hoặc dược sĩ.'
            : 'Tư vấn thuốc an toàn. Hãy đọc kỹ tên hoạt chất trên vỉ thuốc, đối chiếu tiền sử dị ứng và không uống đồng thời hai loại thuốc cùng chứa Paracetamol. Uống đủ nước ấm hoặc Oresol nếu bị sốt.',
        followUpSuggestions: const [
          'Thuốc giảm đau nào không kỵ dị ứng của tôi?',
          'Sốt bao nhiêu độ thì cần đi khám?',
        ],
        content:
            '💊 **TƯ VẤN THUỐC AN TOÀN (DrugShield)**:\n'
            '- **Hồ sơ dị ứng đang đối chiếu:** ${allergies.isNotEmpty ? allergies : 'Chưa khai báo'}.\n'
            '- Hạ sốt / giảm đau nhẹ thông thường: **Paracetamol 500mg** (cách nhau 4–6h nếu không dị ứng và không có bệnh gan).\n'
            '- Không dùng đồng thời 2 loại thuốc cảm cúm đều chứa Paracetamol.',
      );
    }

    // 5. Security Risk (Kín đáo An ninh) OR Emotional Distress (Trấn an 4-7-8) OR Cheerful Companion
    if (isSecurityRisk) {
      return SoloCareMessage(
        role: 'assistant',
        mode: SoloCareMode.companion,
        timestamp: DateTime.now(),
        suggestBreathing: false,
        voiceProfile: 'STEALTH_SAFETY',
        clinicalDomain: 'PERSONAL_SECURITY',
        protocolReference: 'Giao thức An toàn Cá nhân & Phản ứng Kín đáo SafeSolo',
        spokenScript:
            'Giữ bình tĩnh và đi ngay tới khu vực đông người sáng đèn. Bạn có thể bật cuộc gọi thoát hiểm giả lập hoặc chia sẻ hành trình trực tiếp cho người thân.',
        personaStyle: personaStyle,
        moodTone: 'CLINICAL_SERIOUS',
        actions: actions.isNotEmpty
            ? actions
            : const [
                SoloCareUiAction(
                  type: 'TRIGGER_FAKE_CALL',
                  label: 'Tạo Cuộc gọi giả thoát thân',
                  subtitle: 'Giả lập cuộc gọi đến để rời tình huống khó xử',
                ),
                SoloCareUiAction(
                  type: 'START_LIVE_JOURNEY',
                  label: 'Bật Hộ tống Di chuyển',
                  subtitle: 'Chia sẻ tọa độ GPS trực tiếp cho người thân',
                ),
              ],
        followUpSuggestions: const [
          'Bật Hộ tống về nhà giúp mình',
          'Mở Cuộc gọi giả ngay',
        ],
        content:
            '🛡️ **Mình đang ở chế độ hỗ trợ an ninh kín đáo!** Hãy di chuyển ngay về cửa hàng sáng đèn hoặc nơi đông người, giảm âm lượng loa hoặc đeo tai nghe, rồi bấm **Cuộc gọi thoát hiểm** hoặc **Hộ tống hành trình** ngay nhé.',
      );
    }

    if (isEmotionalDistress) {
      return SoloCareMessage(
        role: 'assistant',
        mode: SoloCareMode.companion,
        timestamp: DateTime.now(),
        suggestBreathing: true,
        voiceProfile: 'CALM_REASSURANCE',
        clinicalDomain: 'PANIC_BREATHING',
        protocolReference: 'Liệu pháp điều hòa nhịp thở 4-7-8 & Neo cảm giác 5-4-3-2-1',
        spokenScript:
            'Mình đang ở ngay đây lắng nghe $shortName. Hãy thả lỏng hai vai, hít vào êm nhẹ bốn giây, giữ bảy giây, rồi thở ra thật chậm tám giây cùng mình nhé.',
        personaStyle: personaStyle,
        moodTone: 'WARM_EMPATHETIC',
        actions: actions.isNotEmpty
            ? actions
            : const [
                SoloCareUiAction(
                  type: 'START_BREATHING_478',
                  label: 'Tập thở 4-7-8 ngay (1 phút)',
                  subtitle: 'Hạ nhịp tim & thả lỏng nhẹ nhàng cùng mình',
                ),
                SoloCareUiAction(
                  type: 'TOGGLE_NIGHT_SHIELD',
                  label: 'Bật Khiên Đêm bảo vệ giấc ngủ',
                  subtitle: 'An tâm nghỉ ngơi suốt đêm',
                  params: {'enabled': true},
                ),
              ],
        followUpSuggestions: const [
          'Mình muốn kể chuyện hôm nay làm mình mệt',
          'Cùng mình tập thở 4-7-8 hạ nhịp tim',
          'Kể cho mình chuyện vui nhẹ nhàng giúp đỡ buồn',
        ],
        content:
            '🫂 **Mình đang ở đây lắng nghe $shortName đây.** Sống một mình đôi lúc mệt mỏi hoặc chênh vênh là điều hoàn toàn bình thường — bạn cứ chia sẻ thoải mái bất cứ điều gì đang nghĩ trong lòng, hoặc bấm **Tập thở 4-7-8** ngay bên dưới để thư giãn cùng mình nhé.',
      );
    }

    final isCheerful = personaStyle == 'FUNNY_FRIENDLY';
    return SoloCareMessage(
      role: 'assistant',
      mode: SoloCareMode.companion,
      timestamp: DateTime.now(),
      suggestBreathing: false,
      voiceProfile: isCheerful ? 'CHEERFUL_COMPANION' : 'GENERAL_CARE',
      clinicalDomain: 'CHEERFUL_COMPANION',
      protocolReference: 'SoloCare AI 4.0 · Trợ lý Vui vẻ & Thông thạo SafeSolo',
      spokenScript: isCheerful
          ? 'Hê lô $shortName! Mình là SoloCare bốn chấm không luôn sẵn sàng nè! Bạn muốn tám chuyện vui, hỏi món ăn nhanh hay khám phá tính năng Sếp Sô Lô nào?'
          : 'Mình đang lắng nghe $shortName đây. Bạn muốn trò chuyện, hỏi tính năng SafeSolo hay kiểm tra sức khỏe cứ nhắn mình nhé.',
      personaStyle: personaStyle,
      moodTone: isCheerful
          ? 'CHEERFUL_PLAYFUL'
          : (personaStyle == 'EXPERT_CALM' ? 'EXPERT_CONCISE' : 'WARM_EMPATHETIC'),
      actions: actions.isNotEmpty
          ? actions
          : const [
              SoloCareUiAction(
                type: 'OPEN_SAFEFEED',
                label: 'Dạo SafeFeed (Nhạc·Nấu ăn·Tin)',
                subtitle: 'Xem bạn bè hôm nay chia sẻ gì hay',
              ),
              SoloCareUiAction(
                type: 'CHECK_IN_NOW',
                label: 'Điểm danh an toàn ngay',
                subtitle: 'Giữ vững chuỗi bình an trong 1 chạm',
              ),
            ],
      followUpSuggestions: const [
        'SafeSolo có những tính năng gì hay?',
        'Kể một chuyện cười xả stress đi!',
        'Tối nay sống một mình ăn gì nhanh ngon?',
      ],
      content: isCheerful
          ? '😄 **Hê lô $shortName, radar vui vẻ của SoloCare 4.0 bật hết công suất rồi nè!**\n\n'
              'Mình vừa thông thạo **100% tính năng SafeSolo** vừa là "bạn cùng phòng online" siêu nhiệt tình của bạn:\n'
              '• 🎵 Dạo **SafeFeed** đăng Nhạc, Video, Công thức nấu ăn (đọc rảnh tay!) & Tin tức\n'
              '• 🛡️ Chỉnh cảm biến té ngã 5 tầng, Kết bạn QR/SafeID, Điểm danh hay Khiên Đêm 1 chạm\n'
              '• 🍳 Gợi ý món ăn 15 phút, kể chuyện vui xả stress hoặc tư vấn sơ cứu / thuốc chuẩn y khoa!\n\n'
              'Nói mình nghe $shortName đang muốn làm gì ngay bây giờ nào!'
          : '🌿 **Mình đang lắng nghe $shortName đây!** Bạn cứ thoải mái trò chuyện, hỏi bất kỳ tính năng nào của SafeSolo, nhờ kiểm tra thuốc DrugShield hay tư vấn sơ cứu nhé.',
    );
  }
}
