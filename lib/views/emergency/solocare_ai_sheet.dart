import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_theme.dart';
import '../../core/constants.dart';
import '../../core/providers/app_provider.dart';
import '../../core/widgets/top_toast.dart';
import '../../services/ai_solocare_service.dart';
import '../../services/api_service.dart';
import '../../services/native_alarm_bridge.dart';
import '../../services/solocare_voice_service.dart';
import '../../services/watch_sync_manager.dart';
import 'widgets/solocare_action_executor.dart';
import 'widgets/solocare_markdown_text.dart';

/// Nhóm 30 — Trợ lý AI SoloCare 3.0:
/// - Giao diện Sáng/Tối tự thích ứng (không còn ép Dark Mode ban ngày), mở rộng toàn màn hình.
/// - 4 Chế độ: 💬 Tâm sự | 🩹 Sơ cứu & Ảnh | 💊 Thuốc & Dị ứng | ✨ Trợ lý Điều khiển App.
/// - Render Markdown sạch (0 ký tự `**` thô), Interactive Action Cards 1 chạm, Giọng nói STT & TTS Native.
class SoloCareAiSheet extends StatefulWidget {
  const SoloCareAiSheet({
    super.key,
    this.initialMode = SoloCareMode.companion,
    this.initialPrompt,
    this.activeTab = 'home',
    this.fullScreen = false,
  });

  final SoloCareMode initialMode;
  final String? initialPrompt;
  final String activeTab;
  final bool fullScreen;

  static Future<void> show(
    BuildContext context, {
    SoloCareMode initialMode = SoloCareMode.companion,
    String? initialPrompt,
    String activeTab = 'home',
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => SoloCareAiSheet(
        initialMode: initialMode,
        initialPrompt: initialPrompt,
        activeTab: activeTab,
      ),
    );
  }

  @override
  State<SoloCareAiSheet> createState() => _SoloCareAiSheetState();
}

class _SoloCareAiSheetState extends State<SoloCareAiSheet> with SingleTickerProviderStateMixin {
  static const String _checkedStepsPrefsKey = 'safesolo_solocare_checked_steps_v1';

  final TextEditingController _textController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final ImagePicker _picker = ImagePicker();

  final List<SoloCareMessage> _messages = [];
  final Set<String> _checkedSteps = {};
  final Set<String> _executedActionKeys = {};

  late SoloCareMode _activeMode;
  String? _pendingImagePath;
  bool _isLoading = false;
  bool _isExpanded = false;
  bool _isVoiceListening = false;
  String? _lastFailedPrompt;

  // Bài tập thở 4-7-8
  bool _isBreathingActive = false;
  int _breathingPhase = 0; // 0: Hít (4s), 1: Giữ (7s), 2: Thở (8s)
  int _breathingCountdown = 4;
  Timer? _breathingTimer;

  // Bài tập Neo giác quan 5-4-3-2-1
  bool _isGroundingActive = false;
  int _groundingStep = 0;
  static const List<Map<String, String>> _groundingSteps = [
    {'count': '5', 'sense': 'NHÌN THẤY', 'prompt': 'Nhìn quanh phòng và gọi tên 5 vật dụng bạn đang thấy lúc này.'},
    {'count': '4', 'sense': 'CHẠM ĐƯỢC', 'prompt': 'Cảm nhận 4 bề mặt quanh bạn (áo, ghế, mặt bàn, hơi ấm bàn tay).'},
    {'count': '3', 'sense': 'NGHE THẤY', 'prompt': 'Lắng nghe 3 âm thanh nhỏ xung quanh (tiếng quạt, gió, tiếng thở).'},
    {'count': '2', 'sense': 'NGỬI THẤY', 'prompt': 'Chú ý 2 mùi hương dịu nhẹ quanh bạn (xà phòng, trà, không khí mát).'},
    {'count': '1', 'sense': 'ĐIỀU BÌNH AN', 'prompt': 'Nghĩ về 1 điều tử tế bạn dành cho bản thân tối nay. Bạn đang an toàn 💚'},
  ];

  late final AnimationController _pulseController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..repeat(reverse: true);

  void _onVoiceStateChanged() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    _activeMode = widget.initialMode;
    _isExpanded = widget.fullScreen;
    SoloCareVoiceService.instance.ensureBound();
    SoloCareVoiceService.instance.addListener(_onVoiceStateChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _loadCheckedSteps();
      await _initConversation();
      unawaited(SoloCareVoiceService.instance.refreshAvailableVoices());
      if (widget.initialPrompt != null && widget.initialPrompt!.trim().isNotEmpty && mounted) {
        await _handleSendMessage(widget.initialPrompt!.trim());
      }
    });
  }

  @override
  void dispose() {
    SoloCareVoiceService.instance.removeListener(_onVoiceStateChanged);
    _textController.dispose();
    _scrollController.dispose();
    _breathingTimer?.cancel();
    _pulseController.dispose();
    if (!WatchSyncManager.kIsTesting) {
      SoloCareVoiceService.instance.stop();
    }
    super.dispose();
  }

  Future<void> _loadCheckedSteps() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getStringList(_checkedStepsPrefsKey);
      if (saved != null && mounted) {
        setState(() => _checkedSteps.addAll(saved));
      }
    } catch (_) {}
  }

  Future<void> _saveCheckedSteps() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = _checkedSteps.toList();
      final trimmed = list.length > 80 ? list.sublist(list.length - 80) : list;
      await prefs.setStringList(_checkedStepsPrefsKey, trimmed);
    } catch (_) {}
  }

  Future<void> _initConversation() async {
    final app = context.read<AppProvider>();
    final proactive = SoloCareAiService.instance.buildProactivePrompt(
      app,
      activeTab: widget.activeTab,
    );
    final med = app.medical;
    final allergyNote = med.allergies.trim().isNotEmpty
        ? '\n🛡️ *Đã nạp hồ sơ dị ứng thật:* **${med.allergies}** (tự động cảnh báo đỏ nếu xung đột thuốc).'
        : '';

    List<SoloCareMessage> loaded = [];
    if (!WatchSyncManager.kIsTesting) {
      loaded = await SoloCareAiService.instance.loadHistory(app.user?.id);
    }
    if (!mounted) return;

    setState(() {
      _messages.clear();
      if (loaded.isNotEmpty) {
        _messages.addAll(loaded);
      } else {
        _messages.add(
          SoloCareMessage(
            role: 'assistant',
            mode: _activeMode,
            voiceProfile: app.aiPersonaStyle == 'FUNNY_FRIENDLY' ? 'CHEERFUL_COMPANION' : 'GENERAL_CARE',
            personaStyle: app.aiPersonaStyle,
            moodTone: app.aiPersonaStyle == 'FUNNY_FRIENDLY' ? 'CHEERFUL_PLAYFUL' : 'WARM_EMPATHETIC',
            spokenScript: '${proactive.greeting} ${proactive.subtitle}',
            content: '${proactive.greeting}\n\n${proactive.subtitle}\n\n'
                '- 😄 **Tâm sự & Giải trí vui vẻ**: Kể chuyện cười, gợi ý món ăn 15p, nghe nhạc chill, đỡ cô đơn.\n'
                '- 📱 **Thông thạo 100% SafeSolo**: Hướng dẫn & mở nhanh SafeFeed (Nhạc·Video·Nấu ăn·Tin), Kết bạn QR/SafeID, Cảm biến té ngã 5 tầng, Watch 5, Két Break-Glass.\n'
                '- 🩹 **Sơ cứu & Thuốc chuẩn y khoa**: Tự động tắt hài hước khi gặp sự cố, đối chiếu dị ứng DrugShield & gọi 115.$allergyNote',
            timestamp: DateTime.now(),
            actions: _welcomeActionsForContext(),
            followUpSuggestions: proactive.starters.map((s) => s['prompt']!).take(3).toList(),
          ),
        );
      }
    });
    _scrollToBottom();
  }

  List<SoloCareUiAction> _welcomeActionsForContext() {
    if (_activeMode == SoloCareMode.copilot ||
        widget.activeTab == 'settings' ||
        widget.activeTab == 'Cài đặt') {
      return const [
        SoloCareUiAction(
          type: 'CHECK_IN_NOW',
          label: 'Điểm danh an toàn ngay',
          subtitle: 'Báo bình an & làm mới đồng hồ đếm ngược',
        ),
        SoloCareUiAction(
          type: 'OPEN_RINGTONE_SETTINGS',
          label: 'Chọn nhạc chuông điểm danh',
          subtitle: 'Nghe thử & chọn nhạc từ máy',
        ),
      ];
    }
    if (widget.activeTab == 'heroes' || widget.activeTab == 'Hiệp sĩ') {
      return const [
        SoloCareUiAction(
          type: 'OPEN_CPR_COACH',
          label: 'Mở CPR Coach (110 nhịp/phút)',
          subtitle: 'Hỗ trợ ép tim chuẩn cấp cứu',
        ),
        SoloCareUiAction(
          type: 'OPEN_SAFEPOINTS_MAP',
          label: 'Tìm trạm AED & Bệnh viện gần nhất',
          subtitle: 'Xem bản đồ điểm sơ cứu quanh bạn',
        ),
      ];
    }
    return const [];
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    });
  }

  Color get _modeAccent {
    switch (_activeMode) {
      case SoloCareMode.companion:
        return const Color(0xFF7C3AED); // Warm soothing violet
      case SoloCareMode.wound:
        return const Color(0xFF059669); // Medical emerald
      case SoloCareMode.medication:
        return const Color(0xFFD97706); // Amber pill shield
      case SoloCareMode.copilot:
        return const Color(0xFF0284C7); // Crisp SafeSolo teal-blue
    }
  }

  Future<void> _pickWoundPhoto() async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sheetBg = isDark ? const Color(0xFF0F172A) : Colors.white;
    final titleColor = isDark ? Colors.white : AppColors.textPrimary;
    final subColor = isDark ? Colors.white60 : AppColors.textSecondary;

    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      isScrollControlled: true,
      backgroundColor: sheetBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => SafeArea(
        child: Wrap(
          children: [
            ListTile(
              title: Text(
                'Đính kèm ảnh vết thương để SoloCare phân tích',
                style: TextStyle(color: titleColor, fontWeight: FontWeight.w800, fontSize: 14),
              ),
              subtitle: Text(
                'Ảnh chỉ dùng hỗ trợ sơ cứu ban đầu, không thay thế khám bác sĩ trực tiếp.',
                style: TextStyle(color: subColor, fontSize: 11.5),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.camera_alt_rounded, color: Color(0xFF10B981)),
              title: Text('Chụp ảnh vết thương (Camera)', style: TextStyle(color: titleColor)),
              onTap: () => Navigator.pop(ctx, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_rounded, color: Color(0xFF0284C7)),
              title: Text('Chọn ảnh từ thư viện', style: TextStyle(color: titleColor)),
              onTap: () => Navigator.pop(ctx, ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (source == null || !mounted) return;

    final file = await _picker.pickImage(
      source: source,
      imageQuality: 70,
      maxWidth: 1024,
    );
    if (file != null && mounted) {
      setState(() {
        _pendingImagePath = file.path;
        _activeMode = SoloCareMode.wound;
      });
    }
  }

  Future<void> _startVoiceInput() async {
    if (_isLoading || _isVoiceListening) return;
    HapticFeedback.selectionClick();
    final app = context.read<AppProvider>();
    final langTag = app.language.name == 'en' ? 'en-US' : 'vi-VN';

    setState(() => _isVoiceListening = true);
    final res = await NativeAlarmBridge.instance.startVoiceDictation(
      language: langTag,
    );
    if (!mounted) return;
    setState(() => _isVoiceListening = false);

    final transcript = (res['text'] ?? '').toString().trim();
    if (res['ok'] == true && transcript.isNotEmpty) {
      _textController.text = transcript;
      _textController.selection = TextSelection.fromPosition(
        TextPosition(offset: _textController.text.length),
      );
      await _handleSendMessage(transcript);
    } else {
      TopToast.show(
        context,
        message: 'Chưa nhận được giọng nói — bạn có thể thử lại hoặc nhập trực tiếp.',
        icon: Icons.mic_none_rounded,
      );
    }
  }

  Future<void> _toggleSpeakMessage(SoloCareMessage message, String msgKey) async {
    final voiceSvc = SoloCareVoiceService.instance;
    if (voiceSvc.isSpeaking && voiceSvc.speakingMessageKey == msgKey) {
      await voiceSvc.stop();
      return;
    }

    final app = context.read<AppProvider>();
    final langTag = app.language.name == 'en' ? 'en-US' : 'vi-VN';
    final ok = await voiceSvc.speakMessage(
      message,
      messageKey: msgKey,
      language: langTag,
    );
    if (!mounted) return;
    if (!ok) {
      TopToast.show(
        context,
        message: 'Đọc giọng nói khả dụng trên thiết bị Android thật.',
        icon: Icons.volume_up_rounded,
      );
    }
  }

  Future<void> _openVoiceStudioSheet() async {
    final voiceSvc = SoloCareVoiceService.instance;
    unawaited(voiceSvc.refreshAvailableVoices());
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => AnimatedBuilder(
        animation: voiceSvc,
        builder: (ctx, _) {
          final isDark = Theme.of(ctx).brightness == Brightness.dark;
          final sheetBg = isDark ? const Color(0xFF0F172A) : Colors.white;
          final cardBg = isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC);
          final borderCol = isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
          final textPri = isDark ? Colors.white : AppColors.textPrimary;
          final textSec = isDark ? Colors.white70 : AppColors.textSecondary;

          return SafeArea(
            top: false,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.84),
              child: Container(
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 22),
                decoration: BoxDecoration(
                  color: sheetBg,
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
                ),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Center(
                        child: Container(
                          width: 42,
                          height: 4,
                          decoration: BoxDecoration(
                            color: borderCol,
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: const Color(0xFF10B981).withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Icon(Icons.record_voice_over_rounded, color: Color(0xFF10B981), size: 22),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Giọng Đọc Ngữ Cảnh Chuyên Môn',
                                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: textPri),
                                ),
                                Text(
                                  'Tự chỉnh tốc độ, ngữ điệu y khoa & phát âm thuật ngữ chuẩn',
                                  style: TextStyle(fontSize: 11.5, color: textSec),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Text('Tốc độ đọc:', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: textPri)),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final opt in const [
                            (0.85, 'Chậm (0.85x)'),
                            (1.0, 'Chuẩn (1.0x)'),
                            (1.15, 'Nhanh (1.15x)'),
                          ])
                            ChoiceChip(
                              label: Text(opt.$2),
                              selected: (voiceSvc.speedMultiplier - opt.$1).abs() < 0.04,
                              backgroundColor: cardBg,
                              selectedColor: const Color(0xFF10B981).withValues(alpha: 0.2),
                              labelStyle: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: (voiceSvc.speedMultiplier - opt.$1).abs() < 0.04
                                    ? const Color(0xFF10B981)
                                    : textPri,
                              ),
                              onSelected: (_) => voiceSvc.setSpeedMultiplier(opt.$1),
                            ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Text('Phong cách giọng đọc theo ngữ cảnh:', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: textPri)),
                      const SizedBox(height: 8),
                      _voiceProfileTile(
                        title: 'Tự động theo ngữ cảnh AI (Khuyến nghị)',
                        subtitle: 'Vui vẻ tươi sáng khi trò chuyện & tư vấn app · Tự đổi nghiêm túc khi Sơ cứu / 115 / DrugShield',
                        icon: Icons.auto_awesome_rounded,
                        color: const Color(0xFF10B981),
                        selected: voiceSvc.manualProfileOverride == null,
                        cardBg: cardBg,
                        borderCol: borderCol,
                        textPri: textPri,
                        textSec: textSec,
                        onTap: () => voiceSvc.setManualProfileOverride(null),
                      ),
                      const SizedBox(height: 6),
                      for (final p in SoloCareVoiceProfile.values) ...[
                        _voiceProfileTile(
                          title: p.labelVi,
                          subtitle: p.descriptionVi,
                          icon: p.icon,
                          color: p.accentColor,
                          selected: voiceSvc.manualProfileOverride == p,
                          cardBg: cardBg,
                          borderCol: borderCol,
                          textPri: textPri,
                          textSec: textSec,
                          onTap: () => voiceSvc.setManualProfileOverride(p),
                        ),
                        const SizedBox(height: 6),
                      ],
                      if (voiceSvc.availableVoices.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Text('Giọng tiếng Việt trên thiết bị:', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: textPri)),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            ChoiceChip(
                              label: const Text('Mặc định tốt nhất'),
                              selected: voiceSvc.selectedVoiceName == null,
                              backgroundColor: cardBg,
                              selectedColor: const Color(0xFF0284C7).withValues(alpha: 0.2),
                              labelStyle: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: voiceSvc.selectedVoiceName == null ? const Color(0xFF0284C7) : textPri,
                              ),
                              onSelected: (_) => voiceSvc.setSelectedVoiceName(null),
                            ),
                            for (final v in voiceSvc.availableVoices.take(6))
                              ChoiceChip(
                                label: Text((v['label'] ?? v['name'] ?? 'Voice').toString()),
                                selected: voiceSvc.selectedVoiceName == v['name']?.toString(),
                                backgroundColor: cardBg,
                                selectedColor: const Color(0xFF0284C7).withValues(alpha: 0.2),
                                labelStyle: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: voiceSvc.selectedVoiceName == v['name']?.toString()
                                      ? const Color(0xFF0284C7)
                                      : textPri,
                                ),
                                onSelected: (_) => voiceSvc.setSelectedVoiceName(v['name']?.toString()),
                              ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 14),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          key: const Key('solocare_voice_preview_btn'),
                          onPressed: () {
                            final app = context.read<AppProvider>();
                            final profile = voiceSvc.manualProfileOverride ??
                                (app.aiPersonaStyle == 'FUNNY_FRIENDLY'
                                    ? SoloCareVoiceProfile.cheerfulCompanion
                                    : SoloCareVoiceProfile.clinicalFirstAid);
                            final previewText = profile == SoloCareVoiceProfile.cheerfulCompanion
                                ? 'Hê lô bạn hiền! Đây là giọng đọc vui vẻ tươi sáng của SoloCare AI bốn chấm không nè! Hôm nay bạn muốn dạo Sếp Phít nấu món gì ngon hay kể chuyện cười xả stress nào?'
                                : 'Xin chào, đây là giọng đọc ngữ cảnh ${profile.labelVi} của trợ lý SoloCare AI. Khi có dấu hiệu nguy kịch, hãy gọi ngay 115.';
                            voiceSvc.speakClinicalCue(
                              previewText,
                              profile: profile,
                              keyTag: 'voice_preview',
                            );
                          },
                          icon: const Icon(Icons.play_arrow_rounded, size: 18),
                          label: const Text('Nghe thử giọng đọc hiện tại'),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          color: cardBg,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: borderCol),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.psychology_alt_rounded, color: Color(0xFF7C3AED), size: 20),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Trí nhớ hội thoại SoloCare (PDPD)',
                                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: textPri),
                                  ),
                                  Text(
                                    'Ghi nhớ biệt danh & sở thích trò chuyện (không lưu PIN/mật khẩu)',
                                    style: TextStyle(fontSize: 10.5, color: textSec),
                                  ),
                                ],
                              ),
                            ),
                            TextButton(
                              key: const Key('solocare_clear_memory_btn'),
                              onPressed: () async {
                                final uid = context.read<AppProvider>().user?.id;
                                if (uid != null && uid.isNotEmpty && !WatchSyncManager.kIsTesting) {
                                  try {
                                    await ApiService.instance.clearSoloCareMemory(uid);
                                  } catch (_) {}
                                }
                                if (ctx.mounted) {
                                  Navigator.pop(ctx);
                                }
                                if (mounted) {
                                  TopToast.show(
                                    context,
                                    message: 'Đã xóa trí nhớ hội thoại cá nhân của SoloCare AI.',
                                    icon: Icons.cleaning_services_rounded,
                                  );
                                }
                              },
                              child: const Text(
                                'Xóa nhớ',
                                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: Color(0xFFEF4444)),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _voiceProfileTile({
    required String title,
    required String subtitle,
    required IconData icon,
    required Color color,
    required bool selected,
    required Color cardBg,
    required Color borderCol,
    required Color textPri,
    required Color textSec,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: selected ? color.withValues(alpha: 0.14) : cardBg,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: selected ? color : borderCol, width: selected ? 1.4 : 1),
        ),
        child: Row(
          children: [
            Icon(icon, color: color, size: 18),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: selected ? color : textPri)),
                  Text(subtitle, style: TextStyle(fontSize: 11, color: textSec)),
                ],
              ),
            ),
            if (selected) Icon(Icons.check_circle_rounded, color: color, size: 18),
          ],
        ),
      ),
    );
  }

  Future<void> _executeAction(SoloCareUiAction action, String actionKey) async {
    final result = await SoloCareActionExecutor.execute(
      context,
      action,
      onCloseSheet: () {
        if (mounted && !widget.fullScreen && Navigator.canPop(context)) {
          Navigator.pop(context);
        }
      },
      onStartBreathing: () {
        if (mounted && !_isBreathingActive) {
          _toggleBreathingExercise();
        }
      },
    );
    if (!mounted) return;
    if (result.executed) {
      setState(() => _executedActionKeys.add(actionKey));
    } else if (result.feedback.isNotEmpty) {
      TopToast.show(
        context,
        message: result.feedback,
        icon: Icons.info_outline_rounded,
      );
    }
  }

  Future<void> _handleSendMessage([String? quickText]) async {
    final rawText = quickText ?? _textController.text.trim();
    final attachedPath = _pendingImagePath;
    if (rawText.isEmpty && attachedPath == null) return;
    if (_isLoading) return;

    final effectiveText = rawText.isNotEmpty
        ? rawText
        : 'Nhờ SoloCare xem giúp vết thương trong ảnh này và hướng dẫn sơ cứu an toàn.';

    _textController.clear();
    setState(() {
      _pendingImagePath = null;
      _lastFailedPrompt = null;
      _messages.add(
        SoloCareMessage(
          role: 'user',
          mode: _activeMode,
          content: effectiveText,
          imagePath: attachedPath,
          timestamp: DateTime.now(),
        ),
      );
      _isLoading = true;
    });
    _scrollToBottom();

    try {
      final app = context.read<AppProvider>();
      final aiReply = await SoloCareAiService.instance.askSoloCareRich(
        prompt: effectiveText,
        appProvider: app,
        history: _messages,
        mode: _activeMode,
        imagePath: attachedPath,
        activeTab: widget.activeTab,
      );

      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _messages.add(aiReply);
      });
      _scrollToBottom();

      // Auto-speak AI reply with contextual clinical voice if user enabled hands-free TTS
      if (app.aiAutoSpeakEnabled && !WatchSyncManager.kIsTesting) {
        final langTag = app.language.name == 'en' ? 'en-US' : 'vi-VN';
        final msgKey = '${aiReply.timestamp.millisecondsSinceEpoch}:${aiReply.content.hashCode}';
        await SoloCareVoiceService.instance.speakMessage(
          aiReply,
          messageKey: msgKey,
          language: langTag,
        );
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _lastFailedPrompt = effectiveText;
      });
    }
  }

  Future<void> _clearConversation() async {
    final userId = context.read<AppProvider>().user?.id;
    await SoloCareVoiceService.instance.stop();
    await SoloCareAiService.instance.clearHistory(userId);
    if (!mounted) return;
    setState(() {
      _messages.clear();
      _checkedSteps.clear();
      _executedActionKeys.clear();
    });
    await _saveCheckedSteps();
    await _initConversation();
  }

  void _toggleBreathingExercise() {
    setState(() {
      _isBreathingActive = !_isBreathingActive;
      if (_isBreathingActive) {
        _isGroundingActive = false;
        _breathingPhase = 0;
        _breathingCountdown = 4;
        _startBreathingLoop();
      } else {
        _breathingTimer?.cancel();
      }
    });
  }

  void _toggleGroundingExercise() {
    setState(() {
      _isGroundingActive = !_isGroundingActive;
      if (_isGroundingActive) {
        _isBreathingActive = false;
        _breathingTimer?.cancel();
        _groundingStep = 0;
      }
    });
  }

  void _speakBreathingPhaseCue(int phase) {
    if (WatchSyncManager.kIsTesting || !mounted) return;
    if (!context.read<AppProvider>().aiAutoSpeakEnabled) return;
    final cue = phase == 0
        ? 'Hít vào thật chậm qua mũi bốn giây.'
        : phase == 1
            ? 'Giữ nhẹ hơi thở bảy giây.'
            : 'Thở ra thật dài qua miệng tám giây.';
    SoloCareVoiceService.instance.speakClinicalCue(
      cue,
      profile: SoloCareVoiceProfile.calmReassurance,
      keyTag: 'breathing_478',
    );
  }

  void _startBreathingLoop() {
    _breathingTimer?.cancel();
    _speakBreathingPhaseCue(_breathingPhase);
    _breathingTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!_isBreathingActive || !mounted) {
        timer.cancel();
        return;
      }
      int? transitionedPhase;
      setState(() {
        if (_breathingCountdown > 1) {
          _breathingCountdown--;
        } else {
          if (_breathingPhase == 0) {
            _breathingPhase = 1;
            _breathingCountdown = 7;
          } else if (_breathingPhase == 1) {
            _breathingPhase = 2;
            _breathingCountdown = 8;
          } else {
            _breathingPhase = 0;
            _breathingCountdown = 4;
          }
          transitionedPhase = _breathingPhase;
        }
      });
      if (transitionedPhase != null) {
        _speakBreathingPhaseCue(transitionedPhase!);
      }
    });
  }

  Future<void> _call115() async {
    final uri = Uri(scheme: 'tel', path: '115');
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Gọi cấp cứu khẩn cấp: 115')),
        );
      }
    }
  }

  List<Map<String, String>> _modeQuickChips() {
    switch (_activeMode) {
      case SoloCareMode.companion:
        return const [
          {'label': '😄 Kể chuyện vui', 'prompt': 'Kể cho mình một câu chuyện cười hoặc đố vui thông minh đi!'},
          {'label': '🍳 Tối nay ăn gì?', 'prompt': 'Sống một mình tối nay nấu món gì nhanh 15 phút mà ngon, đăng lên SafeFeed được luôn?'},
          {'label': '🩹 Đứt tay chảy máu', 'prompt': 'Tôi vừa bị đứt tay chảy máu, hướng dẫn sơ cứu và băng bó an toàn giúp tôi.'},
          {'label': '🔥 Bỏng bô xe máy', 'prompt': 'Tôi bị bỏng bô xe máy đỏ rát, cần sơ cứu cấp tốc thế nào?'},
          {'label': '📱 SafeSolo có gì hay?', 'prompt': 'Giới thiệu tất cả tính năng hay của SafeSolo và mạng xã hội SafeFeed đi!'},
          {'label': '🎵 Gợi ý nhạc chill', 'prompt': 'Gợi ý nhạc chill vừa nấu ăn vừa nghe và chia sẻ lên SafeFeed nhé!'},
          {'label': '🌙 Đêm nay khó ngủ quá', 'prompt': 'Khuya rồi mình vẫn chưa ngủ được, ở một mình hơi trống trải. Trò chuyện cùng mình chút nhé?'},
        ];
      case SoloCareMode.wound:
        return const [
          {'label': '🩹 Đứt tay chảy máu', 'prompt': 'Tôi vừa bị đứt tay chảy máu, hướng dẫn sơ cứu và băng bó an toàn giúp tôi.'},
          {'label': '🔥 Bỏng bô xe máy', 'prompt': 'Tôi bị bỏng bô xe máy đỏ rát, cần sơ cứu cấp tốc thế nào?'},
          {'label': '🐝 Ong / côn trùng đốt', 'prompt': 'Tôi bị ong/côn trùng cắn sưng tấy, cần theo dõi và xử lý ra sao?'},
          {'label': '⚠️ Vết thương sưng đỏ có mủ', 'prompt': 'Vết thương của tôi đang sưng nóng đỏ và có dịch đục, có bị nhiễm trùng không?'},
        ];
      case SoloCareMode.medication:
        return const [
          {'label': '🌡️ Sốt & đau đầu', 'prompt': 'Tôi bị sốt và đau đầu, với hồ sơ dị ứng của tôi thì nên uống thuốc gì an toàn?'},
          {'label': '🤢 Đau bụng / tiêu hóa', 'prompt': 'Tôi bị đau bụng âm ỉ, nên uống Oresol hay thuốc gì không kê đơn?'},
          {'label': '🛡️ Kiểm tra thuốc kỵ dị ứng', 'prompt': 'Hãy nhắc lại danh sách dị ứng trong hồ sơ của tôi và những nhóm thuốc tôi cần tránh.'},
        ];
      case SoloCareMode.copilot:
        return const [
          {'label': '🎵 Mở SafeFeed (Nhạc·Nấu ăn)', 'prompt': 'Hướng dẫn dùng mạng xã hội mini SafeFeed và mở bảng tin giúp mình'},
          {'label': '🛡️ Cảm biến té ngã 5 tầng', 'prompt': 'Vì sao trước kia lắc nhẹ điện thoại hay báo té ngã và cách chỉnh độ nhạy lắc?'},
          {'label': '🤝 Kết bạn QR / SafeID', 'prompt': 'Vì sao phải kết bạn mới gọi được SafeCall và cách kết bạn QR/SafeID?'},
          {'label': '✅ Điểm danh ngay', 'prompt': 'Điểm danh an toàn giúp mình ngay nhé'},
          {'label': '⏱️ Chu kỳ 12 giờ', 'prompt': 'Đổi chu kỳ điểm danh sang 12 giờ'},
          {'label': '🏥 Tìm trạm AED', 'prompt': 'Mở bản đồ trạm AED và bệnh viện gần nhất'},
        ];
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final provider = context.watch<AppProvider>();
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final screenHeight = MediaQuery.of(context).size.height;
    final accent = _modeAccent;

    // Adaptive surface tokens
    final sheetBg = isDark ? const Color(0xFF0B1329) : const Color(0xFFF8FAFC);
    final headerBg = isDark ? const Color(0xFF0F172A) : Colors.white;
    final borderColor = isDark ? Colors.white12 : const Color(0xFFE2E8F0);
    final textPrimary = isDark ? Colors.white : AppColors.textPrimary;
    final textSecondary = isDark ? Colors.white60 : AppColors.textSecondary;
    final surfaceCard = isDark ? const Color(0xFF1E293B) : Colors.white;

    final container = Container(
      height: widget.fullScreen
          ? screenHeight
          : screenHeight * (_isExpanded ? 0.96 : 0.90),
      decoration: BoxDecoration(
        color: sheetBg,
        borderRadius: widget.fullScreen
            ? BorderRadius.zero
            : const BorderRadius.vertical(top: Radius.circular(28)),
        boxShadow: widget.fullScreen
            ? null
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.55 : 0.16),
                  blurRadius: 24,
                  offset: const Offset(0, -6),
                ),
              ],
      ),
      child: SafeArea(
        top: widget.fullScreen,
        bottom: false,
        child: Column(
          children: [
            // Drag Handle (only in bottom-sheet mode)
            if (!widget.fullScreen)
              Container(
                margin: const EdgeInsets.only(top: 10, bottom: 4),
                width: 44,
                height: 4,
                decoration: BoxDecoration(
                  color: isDark ? Colors.white24 : const Color(0xFFCBD5E1),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),

            // Friendly Adaptive Header
            Container(
              padding: const EdgeInsets.fromLTRB(14, 6, 10, 8),
              decoration: BoxDecoration(
                color: headerBg,
                borderRadius: widget.fullScreen
                    ? BorderRadius.zero
                    : const BorderRadius.vertical(top: Radius.circular(28)),
                border: Border(bottom: BorderSide(color: borderColor)),
              ),
              child: Row(
                children: [
                  Stack(
                    alignment: Alignment.center,
                    children: [
                      ScaleTransition(
                        scale: Tween(begin: 0.92, end: 1.12).animate(_pulseController),
                        child: Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: accent.withValues(alpha: isDark ? 0.24 : 0.14),
                          ),
                        ),
                      ),
                      Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: LinearGradient(
                            colors: [accent, accent.withValues(alpha: 0.78)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                        ),
                        child: Icon(
                          _activeMode == SoloCareMode.companion
                              ? Icons.favorite_rounded
                              : _activeMode == SoloCareMode.wound
                                  ? Icons.healing_rounded
                                  : _activeMode == SoloCareMode.medication
                                      ? Icons.medication_rounded
                                      : Icons.auto_awesome_rounded,
                          color: Colors.white,
                          size: 18,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                'SoloCare AI',
                                style: TextStyle(
                                  color: textPrimary,
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w900,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: 5),
                            const Icon(Icons.verified_rounded, color: Color(0xFF10B981), size: 14),
                          ],
                        ),
                        Text(
                          'SoloCare AI 4.0 · Hiểu 100% app & giọng đọc vui vẻ',
                          style: TextStyle(color: textSecondary, fontSize: 10.5),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  // Auto-speak TTS toggle
                  IconButton(
                    key: const Key('solocare_autospeak_btn'),
                    tooltip: provider.aiAutoSpeakEnabled
                        ? 'Đang tự đọc giọng nói (nhấn để tắt)'
                        : 'Bật tự đọc câu trả lời AI (TTS)',
                    visualDensity: VisualDensity.compact,
                    icon: Icon(
                      provider.aiAutoSpeakEnabled
                          ? Icons.volume_up_rounded
                          : Icons.volume_off_outlined,
                      color: provider.aiAutoSpeakEnabled ? const Color(0xFF10B981) : textSecondary,
                      size: 20,
                    ),
                    onPressed: () {
                      final nextEnabled = !provider.aiAutoSpeakEnabled;
                      provider.setAiAutoSpeakEnabled(nextEnabled);
                      if (!nextEnabled) {
                        SoloCareVoiceService.instance.stop();
                      }
                    },
                  ),
                  if (!widget.fullScreen)
                    IconButton(
                      key: const Key('solocare_expand_btn'),
                      tooltip: _isExpanded ? 'Thu gọn' : 'Mở rộng toàn màn hình',
                      visualDensity: VisualDensity.compact,
                      icon: Icon(
                        _isExpanded ? Icons.close_fullscreen_rounded : Icons.open_in_full_rounded,
                        color: textSecondary,
                        size: 18,
                      ),
                      onPressed: () => setState(() => _isExpanded = !_isExpanded),
                    ),
                  IconButton(
                    key: const Key('solocare_clear_history_btn'),
                    tooltip: 'Cuộc trò chuyện mới',
                    visualDensity: VisualDensity.compact,
                    icon: Icon(Icons.delete_sweep_outlined, color: textSecondary, size: 20),
                    onPressed: _clearConversation,
                  ),
                  ElevatedButton.icon(
                    onPressed: _call115,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFDC2626),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                      minimumSize: Size.zero,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                      elevation: 0,
                    ),
                    icon: const Icon(Icons.emergency_rounded, size: 13),
                    label: const Text('115', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 11.5)),
                  ),
                  if (Navigator.canPop(context))
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      icon: Icon(Icons.close_rounded, color: textSecondary, size: 21),
                      onPressed: () => Navigator.pop(context),
                    ),
                ],
              ),
            ),

            // 4 Mode Tab Switcher (Tâm sự | Sơ cứu | Thuốc | Trợ lý App)
            Padding(
              key: const Key('solocare_mode_tabs'),
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              child: Row(
                children: SoloCareMode.values.map((m) {
                  final selected = _activeMode == m;
                  return Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2.5),
                      child: InkWell(
                        key: Key('solocare_mode_${m.name}'),
                        borderRadius: BorderRadius.circular(13),
                        onTap: () => setState(() => _activeMode = m),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 7.5, horizontal: 2),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: selected
                                ? accent.withValues(alpha: isDark ? 0.24 : 0.14)
                                : surfaceCard,
                            borderRadius: BorderRadius.circular(13),
                            border: Border.all(
                              color: selected ? accent : borderColor,
                              width: selected ? 1.4 : 1,
                            ),
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              m.labelVi,
                              style: TextStyle(
                                color: selected ? (isDark ? Colors.white : accent) : textSecondary,
                                fontSize: 11.5,
                                fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),

            // Persona Style Switcher Strip (Vui vẻ · Ấm áp · Chuyên gia) — Nhóm 47
            _buildPersonaStrip(provider, isDark, surfaceCard, borderColor, textSecondary),

            // Contextual Clinical Voice Control Bar (Ngữ cảnh giọng đọc chuyên môn + Tiến độ đọc trực tiếp)
            _buildClinicalVoiceBar(isDark, provider),

            // Wound Camera Callout Banner when in WOUND mode
            if (_activeMode == SoloCareMode.wound)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 4, 14, 2),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: _pickWoundPhoto,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF10B981).withValues(alpha: isDark ? 0.16 : 0.10),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.45)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.add_a_photo_rounded, color: Color(0xFF10B981), size: 18),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Chạm để chụp hoặc chọn ảnh vết thương — AI sẽ phân tầng mức độ & hướng dẫn sơ cứu',
                            style: TextStyle(
                              color: isDark ? const Color(0xFFD1FAE5) : const Color(0xFF065F46),
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

            if (_isBreathingActive) _buildBreathingWidget(isDark),
            if (_isGroundingActive) _buildGroundingWidget(isDark),

            // Mode-Aware Quick Chips
            SizedBox(
              height: 40,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                physics: const BouncingScrollPhysics(),
                children: _modeQuickChips()
                    .map((c) => _buildQuickChip(c['label']!, c['prompt']!, isDark, surfaceCard, borderColor, textPrimary))
                    .toList(),
              ),
            ),

            // Chat Messages List
            Expanded(
              child: ListView.builder(
                controller: _scrollController,
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 28),
                physics: const BouncingScrollPhysics(),
                itemCount: _messages.length,
                itemBuilder: (context, index) {
                  final message = _messages[index];
                  final isUser = message.role == 'user';
                  final isLatest = index == _messages.length - 1;
                  return _buildMessageBubble(message, isUser, isLatest, isDark);
                },
              ),
            ),

            // Animated Typing Indicator
            if (_isLoading) _buildTypingIndicator(isDark, accent, textSecondary),

            // Error Retry Strip
            if (_lastFailedPrompt != null && !_isLoading)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                child: Row(
                  children: [
                    const Icon(Icons.wifi_off_rounded, color: Color(0xFFEF4444), size: 15),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Kết nối tạm gián đoạn.',
                        style: TextStyle(color: textSecondary, fontSize: 11.5),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () => _handleSendMessage(_lastFailedPrompt),
                      icon: const Icon(Icons.refresh_rounded, size: 14),
                      label: const Text('Thử lại', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                    ),
                  ],
                ),
              ),

            // Wellness Toolbar: 4-7-8 Breathing + 5-4-3-2-1 Grounding
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _toolPill(
                      icon: Icons.air_rounded,
                      label: _isBreathingActive ? 'Tắt bài thở 4-7-8' : '🧘 Luyện thở 4-7-8 hạ nhịp tim',
                      active: _isBreathingActive,
                      color: const Color(0xFF059669),
                      isDark: isDark,
                      onTap: _toggleBreathingExercise,
                    ),
                    const SizedBox(width: 8),
                    _toolPill(
                      key: const Key('solocare_grounding_btn'),
                      icon: Icons.spa_outlined,
                      label: _isGroundingActive ? 'Tắt Neo 5-4-3-2-1' : '🌿 Neo giác quan 5-4-3-2-1',
                      active: _isGroundingActive,
                      color: const Color(0xFF7C3AED),
                      isDark: isDark,
                      onTap: _toggleGroundingExercise,
                    ),
                  ],
                ),
              ),
            ),

            // Attached Wound Photo Preview Bar
            if (_pendingImagePath != null)
              Container(
                margin: const EdgeInsets.fromLTRB(12, 2, 12, 4),
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: surfaceCard,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.6)),
                ),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: !kIsWeb
                          ? Image.file(File(_pendingImagePath!), width: 44, height: 44, fit: BoxFit.cover)
                          : const SizedBox(width: 44, height: 44, child: Icon(Icons.image)),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Đã đính kèm ảnh vết thương · Nhấn Gửi để AI phân tích',
                        style: TextStyle(color: textPrimary, fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                    ),
                    IconButton(
                      icon: Icon(Icons.close_rounded, color: textSecondary, size: 18),
                      onPressed: () => setState(() => _pendingImagePath = null),
                    ),
                  ],
                ),
              ),

            // Multimodal Composer Row (Photo + Voice Mic + Text Input + Send)
            Container(
              padding: EdgeInsets.fromLTRB(8, 6, 10, 10 + bottomInset),
              decoration: BoxDecoration(
                color: headerBg,
                border: Border(top: BorderSide(color: borderColor)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      IconButton(
                        key: const Key('solocare_attach_photo_btn'),
                        tooltip: 'Chụp / Chọn ảnh vết thương',
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.add_a_photo_outlined, color: Color(0xFF10B981), size: 21),
                        onPressed: _isLoading ? null : _pickWoundPhoto,
                      ),
                      IconButton(
                        key: const Key('solocare_voice_input_btn'),
                        tooltip: 'Nói với SoloCare AI (Giọng nói)',
                        visualDensity: VisualDensity.compact,
                        icon: Icon(
                          _isVoiceListening ? Icons.mic_rounded : Icons.mic_none_rounded,
                          color: _isVoiceListening ? const Color(0xFFEF4444) : accent,
                          size: 22,
                        ),
                        onPressed: _isLoading ? null : _startVoiceInput,
                      ),
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          decoration: BoxDecoration(
                            color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(22),
                            border: Border.all(color: borderColor),
                          ),
                          child: TextField(
                            key: const Key('solocare_input_field'),
                            controller: _textController,
                            style: TextStyle(color: textPrimary, fontSize: 13.5),
                            cursorColor: accent,
                            keyboardAppearance: isDark ? Brightness.dark : Brightness.light,
                            maxLines: 3,
                            minLines: 1,
                            textInputAction: TextInputAction.send,
                            onSubmitted: (_) => _handleSendMessage(),
                            decoration: InputDecoration(
                              hintText: _isVoiceListening
                                  ? 'Đang lắng nghe giọng nói của bạn...'
                                  : _activeMode == SoloCareMode.companion
                                      ? 'Kể mình nghe chuyện hôm nay hoặc hỏi bất cứ gì...'
                                      : _activeMode == SoloCareMode.wound
                                          ? 'Mô tả vết thương hoặc bấm icon máy ảnh...'
                                          : _activeMode == SoloCareMode.medication
                                              ? 'Nhập tên thuốc hoặc triệu chứng cần kiểm tra...'
                                              : 'Nhắn lệnh: điểm danh, đổi nhạc chuông, bật chế độ tối...',
                              hintStyle: TextStyle(
                                color: isDark ? Colors.white38 : const Color(0xFF94A3B8),
                                fontSize: 12.5,
                              ),
                              filled: false,
                              isDense: true,
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              disabledBorder: InputBorder.none,
                              contentPadding: const EdgeInsets.symmetric(vertical: 10),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: accent,
                        ),
                        child: IconButton(
                          key: const Key('solocare_send_btn'),
                          icon: const Icon(Icons.send_rounded, color: Colors.white, size: 18),
                          onPressed: _isLoading ? null : () => _handleSendMessage(),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Text(
                    'SoloCare AI hỗ trợ tâm sự, sơ cứu ban đầu & điều khiển nhanh, không thay thế bác sĩ. Nguy kịch gọi 115.',
                    style: TextStyle(
                      color: isDark ? Colors.white38 : const Color(0xFF94A3B8),
                      fontSize: 9.5,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );

    if (widget.fullScreen) {
      return Scaffold(body: container);
    }
    return container;
  }

  Widget _buildTypingIndicator(bool isDark, Color accent, Color textSecondary) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
      child: Row(
        children: [
          AnimatedBuilder(
            animation: _pulseController,
            builder: (context, _) {
              return Row(
                mainAxisSize: MainAxisSize.min,
                children: List.generate(3, (i) {
                  final phase = (_pulseController.value + i * 0.25) % 1.0;
                  final opacity = 0.35 + 0.65 * (1 - (phase - 0.5).abs() * 2);
                  return Container(
                    margin: const EdgeInsets.only(right: 4),
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: accent.withValues(alpha: opacity.clamp(0.25, 1.0)),
                    ),
                  );
                }),
              );
            },
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _activeMode == SoloCareMode.wound
                  ? 'SoloCare AI đang quan sát & phân tầng sơ cứu...'
                  : _activeMode == SoloCareMode.copilot
                      ? 'SoloCare AI đang chuẩn bị thao tác 1 chạm cho bạn...'
                      : 'SoloCare AI đang lắng nghe và soạn câu trả lời...',
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: textSecondary, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }

  Widget _toolPill({
    Key? key,
    required IconData icon,
    required String label,
    required bool active,
    required Color color,
    required bool isDark,
    required VoidCallback onTap,
  }) {
    return InkWell(
      key: key,
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5.5),
        decoration: BoxDecoration(
          color: active
              ? color.withValues(alpha: isDark ? 0.24 : 0.14)
              : (isDark ? Colors.white.withValues(alpha: 0.06) : Colors.white),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: active ? color : (isDark ? Colors.white12 : const Color(0xFFE2E8F0)),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: active ? color : (isDark ? Colors.white70 : AppColors.textSecondary)),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: active ? color : (isDark ? Colors.white70 : AppColors.textPrimary),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildQuickChip(
    String label,
    String prompt,
    bool isDark,
    Color surfaceCard,
    Color borderColor,
    Color textPrimary,
  ) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ActionChip(
        backgroundColor: surfaceCard,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: borderColor),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        label: Text(
          label,
          style: TextStyle(color: isDark ? Colors.white70 : textPrimary, fontSize: 11.5, fontWeight: FontWeight.w600),
        ),
        onPressed: () => _handleSendMessage(prompt),
      ),
    );
  }

  Widget _buildMessageBubble(SoloCareMessage message, bool isUser, bool isLatest, bool isDark) {
    final triageColor = switch (message.triageLevel) {
      'RED_CALL_115_NOW' => const Color(0xFFEF4444),
      'YELLOW_SEE_DOCTOR_24H' => const Color(0xFFD97706),
      'GREEN_HOME_CARE' => const Color(0xFF059669),
      _ => Colors.transparent,
    };

    final assistantBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final assistantText = isDark ? Colors.white : AppColors.textPrimary;
    final assistantBorder = isDark ? Colors.white12 : const Color(0xFFE2E8F0);
    final msgKey = '${message.timestamp.millisecondsSinceEpoch}:${message.content.hashCode}';
    final voiceSvc = SoloCareVoiceService.instance;
    final isSpeaking = voiceSvc.isSpeaking && voiceSvc.speakingMessageKey == msgKey;
    final msgVoiceProfile = voiceSvc.inferVoiceProfile(message);

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: isUser ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: isUser ? MainAxisAlignment.end : MainAxisAlignment.start,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!isUser)
                Container(
                  width: 28,
                  height: 28,
                  margin: const EdgeInsets.only(right: 8, top: 2),
                  decoration: BoxDecoration(shape: BoxShape.circle, color: _modeAccent),
                  child: const Icon(Icons.health_and_safety_rounded, color: Colors.white, size: 15),
                ),
              Flexible(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                  decoration: BoxDecoration(
                    color: isUser ? const Color(0xFF0284C7) : assistantBg,
                    borderRadius: BorderRadius.only(
                      topLeft: const Radius.circular(18),
                      topRight: const Radius.circular(18),
                      bottomLeft: Radius.circular(isUser ? 18 : 4),
                      bottomRight: Radius.circular(isUser ? 4 : 18),
                    ),
                    border: Border.all(
                      color: isUser
                          ? Colors.transparent
                          : (triageColor != Colors.transparent
                              ? triageColor.withValues(alpha: 0.55)
                              : assistantBorder),
                    ),
                    boxShadow: isDark
                        ? null
                        : [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.04),
                              blurRadius: 8,
                              offset: const Offset(0, 2),
                            ),
                          ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Attached Wound Photo inside bubble
                      if (message.imagePath != null && message.imagePath!.isNotEmpty && !kIsWeb)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: Image.file(
                              File(message.imagePath!),
                              height: 150,
                              width: double.infinity,
                              fit: BoxFit.cover,
                            ),
                          ),
                        )
                      else if (message.imageUrl != null && message.imageUrl!.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: Image.network(
                              AppConstants.resolveMediaUrl(message.imageUrl!),
                              height: 150,
                              width: double.infinity,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                            ),
                          ),
                        ),

                      // Triage Severity Banner (GREEN / YELLOW / RED)
                      if (!isUser && message.triageTitle.isNotEmpty && triageColor != Colors.transparent)
                        Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: triageColor.withValues(alpha: isDark ? 0.18 : 0.10),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: triageColor.withValues(alpha: 0.55)),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  message.triageTitle,
                                  style: TextStyle(
                                    color: triageColor,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              if (message.suggest115)
                                TextButton(
                                  onPressed: _call115,
                                  style: TextButton.styleFrom(
                                    backgroundColor: const Color(0xFFDC2626),
                                    foregroundColor: Colors.white,
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                    minimumSize: Size.zero,
                                  ),
                                  child: const Text('GỌI 115', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900)),
                                ),
                            ],
                          ),
                        ),

                      // Allergy Conflict Red Warning
                      if (!isUser && message.allergyWarning.isNotEmpty)
                        Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.all(9),
                          decoration: BoxDecoration(
                            color: isDark
                                ? const Color(0xFF7F1D1D).withValues(alpha: 0.55)
                                : const Color(0xFFFEF2F2),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: const Color(0xFFEF4444)),
                          ),
                          child: Text(
                            '⚠️ ${message.allergyWarning}',
                            style: TextStyle(
                              color: isDark ? const Color(0xFFFECACA) : const Color(0xFF991B1B),
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),

                      // Clinical Protocol Reference Badge
                      if (!isUser && message.protocolReference.isNotEmpty)
                        Container(
                          margin: const EdgeInsets.only(bottom: 7),
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: msgVoiceProfile.accentColor.withValues(alpha: isDark ? 0.18 : 0.09),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: msgVoiceProfile.accentColor.withValues(alpha: 0.35),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(msgVoiceProfile.icon, size: 13, color: msgVoiceProfile.accentColor),
                              const SizedBox(width: 5),
                              Flexible(
                                child: Text(
                                  message.protocolReference,
                                  style: TextStyle(
                                    color: msgVoiceProfile.accentColor,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),

                      // Clean Markdown Text Renderer (Zero raw `**`)
                      SoloCareMarkdownText(
                        text: message.content,
                        baseStyle: TextStyle(
                          color: isUser ? Colors.white : assistantText,
                          fontSize: 13.5,
                          height: 1.48,
                        ),
                        accentColor: isUser ? Colors.white : _modeAccent,
                      ),

                      // Clinical Contraindications ("TUYỆT ĐỐI KHÔNG LÀM") Callout
                      if (!isUser && message.contraindications.isNotEmpty)
                        Container(
                          margin: const EdgeInsets.only(top: 9),
                          padding: const EdgeInsets.all(9),
                          decoration: BoxDecoration(
                            color: isDark
                                ? const Color(0xFF7F1D1D).withValues(alpha: 0.36)
                                : const Color(0xFFFFF1F2),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: const Color(0xFFF43F5E).withValues(alpha: 0.5)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Icon(Icons.do_not_disturb_on_rounded, color: Color(0xFFE11D48), size: 14),
                                  const SizedBox(width: 5),
                                  Expanded(
                                    child: Text(
                                      'CHỐNG CHỈ ĐỊNH (TUYỆT ĐỐI KHÔNG LÀM):',
                                      style: TextStyle(
                                        color: isDark ? const Color(0xFFFDA4AF) : const Color(0xFFBE123C),
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              for (final item in message.contraindications)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 2),
                                  child: Text(
                                    '• $item',
                                    style: TextStyle(
                                      color: isDark ? const Color(0xFFFECDD3) : const Color(0xFF9F1239),
                                      fontSize: 11.5,
                                      height: 1.35,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),

                      // Interactive Care Checklist
                      if (!isUser && message.careChecklist.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Text(
                          'Checklist sơ cứu từng bước:',
                          style: TextStyle(
                            color: isDark ? const Color(0xFF34D399) : const Color(0xFF047857),
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 4),
                        for (final step in message.careChecklist)
                          InkWell(
                            onTap: () {
                              setState(() {
                                final key = '${message.timestamp.millisecondsSinceEpoch}:$step';
                                if (_checkedSteps.contains(key)) {
                                  _checkedSteps.remove(key);
                                } else {
                                  _checkedSteps.add(key);
                                }
                              });
                              _saveCheckedSteps();
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 3),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Icon(
                                    _checkedSteps.contains('${message.timestamp.millisecondsSinceEpoch}:$step')
                                        ? Icons.check_box_rounded
                                        : Icons.check_box_outline_blank_rounded,
                                    color: const Color(0xFF10B981),
                                    size: 16,
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      step,
                                      style: TextStyle(
                                        color: _checkedSteps.contains('${message.timestamp.millisecondsSinceEpoch}:$step')
                                            ? (isDark ? Colors.white54 : const Color(0xFF94A3B8))
                                            : assistantText,
                                        decoration: _checkedSteps.contains('${message.timestamp.millisecondsSinceEpoch}:$step')
                                            ? TextDecoration.lineThrough
                                            : null,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],

                      // Interactive 1-Tap UI Action Cards inside Assistant Bubble
                      if (!isUser && message.actions.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Column(
                          key: isLatest ? const Key('solocare_action_cards') : null,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: message.actions.map((action) {
                            final actionKey = '$msgKey:${action.type}';
                            final done = _executedActionKeys.contains(actionKey);
                            final cardColor = action.destructive
                                ? const Color(0xFFDC2626)
                                : done
                                    ? const Color(0xFF059669)
                                    : _modeAccent;
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: Material(
                                color: Colors.transparent,
                                child: InkWell(
                                  key: Key('solocare_action_${action.type.toLowerCase()}'),
                                  borderRadius: BorderRadius.circular(13),
                                  onTap: () => _executeAction(action, actionKey),
                                  child: Ink(
                                    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
                                    decoration: BoxDecoration(
                                      color: cardColor.withValues(alpha: isDark ? 0.18 : 0.09),
                                      borderRadius: BorderRadius.circular(13),
                                      border: Border.all(
                                        color: cardColor.withValues(alpha: done ? 0.7 : 0.45),
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        Container(
                                          width: 32,
                                          height: 32,
                                          decoration: BoxDecoration(
                                            color: cardColor.withValues(alpha: isDark ? 0.28 : 0.16),
                                            shape: BoxShape.circle,
                                          ),
                                          child: Icon(
                                            done
                                                ? Icons.check_rounded
                                                : SoloCareActionExecutor.iconForType(action.type),
                                            color: cardColor,
                                            size: 17,
                                          ),
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                done ? '✓ Đã áp dụng · ${action.label}' : action.label,
                                                style: TextStyle(
                                                  color: isDark ? Colors.white : AppColors.textPrimary,
                                                  fontSize: 12.5,
                                                  fontWeight: FontWeight.w800,
                                                ),
                                              ),
                                              if (action.subtitle.isNotEmpty)
                                                Text(
                                                  action.subtitle,
                                                  style: TextStyle(
                                                    color: isDark ? Colors.white60 : AppColors.textSecondary,
                                                    fontSize: 11,
                                                  ),
                                                  maxLines: 2,
                                                  overflow: TextOverflow.ellipsis,
                                                ),
                                            ],
                                          ),
                                        ),
                                        Icon(
                                          done ? Icons.verified_rounded : Icons.chevron_right_rounded,
                                          color: cardColor,
                                          size: 18,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                      ],

                      // Per-Message Utility Bar (Contextual Voice TTS + Copy)
                      if (!isUser) ...[
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            InkWell(
                              key: Key('solocare_speak_msg_${message.timestamp.millisecondsSinceEpoch}'),
                              borderRadius: BorderRadius.circular(8),
                              onTap: () => _toggleSpeakMessage(message, msgKey),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                decoration: BoxDecoration(
                                  color: (isSpeaking ? const Color(0xFFEF4444) : msgVoiceProfile.accentColor)
                                      .withValues(alpha: isDark ? 0.18 : 0.10),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      isSpeaking ? Icons.stop_circle_rounded : Icons.volume_up_rounded,
                                      size: 14,
                                      color: isSpeaking ? const Color(0xFFEF4444) : msgVoiceProfile.accentColor,
                                    ),
                                    const SizedBox(width: 4),
                                    Flexible(
                                      child: Text(
                                        isSpeaking
                                            ? 'Dừng (${voiceSvc.currentChunkIndex + 1}/${voiceSvc.totalChunks > 0 ? voiceSvc.totalChunks : 1})'
                                            : 'Nghe · ${msgVoiceProfile.shortBadge}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          color: isSpeaking ? const Color(0xFFEF4444) : msgVoiceProfile.accentColor,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            InkWell(
                              borderRadius: BorderRadius.circular(8),
                              onTap: () async {
                                await Clipboard.setData(ClipboardData(text: message.content));
                                if (mounted) {
                                  TopToast.show(
                                    context,
                                    message: 'Đã sao chép câu trả lời.',
                                    icon: Icons.copy_rounded,
                                  );
                                }
                              },
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.copy_rounded,
                                      size: 13,
                                      color: isDark ? Colors.white54 : AppColors.textSecondary,
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      'Sao chép',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: isDark ? Colors.white54 : AppColors.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),

          // Smart Follow-up Suggestions under the latest assistant message (soft-wrap safe for 360dp @ 1.3x textScale)
          if (!isUser && isLatest && message.followUpSuggestions.isNotEmpty) ...[
            const SizedBox(height: 8),
            Padding(
              key: const Key('solocare_followup_chips'),
              padding: const EdgeInsets.only(left: 36),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: message.followUpSuggestions.map((s) {
                  return InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => _handleSendMessage(s),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF172554).withValues(alpha: 0.72)
                            : _modeAccent.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: _modeAccent.withValues(alpha: 0.4)),
                      ),
                      child: Text(
                        s,
                        softWrap: true,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: isDark ? Colors.white : AppColors.textPrimary,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildBreathingWidget(bool isDark) {
    final phaseNames = ['Hít vào sâu...', 'Giữ hơi thở...', 'Thở ra chậm rãi...'];
    final phaseColors = [const Color(0xFF0284C7), const Color(0xFFD97706), const Color(0xFF059669)];

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: phaseColors[_breathingPhase].withValues(alpha: 0.55)),
      ),
      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: phaseColors[_breathingPhase].withValues(alpha: 0.16),
              border: Border.all(color: phaseColors[_breathingPhase], width: 2),
            ),
            alignment: Alignment.center,
            child: Text(
              '$_breathingCountdown',
              style: TextStyle(color: phaseColors[_breathingPhase], fontSize: 19, fontWeight: FontWeight.bold),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  phaseNames[_breathingPhase],
                  style: TextStyle(color: phaseColors[_breathingPhase], fontSize: 14, fontWeight: FontWeight.bold),
                ),
                Text(
                  'Hít 4s · Giữ 7s · Thở 8s giúp hạ nhịp tim và dịu lo âu.',
                  style: TextStyle(color: isDark ? Colors.white60 : AppColors.textSecondary, fontSize: 11),
                ),
              ],
            ),
          ),
          IconButton(
            icon: Icon(Icons.close_rounded, color: isDark ? Colors.white54 : AppColors.textSecondary, size: 18),
            onPressed: _toggleBreathingExercise,
          ),
        ],
      ),
    );
  }

  Widget _buildGroundingWidget(bool isDark) {
    final item = _groundingSteps[_groundingStep];
    return Container(
      key: const Key('solocare_grounding_card'),
      margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E1B4B) : const Color(0xFFF5F3FF),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFF8B5CF6).withValues(alpha: 0.6)),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 22,
            backgroundColor: const Color(0xFF7C3AED),
            child: Text(
              item['count']!,
              style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'NEO GIÁC QUAN · ${item['sense']}',
                  style: TextStyle(
                    color: isDark ? const Color(0xFFC4B5FD) : const Color(0xFF6D28D9),
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  item['prompt']!,
                  style: TextStyle(
                    color: isDark ? Colors.white : AppColors.textPrimary,
                    fontSize: 12,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: () {
              setState(() {
                if (_groundingStep < _groundingSteps.length - 1) {
                  _groundingStep++;
                } else {
                  _isGroundingActive = false;
                }
              });
            },
            child: Text(
              _groundingStep < _groundingSteps.length - 1 ? 'Tiếp ›' : 'Xong ✓',
              style: TextStyle(
                color: isDark ? const Color(0xFFC4B5FD) : const Color(0xFF6D28D9),
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPersonaStrip(
    AppProvider provider,
    bool isDark,
    Color surfaceCard,
    Color borderColor,
    Color textSecondary,
  ) {
    final activeStyle = provider.aiPersonaStyle;
    const items = [
      ('FUNNY_FRIENDLY', '😄 Vui vẻ', Color(0xFFF59E0B)),
      ('WARM_CARE', '🌿 Ấm áp', Color(0xFF10B981)),
      ('EXPERT_CALM', '🧠 Chuyên gia', Color(0xFF0284C7)),
    ];

    return Padding(
      key: const Key('solocare_persona_strip'),
      padding: const EdgeInsets.fromLTRB(12, 2, 12, 4),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        child: Row(
          children: items.map((item) {
            final selected = activeStyle == item.$1;
            final col = item.$3;
            return Padding(
              padding: const EdgeInsets.only(right: 6),
              child: InkWell(
                key: Key('persona_chip_${item.$1}'),
                borderRadius: BorderRadius.circular(999),
                onTap: () {
                  HapticFeedback.selectionClick();
                  provider.setAiPersonaStyle(item.$1);
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4.5),
                  decoration: BoxDecoration(
                    color: selected ? col.withValues(alpha: isDark ? 0.24 : 0.14) : surfaceCard,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: selected ? col : borderColor,
                      width: selected ? 1.3 : 1,
                    ),
                  ),
                  child: Text(
                    item.$2,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                      color: selected ? (isDark ? Colors.white : col) : textSecondary,
                    ),
                  ),
                ),
              ),
            );
          }).toList(),
        ),
      ),
    );
  }

  Widget _buildClinicalVoiceBar(bool isDark, AppProvider provider) {
    final voiceSvc = SoloCareVoiceService.instance;
    final profile = voiceSvc.manualProfileOverride ??
        (voiceSvc.isSpeaking
            ? voiceSvc.activeProfile
            : (provider.aiPersonaStyle == 'FUNNY_FRIENDLY'
                ? SoloCareVoiceProfile.cheerfulCompanion
                : voiceSvc.activeProfile));
    final isSpeaking = voiceSvc.isSpeaking;
    final barBg = isDark ? const Color(0xFF131D31) : const Color(0xFFF1F8F5);
    final borderCol = isSpeaking
        ? profile.accentColor.withValues(alpha: 0.6)
        : (isDark ? const Color(0xFF1E2D44) : const Color(0xFFDCEAE2));
    final textPrimary = isDark ? Colors.white : AppColors.textPrimary;
    final textSecondary = isDark ? Colors.white70 : AppColors.textSecondary;

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 2, 12, 4),
      child: Container(
        key: const Key('solocare_clinical_voice_bar'),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: barBg,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: borderCol),
        ),
        child: Row(
          children: [
            Icon(
              isSpeaking ? Icons.graphic_eq_rounded : profile.icon,
              size: 16,
              color: profile.accentColor,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: InkWell(
                key: const Key('solocare_voice_studio_btn'),
                onTap: _openVoiceStudioSheet,
                borderRadius: BorderRadius.circular(8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      isSpeaking
                          ? 'Đang đọc (${voiceSvc.currentChunkIndex + 1}/${voiceSvc.totalChunks > 0 ? voiceSvc.totalChunks : 1}) · ${profile.shortBadge}'
                          : voiceSvc.manualProfileOverride == null
                              ? 'Giọng đọc ngữ cảnh: Tự động (${profile.shortBadge})'
                              : 'Giọng đọc: ${profile.labelVi}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: isSpeaking ? profile.accentColor : textPrimary,
                      ),
                    ),
                    if (isSpeaking && voiceSvc.currentChunkPreview.isNotEmpty)
                      Text(
                        voiceSvc.currentChunkPreview,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 10, color: textSecondary),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 6),
            InkWell(
              key: const Key('solocare_voice_speed_btn'),
              onTap: voiceSvc.cycleSpeedMultiplier,
              borderRadius: BorderRadius.circular(8),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: profile.accentColor.withValues(alpha: isDark ? 0.2 : 0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '${voiceSvc.speedMultiplier.toStringAsFixed(voiceSvc.speedMultiplier == 1.0 ? 1 : 2)}x',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    color: profile.accentColor,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 4),
            if (isSpeaking)
              InkWell(
                key: const Key('solocare_voice_stop_bar_btn'),
                onTap: voiceSvc.stop,
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEF4444).withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.stop_rounded, size: 13, color: Color(0xFFEF4444)),
                      SizedBox(width: 2),
                      Text(
                        'Dừng',
                        style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: Color(0xFFEF4444)),
                      ),
                    ],
                  ),
                ),
              )
            else
              InkWell(
                onTap: _openVoiceStudioSheet,
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
                  child: Icon(Icons.tune_rounded, size: 16, color: textSecondary),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
