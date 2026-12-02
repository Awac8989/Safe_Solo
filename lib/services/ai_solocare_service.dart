import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../core/providers/app_provider.dart';
import 'api_service.dart';
import 'watch_sync_manager.dart';

/// 3 chế độ đồng hành của SoloCare AI 2.0
enum SoloCareMode {
  companion, // Tâm sự, lắng nghe, giải tỏa cô đơn / khó ngủ
  wound, // Phân tích & sơ cứu vết thương (hỗ trợ ảnh)
  medication, // Tra cứu thuốc & đối chiếu dị ứng thật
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
    }
  }

  String get labelVi {
    switch (this) {
      case SoloCareMode.companion:
        return '💬 Tâm sự';
      case SoloCareMode.wound:
        return '🩹 Vết thương';
      case SoloCareMode.medication:
        return '💊 Thuốc';
    }
  }

  static SoloCareMode fromApi(String? raw) {
    switch ((raw ?? '').toUpperCase()) {
      case 'WOUND':
        return SoloCareMode.wound;
      case 'MEDICATION':
        return SoloCareMode.medication;
      default:
        return SoloCareMode.companion;
    }
  }
}

/// Đại diện cho một tin nhắn giàu cấu trúc trong hội thoại SoloCare AI 2.0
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
  final List<String> followUpSuggestions;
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
    this.followUpSuggestions = const [],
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
        'followUpSuggestions': followUpSuggestions,
        'suggestBreathing': suggestBreathing,
        'suggest115': suggest115,
      };

  factory SoloCareMessage.fromJson(Map<String, dynamic> json) {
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
      followUpSuggestions:
          (json['followUpSuggestions'] as List? ?? []).map((e) => e.toString()).toList(),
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

/// Dịch vụ Trợ lý AI SoloCare 2.0 — Tâm sự thấu cảm, Soi vết thương đa phương thức (Gemini Vision) & Đối chiếu dị ứng
class SoloCareAiService {
  SoloCareAiService._();
  static final SoloCareAiService instance = SoloCareAiService._();

  static const String _localHistoryKey = 'safesolo_solocare_history_v2';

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

  /// Sinh lời mở đầu ấm áp theo khung giờ & tâm trạng (dùng cho Home card & màn chào AI)
  SoloCareProactivePrompt buildProactivePrompt(AppProvider app, {DateTime? now}) {
    final dt = now ?? DateTime.now();
    final hour = dt.hour;
    final rawName = (app.user?.name ?? '').trim();
    final shortName = rawName.isEmpty ? 'bạn' : rawName.split(' ').last;
    final mood = app.mood;

    String timeSlot = 'DAY';
    String greeting = 'Hôm nay của $shortName thế nào? 💚';
    String subtitle =
        'Muốn tâm sự giải tỏa áp lực, hỏi thuốc an toàn hay gửi ảnh vết thương — mình luôn ở đây.';

    if (hour >= 22 || hour < 5) {
      timeSlot = 'LATE_NIGHT';
      greeting = 'Khuya rồi $shortName vẫn thức hả? 🌙';
      subtitle = 'Ở một mình ban đêm dễ thấy trống trải hoặc khó ngủ — tâm sự vài câu cùng mình nhé.';
    } else if (hour >= 5 && hour < 11) {
      timeSlot = 'MORNING';
      greeting = 'Chào buổi sáng $shortName! ☀️';
      subtitle = 'Chúc một ngày nhẹ nhàng. Cần trò chuyện tiếp thêm năng lượng hay xem lịch sức khỏe không?';
    } else if (hour >= 18 && hour < 22) {
      timeSlot = 'EVENING';
      greeting = 'Tối nay của $shortName ổn chứ? 🌆';
      subtitle = 'Sau một ngày dài, kể mình nghe chuyện vui hoặc điều làm bạn mệt lòng nhé.';
    }

    if (mood == Mood.tired || mood == Mood.sick) {
      greeting = 'Thấy $shortName báo đang hơi mệt 🫂';
      subtitle = 'Kể mình nghe triệu chứng để kiểm tra thuốc an toàn hoặc cùng nghỉ thở chậm nhé.';
    }

    return SoloCareProactivePrompt(
      greeting: greeting,
      subtitle: subtitle,
      timeSlot: timeSlot,
      starters: [
        {
          'mode': 'COMPANION',
          'label': timeSlot == 'LATE_NIGHT' ? '🌙 Khó ngủ, tâm sự chút' : '💬 Tâm sự giảm áp lực',
          'prompt': timeSlot == 'LATE_NIGHT'
              ? 'Khuya rồi mình vẫn chưa ngủ được và thấy hơi cô đơn khi ở một mình. Trò chuyện cùng mình chút nhé?'
              : 'Hôm nay mình hơi mệt và muốn có người lắng nghe tâm sự một chút.',
        },
        {
          'mode': 'WOUND',
          'label': '🩹 Sơ cứu vết cắt / trầy',
          'prompt': 'Tôi vừa bị đứt tay / trầy xước chảy máu, hướng dẫn sơ cứu và cách băng bó an toàn giúp tôi.',
        },
        {
          'mode': 'WOUND',
          'label': '🔥 Bỏng bô xe / nước sôi',
          'prompt': 'Tôi bị bỏng bô xe máy đỏ rát, cần sơ cứu cấp tốc thế nào?',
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
    // 1. Try Backend MongoDB history when signed in
    if (userId != null && userId.isNotEmpty && !WatchSyncManager.kIsTesting) {
      try {
        final rows = await ApiService.instance.getSoloCareHistory(userId);
        if (rows.isNotEmpty) {
          final parsed = rows.map(SoloCareMessage.fromJson).toList();
          await _saveLocalHistory(parsed);
          return parsed;
        }
      } catch (_) {}
    }

    // 2. Local SharedPreferences cache fallback
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_localHistoryKey);
      if (raw != null && raw.isNotEmpty) {
        final list = (jsonDecode(raw) as List<dynamic>)
            .whereType<Map>()
            .map((e) => SoloCareMessage.fromJson(Map<String, dynamic>.from(e)))
            .toList();
        return list;
      }
    } catch (_) {}
    return [];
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
    } catch (_) {}
  }

  /// Legacy string API preserved for backwards compatibility with existing callers/tests
  Future<String> askSoloCare({
    required String prompt,
    required AppProvider appProvider,
    List<SoloCareMessage> history = const [],
    SoloCareMode mode = SoloCareMode.companion,
    String? imagePath,
  }) async {
    final reply = await askSoloCareRich(
      prompt: prompt,
      appProvider: appProvider,
      history: history,
      mode: mode,
      imagePath: imagePath,
    );
    return reply.content;
  }

  /// Gửi câu hỏi (có thể kèm ảnh vết thương) và nhận phản hồi có phân tầng y khoa + gợi ý tiếp nối
  Future<SoloCareMessage> askSoloCareRich({
    required String prompt,
    required AppProvider appProvider,
    List<SoloCareMessage> history = const [],
    SoloCareMode mode = SoloCareMode.companion,
    String? imagePath,
  }) async {
    final user = appProvider.user;
    final med = appProvider.medical;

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

    // 1. Try Backend SoloCare AI endpoint (persists history + structured triage + Vision)
    Map<String, dynamic>? backendData;
    if (user != null && user.id.isNotEmpty && !WatchSyncManager.kIsTesting) {
      try {
        backendData = await ApiService.instance.sendSoloCareChat(
          userId: user.id,
          message: prompt,
          mode: mode.apiValue,
          imageBase64: imageBase64,
          imageMimeType: imageMime,
          medicalContext: {
            'bloodType': med.bloodType,
            'allergies': med.allergies,
            'conditions': med.conditions,
            'medications': med.medications,
          },
        );
      } catch (e) {
        if (kDebugMode) {
          debugPrint('SoloCare backend chat fallback: $e');
        }
      }
    }

    // If Backend already used a real LLM, return directly
    if (backendData != null && backendData['usedLlm'] == true) {
      final msg = SoloCareMessage(
        role: 'assistant',
        content: backendData['reply']?.toString() ?? '',
        timestamp: DateTime.now(),
        mode: mode,
        triageLevel: backendData['triageLevel']?.toString() ?? 'NONE',
        triageTitle: backendData['triageTitle']?.toString() ?? '',
        allergyWarning: backendData['allergyWarning']?.toString() ?? '',
        careChecklist: (backendData['careChecklist'] as List? ?? []).map((e) => e.toString()).toList(),
        followUpSuggestions:
            (backendData['followUpSuggestions'] as List? ?? []).map((e) => e.toString()).toList(),
        suggestBreathing: backendData['suggestBreathing'] == true,
        suggest115: backendData['suggest115'] == true,
        isEmergencyTrigger: backendData['suggest115'] == true,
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
    );

    String? llmReply;
    if (!WatchSyncManager.kIsTesting) {
      final geminiKey = effectiveGeminiApiKey;
      if (geminiKey.isNotEmpty && !geminiKey.contains('your_')) {
        llmReply = await _askGemini(
          systemPrompt: systemPrompt,
          prompt: prompt,
          history: history,
          imageBase64: imageBase64,
          imageMime: imageMime,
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

    // 3. Merge LLM natural reply with deterministic structured safety triage & allergy warning
    final offlineFallback = _buildOfflineRichReply(
      query: prompt,
      appProvider: appProvider,
      mode: mode,
      hasImage: imageBase64 != null || (imagePath != null && imagePath.isNotEmpty),
    );

    final finalMsg = SoloCareMessage(
      role: 'assistant',
      content: (llmReply != null && llmReply.trim().isNotEmpty)
          ? llmReply.trim()
          : (backendData?['reply']?.toString().isNotEmpty == true
              ? backendData!['reply'].toString()
              : offlineFallback.content),
      timestamp: DateTime.now(),
      mode: mode,
      triageLevel: backendData?['triageLevel']?.toString() ?? offlineFallback.triageLevel,
      triageTitle: backendData?['triageTitle']?.toString() ?? offlineFallback.triageTitle,
      allergyWarning: backendData?['allergyWarning']?.toString() ?? offlineFallback.allergyWarning,
      careChecklist: (backendData?['careChecklist'] as List?)?.map((e) => e.toString()).toList() ??
          offlineFallback.careChecklist,
      followUpSuggestions:
          (backendData?['followUpSuggestions'] as List?)?.map((e) => e.toString()).toList() ??
              offlineFallback.followUpSuggestions,
      suggestBreathing: backendData?['suggestBreathing'] == true || offlineFallback.suggestBreathing,
      suggest115: backendData?['suggest115'] == true || offlineFallback.suggest115,
      isEmergencyTrigger: backendData?['suggest115'] == true || offlineFallback.suggest115,
    );

    await _saveLocalHistory([...history, finalMsg]);
    return finalMsg;
  }

  String _buildSystemPrompt({
    required String userName,
    required String bloodType,
    required String allergies,
    required String medications,
    required String conditions,
    required SoloCareMode mode,
  }) {
    final modeDirective = switch (mode) {
      SoloCareMode.companion =>
        'Chế độ TÂM SỰ & ĐỒNG HÀNH: Hãy nói chuyện như một người bạn tri kỷ ấm áp, không phán xét, lắng nghe nỗi cô đơn, áp lực, mất ngủ của người sống một mình. Hỏi thăm dịu dàng để người dùng mở lòng.',
      SoloCareMode.wound =>
        'Chế độ SƠ CỨU & ĐÁNH GIÁ VẾT THƯƠNG (có thể kèm ảnh): Nếu có ảnh, hãy mô tả cẩn trọng dấu hiệu quan sát được (sưng, đỏ, rách nông/sâu, bọng nước...), đánh số bước sơ cứu 1-2-3 rõ ràng, nêu rõ dấu hiệu nguy hiểm cần gọi 115 hoặc đi viện trong 24h.',
      SoloCareMode.medication =>
        'Chế độ THUỐC & DỊ ỨNG: Bắt buộc đối chiếu chặt chẽ với danh sách dị ứng ($allergies) và bệnh nền ($conditions). Cảnh báo đỏ ngay nếu có nguy cơ dị ứng chéo.',
    };

    return '''
Bạn là SoloCare AI — Người bạn đồng hành tâm sự & Trợ lý sơ cứu ban đầu của ứng dụng SafeSolo (bảo vệ người sống một mình).
$modeDirective

Hồ sơ y tế người dùng:
- Tên: $userName
- Nhóm máu: ${bloodType.isNotEmpty ? bloodType : 'Chưa cập nhật'}
- DỊ ỨNG ĐÃ BIẾT: ${allergies.isNotEmpty ? allergies : 'Chưa khai báo'}
- Bệnh nền: ${conditions.isNotEmpty ? conditions : 'Chưa khai báo'}
- Thuốc đang dùng: ${medications.isNotEmpty ? medications : 'Chưa khai báo'}

Quy chuẩn: Tiếng Việt tự nhiên, ấm áp, trình bày ngắn gọn dễ đọc trên màn hình điện thoại. Luôn nhắc AI chỉ hỗ trợ sơ cứu ban đầu, không thay thế bác sĩ trong trường hợp cấp cứu.
''';
  }

  Future<String?> _askGemini({
    required String systemPrompt,
    required String prompt,
    required List<SoloCareMessage> history,
    String? imageBase64,
    String imageMime = 'image/jpeg',
  }) async {
    final geminiKey = effectiveGeminiApiKey;
    if (geminiKey.isEmpty) return null;

    final candidateModels = <String>[
      if (_model.startsWith('gemini')) _model,
      'gemini-2.5-flash',
      'gemini-flash-latest',
    ];

    final contents = <Map<String, dynamic>>[];
    final recentHistory = history.length > 6 ? history.sublist(history.length - 6) : history;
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
        'temperature': 0.65,
        'maxOutputTokens': 850,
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
    final recentHistory = history.length > 6 ? history.sublist(history.length - 6) : history;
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

  SoloCareMessage _buildOfflineRichReply({
    required String query,
    required AppProvider appProvider,
    required SoloCareMode mode,
    required bool hasImage,
  }) {
    final lower = query.toLowerCase();
    final allergies = appProvider.medical.allergies.trim();
    String allergyWarning = '';

    if (allergies.isNotEmpty) {
      for (final token in allergies.split(RegExp(r'[,;/\n]+'))) {
        final clean = token.trim();
        if (clean.length >= 2 && lower.contains(clean.toLowerCase())) {
          allergyWarning =
              'CẢNH BÁO DỊ ỨNG: Hồ sơ y tế ghi nhận bạn dị ứng "$clean". Tuyệt đối không sử dụng!';
          break;
        }
      }
    }

    if (lower.contains('chảy máu thành tia') ||
        lower.contains('khó thở') ||
        lower.contains('sốc phản vệ') ||
        lower.contains('đau thắt ngực')) {
      return SoloCareMessage(
        role: 'assistant',
        mode: mode,
        timestamp: DateTime.now(),
        triageLevel: 'RED_CALL_115_NOW',
        triageTitle: '🔴 NGUY KỊCH — GỌI 115 NGAY',
        allergyWarning: allergyWarning,
        suggest115: true,
        suggestBreathing: true,
        isEmergencyTrigger: true,
        careChecklist: const [
          'Bấm nút GỌI 115 màu đỏ ngay lập tức',
          'Mở chốt cửa chính nếu còn sức để cứu hộ vào',
          'Ép trực tiếp gạc sạch nếu đang chảy máu nhiều',
        ],
        followUpSuggestions: const [
          'Hướng dẫn cầm máu trong lúc chờ 115',
          'Giúp mình hít thở bình tĩnh lại',
        ],
        content:
            '🚨 Đây là dấu hiệu NGUY KỊCH! Hãy bấm nút GỌI 115 ngay lập tức và giữ tư thế an toàn. Mình vẫn ở đây đồng hành cùng bạn trong lúc chờ cứu hộ.',
      );
    }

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
          careChecklist: const [
            'Xả nước mát sạch liên tục 15–20 phút (không dùng đá)',
            'Tháo nhẫn, đồng hồ trước khi sưng nề',
            'Không chọc vỡ bọng nước, băng lỏng bằng gạc sạch',
          ],
          followUpSuggestions: const [
            'Vết bỏng nổi bọng nước thì làm sao?',
            'Dấu hiệu vết bỏng bị nhiễm trùng?',
          ],
          content:
              '🔥 HƯỚNG DẪN SƠ CỨU BỎNG${hasImage ? ' (đã tiếp nhận ảnh vết thương)' : ''}:\n'
              '1. Xả nhẹ dưới vòi nước mát sạch 15–20 phút (TUYỆT ĐỐI KHÔNG bôi kem đánh răng hay chườm đá).\n'
              '2. Tháo nhẹ trang sức trước khi sưng nề.\n'
              '3. Không làm vỡ bọng nước, che phủ bằng gạc vô khuẩn sạch.\n'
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
        careChecklist: const [
          'Ép gạc sạch trực tiếp 5–10 phút để cầm máu',
          'Rửa sạch bằng nước muối sinh lý NaCl 0.9%',
          'Sát khuẩn Povidone Iodine & băng gạc vô khuẩn',
        ],
        followUpSuggestions: const [
          'Vết cắt do kim loại có cần tiêm uốn ván không?',
          'Bao lâu nên thay băng một lần?',
          'Vết thương đang sưng đỏ và đau hơn',
        ],
        content:
            '🩹 HƯỚNG DẪN SƠ CỨU VẾT THƯƠNG${hasImage ? ' (đã tiếp nhận ảnh vết thương)' : ''}:\n'
            '1. Dùng gạc sạch ép trực tiếp lên vết thương 5–10 phút để cầm máu.\n'
            '2. Rửa sạch bằng nước muối sinh lý 0.9% hoặc nước sạch dịu nhẹ.\n'
            '3. Sát khuẩn quanh mép bằng Povidone Iodine và dán băng vô khuẩn.\n'
            '⚠️ Nếu máu chảy thành tia, vết cắt sâu > 1cm hoặc không cầm sau 15 phút: Gọi ngay 115!',
      );
    }

    if (mode == SoloCareMode.medication || lower.contains('thuốc') || lower.contains('sốt')) {
      return SoloCareMessage(
        role: 'assistant',
        mode: SoloCareMode.medication,
        timestamp: DateTime.now(),
        triageLevel: allergyWarning.isNotEmpty ? 'YELLOW_SEE_DOCTOR_24H' : 'GREEN_HOME_CARE',
        triageTitle: allergyWarning.isNotEmpty
            ? '🟡 Cảnh báo xung đột dị ứng'
            : '🟢 Hướng dẫn an toàn thuốc không kê đơn',
        allergyWarning: allergyWarning,
        careChecklist: const [
          'Đọc kỹ thành phần hoạt chất trên vỉ thuốc',
          'Uống nhiều nước ấm / Oresol nếu sốt hoặc mất nước',
        ],
        followUpSuggestions: const [
          'Thuốc giảm đau nào không kỵ dị ứng của tôi?',
          'Sốt bao nhiêu độ thì cần đi khám?',
        ],
        content:
            '💊 TƯ VẤN THUỐC AN TOÀN:\n'
            '• Hồ sơ dị ứng đang đối chiếu: ${allergies.isNotEmpty ? allergies : 'Chưa khai báo'}.\n'
            '• Hạ sốt / giảm đau nhẹ thông thường: Paracetamol 500mg (cách nhau 4–6h nếu không dị ứng).\n'
            '• Không dùng đồng thời 2 thuốc cảm cúm đều chứa Paracetamol.',
      );
    }

    return SoloCareMessage(
      role: 'assistant',
      mode: SoloCareMode.companion,
      timestamp: DateTime.now(),
      suggestBreathing: true,
      followUpSuggestions: const [
        'Mình muốn kể chuyện hôm nay làm mình mệt',
        'Cùng mình tập thở 4-7-8 hạ nhịp tim',
        'Gợi ý bài tập neo giác quan 5-4-3-2-1',
      ],
      content:
          '🫂 Mình đang ở đây lắng nghe bạn đây. Sống một mình đôi lúc mệt mỏi hoặc chênh vênh là điều hoàn toàn bình thường — bạn cứ chia sẻ thoải mái bất cứ điều gì đang nghĩ trong lòng, hoặc bấm bài thở 4-7-8 / 5-4-3-2-1 bên dưới để thư giãn cùng mình nhé.',
    );
  }
}
