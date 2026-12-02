import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_theme.dart';
import '../../core/constants.dart';
import '../../core/providers/app_provider.dart';
import '../../services/ai_solocare_service.dart';
import '../../services/watch_sync_manager.dart';

/// Nhóm 17C — Trợ lý AI SoloCare 2.0:
/// 3 Chế độ: 💬 Tâm sự & Đồng hành | 🩹 Tư vấn Vết thương (Chụp ảnh Vision) | 💊 Thuốc & Dị ứng
/// Tích hợp Thẻ phân tầng nguy hiểm 🟢/🟡/🔴(115), Checklist sơ cứu, Bài thở 4-7-8 & Neo giác quan 5-4-3-2-1.
class SoloCareAiSheet extends StatefulWidget {
  const SoloCareAiSheet({
    super.key,
    this.initialMode = SoloCareMode.companion,
    this.initialPrompt,
  });

  final SoloCareMode initialMode;
  final String? initialPrompt;

  static Future<void> show(
    BuildContext context, {
    SoloCareMode initialMode = SoloCareMode.companion,
    String? initialPrompt,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => SoloCareAiSheet(
        initialMode: initialMode,
        initialPrompt: initialPrompt,
      ),
    );
  }

  @override
  State<SoloCareAiSheet> createState() => _SoloCareAiSheetState();
}

class _SoloCareAiSheetState extends State<SoloCareAiSheet> with SingleTickerProviderStateMixin {
  final TextEditingController _textController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final ImagePicker _picker = ImagePicker();

  final List<SoloCareMessage> _messages = [];
  final Set<String> _checkedSteps = {};

  late SoloCareMode _activeMode;
  String? _pendingImagePath;
  bool _isLoading = false;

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

  @override
  void initState() {
    super.initState();
    _activeMode = widget.initialMode;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _initConversation();
      if (widget.initialPrompt != null && widget.initialPrompt!.trim().isNotEmpty && mounted) {
        await _handleSendMessage(widget.initialPrompt!.trim());
      }
    });
  }

  @override
  void dispose() {
    _textController.dispose();
    _scrollController.dispose();
    _breathingTimer?.cancel();
    _pulseController.dispose();
    super.dispose();
  }

  Future<void> _initConversation() async {
    final app = context.read<AppProvider>();
    final proactive = SoloCareAiService.instance.buildProactivePrompt(app);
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
            content: '${proactive.greeting}\n\n${proactive.subtitle}\n\n'
                '• 💬 **Tâm sự & Đồng hành**: Kể chuyện đời thường, giải tỏa áp lực, khó ngủ lúc sống một mình.\n'
                '• 🩹 **Tư vấn Vết thương (Có Ảnh)**: Chụp ảnh vết cắt, bỏng, trầy xước để phân tầng sơ cứu 1-2-3.\n'
                '• 💊 **Thuốc & Dị ứng**: Tra cứu liều dùng an toàn theo hồ sơ y tế.$allergyNote',
            timestamp: DateTime.now(),
            followUpSuggestions: proactive.starters.map((s) => s['prompt']!).take(3).toList(),
          ),
        );
      }
    });
    _scrollToBottom();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent + 120,
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Color get _modeAccent {
    switch (_activeMode) {
      case SoloCareMode.companion:
        return const Color(0xFF8B5CF6); // Warm soothing violet
      case SoloCareMode.wound:
        return const Color(0xFF10B981); // Medical emerald
      case SoloCareMode.medication:
        return const Color(0xFFF59E0B); // Amber pill shield
    }
  }

  Future<void> _pickWoundPhoto() async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: const Color(0xFF0F172A),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => SafeArea(
        child: Wrap(
          children: [
            const ListTile(
              title: Text(
                'Đính kèm ảnh vết thương để SoloCare phân tích',
                style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 14),
              ),
              subtitle: Text(
                'Ảnh chỉ dùng hỗ trợ sơ cứu ban đầu, không thay thế khám bác sĩ trực tiếp.',
                style: TextStyle(color: Colors.white54, fontSize: 11.5),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.camera_alt_rounded, color: Color(0xFF10B981)),
              title: const Text('Chụp ảnh vết thương (Camera)', style: TextStyle(color: Colors.white)),
              onTap: () => Navigator.pop(ctx, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_rounded, color: Color(0xFF38BDF8)),
              title: const Text('Chọn ảnh từ thư viện', style: TextStyle(color: Colors.white)),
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

    final app = context.read<AppProvider>();
    final aiReply = await SoloCareAiService.instance.askSoloCareRich(
      prompt: effectiveText,
      appProvider: app,
      history: _messages,
      mode: _activeMode,
      imagePath: attachedPath,
    );

    if (!mounted) return;
    setState(() {
      _isLoading = false;
      _messages.add(aiReply);
    });
    _scrollToBottom();
  }

  Future<void> _clearConversation() async {
    final userId = context.read<AppProvider>().user?.id;
    await SoloCareAiService.instance.clearHistory(userId);
    if (!mounted) return;
    setState(() {
      _messages.clear();
      _checkedSteps.clear();
    });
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

  void _startBreathingLoop() {
    _breathingTimer?.cancel();
    _breathingTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!_isBreathingActive || !mounted) {
        timer.cancel();
        return;
      }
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
        }
      });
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
          {'label': '🌙 Đêm nay khó ngủ quá', 'prompt': 'Khuya rồi mình vẫn chưa ngủ được, ở một mình hơi trống trải. Trò chuyện cùng mình chút nhé?'},
          {'label': '🩹 Đứt tay chảy máu', 'prompt': 'Tôi vừa bị đứt tay chảy máu, hướng dẫn sơ cứu và băng bó an toàn giúp tôi.'},
          {'label': '🔥 Bỏng bô xe máy', 'prompt': 'Tôi bị bỏng bô xe máy đỏ rát, cần sơ cứu cấp tốc thế nào?'},
          {'label': '🫂 Hôm nay áp lực quá', 'prompt': 'Hôm nay công việc và cuộc sống một mình làm mình rất mệt mỏi và áp lực, mình muốn tâm sự chút.'},
          {'label': '✨ Gợi ý chuyện nhẹ nhàng', 'prompt': 'Kể hoặc gợi ý giúp mình 3 việc nhỏ nhẹ nhàng tối nay để tâm trạng tốt hơn nhé.'},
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
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final accent = _modeAccent;

    return Theme(
      data: AppTheme.dark,
      child: Container(
        height: MediaQuery.of(context).size.height * 0.92,
        decoration: const BoxDecoration(
          color: Color(0xFF0B1329),
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          boxShadow: [
            BoxShadow(color: Colors.black54, blurRadius: 24, offset: Offset(0, -6)),
          ],
        ),
        child: Column(
          children: [
            // Drag Handle
            Container(
              margin: const EdgeInsets.only(top: 10, bottom: 4),
              width: 44,
              height: 4,
              decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(2)),
            ),

            // Header
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Row(
                children: [
                  Stack(
                    alignment: Alignment.center,
                    children: [
                      ScaleTransition(
                        scale: Tween(begin: 0.9, end: 1.15).animate(_pulseController),
                        child: Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: accent.withValues(alpha: 0.25),
                          ),
                        ),
                      ),
                      Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(shape: BoxShape.circle, color: accent),
                        child: Icon(
                          _activeMode == SoloCareMode.companion
                              ? Icons.favorite_rounded
                              : _activeMode == SoloCareMode.wound
                                  ? Icons.healing_rounded
                                  : Icons.medication_rounded,
                          color: Colors.white,
                          size: 18,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              'SoloCare AI',
                              style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                            ),
                            SizedBox(width: 6),
                            Icon(Icons.verified_rounded, color: Color(0xFF10B981), size: 14),
                          ],
                        ),
                        Text(
                          'Tâm sự đồng hành · Soi vết thương · Thuốc an toàn',
                          style: TextStyle(color: Colors.white54, fontSize: 10.5),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    key: const Key('solocare_clear_history_btn'),
                    tooltip: 'Cuộc trò chuyện mới',
                    icon: const Icon(Icons.delete_sweep_outlined, color: Colors.white54, size: 20),
                    onPressed: _clearConversation,
                  ),
                  ElevatedButton.icon(
                    onPressed: _call115,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFDC2626),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      minimumSize: Size.zero,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      elevation: 0,
                    ),
                    icon: const Icon(Icons.emergency_rounded, size: 14),
                    label: const Text('115', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, color: Colors.white60, size: 22),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),

            // 3 Mode Tab Switcher (Tâm sự | Vết thương có Ảnh | Thuốc)
            Padding(
              key: const Key('solocare_mode_tabs'),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              child: Row(
                children: SoloCareMode.values.map((m) {
                  final selected = _activeMode == m;
                  return Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: InkWell(
                        key: Key('solocare_mode_${m.name}'),
                        borderRadius: BorderRadius.circular(14),
                        onTap: () => setState(() => _activeMode = m),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: selected ? accent.withValues(alpha: 0.24) : const Color(0xFF1E293B),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: selected ? accent : Colors.white10,
                              width: selected ? 1.4 : 1,
                            ),
                          ),
                          child: Text(
                            m.labelVi,
                            style: TextStyle(
                              color: selected ? Colors.white : Colors.white60,
                              fontSize: 12,
                              fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),

            // Wound Camera Callout Banner when in WOUND mode
            if (_activeMode == SoloCareMode.wound)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 2),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: _pickWoundPhoto,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF10B981).withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.45)),
                    ),
                    child: const Row(
                      children: [
                        Icon(Icons.add_a_photo_rounded, color: Color(0xFF34D399), size: 18),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Chạm để chụp hoặc chọn ảnh vết thương — AI sẽ phân tầng mức độ & hướng dẫn sơ cứu',
                            style: TextStyle(color: Color(0xFFD1FAE5), fontSize: 11.5, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

            if (_isBreathingActive) _buildBreathingWidget(),
            if (_isGroundingActive) _buildGroundingWidget(),

            // Mode-Aware Quick Chips
            SizedBox(
              height: 40,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                physics: const BouncingScrollPhysics(),
                children: _modeQuickChips()
                    .map((c) => _buildQuickChip(c['label']!, c['prompt']!))
                    .toList(),
              ),
            ),

            // Chat Messages List
            Expanded(
              child: ListView.builder(
                controller: _scrollController,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                physics: const BouncingScrollPhysics(),
                itemCount: _messages.length,
                itemBuilder: (context, index) {
                  final message = _messages[index];
                  final isUser = message.role == 'user';
                  final isLatest = index == _messages.length - 1;
                  return _buildMessageBubble(message, isUser, isLatest);
                },
              ),
            ),

            if (_isLoading)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
                child: Row(
                  children: [
                    SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2, color: accent),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _activeMode == SoloCareMode.wound
                            ? 'SoloCare AI đang quan sát & phân tầng sơ cứu...'
                            : 'SoloCare AI đang lắng nghe và soạn câu trả lời...',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: Colors.white.withValues(alpha: 0.65), fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ),

            // Wellness Toolbar: 4-7-8 Breathing + 5-4-3-2-1 Grounding
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _toolPill(
                      icon: Icons.air_rounded,
                      label: _isBreathingActive ? 'Tắt bài thở 4-7-8' : '🧘 Luyện thở 4-7-8 hạ nhịp tim',
                      active: _isBreathingActive,
                      color: const Color(0xFF10B981),
                      onTap: _toggleBreathingExercise,
                    ),
                    const SizedBox(width: 8),
                    _toolPill(
                      key: const Key('solocare_grounding_btn'),
                      icon: Icons.spa_outlined,
                      label: _isGroundingActive ? 'Tắt Neo 5-4-3-2-1' : '🌿 Neo giác quan 5-4-3-2-1',
                      active: _isGroundingActive,
                      color: const Color(0xFF8B5CF6),
                      onTap: _toggleGroundingExercise,
                    ),
                  ],
                ),
              ),
            ),

            // Attached Wound Photo Preview Bar
            if (_pendingImagePath != null)
              Container(
                margin: const EdgeInsets.fromLTRB(14, 2, 14, 4),
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFF1E293B),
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
                    const Expanded(
                      child: Text(
                        'Đã đính kèm ảnh vết thương · Nhấn Gửi để AI phân tích',
                        style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded, color: Colors.white70, size: 18),
                      onPressed: () => setState(() => _pendingImagePath = null),
                    ),
                  ],
                ),
              ),

            // Composer Row (Attach Photo + Text Input + Send)
            Container(
              padding: EdgeInsets.fromLTRB(12, 6, 12, 10 + bottomInset),
              decoration: const BoxDecoration(
                color: Color(0xFF0F172A),
                border: Border(top: BorderSide(color: Colors.white10)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      IconButton(
                        key: const Key('solocare_attach_photo_btn'),
                        tooltip: 'Chụp / Chọn ảnh vết thương',
                        icon: const Icon(Icons.add_a_photo_outlined, color: Color(0xFF34D399), size: 22),
                        onPressed: _isLoading ? null : _pickWoundPhoto,
                      ),
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          decoration: BoxDecoration(
                            color: const Color(0xFF1E293B),
                            borderRadius: BorderRadius.circular(22),
                            border: Border.all(color: Colors.white12),
                          ),
                          child: TextField(
                            key: const Key('solocare_input_field'),
                            controller: _textController,
                            style: const TextStyle(color: Colors.white, fontSize: 13.5),
                            cursorColor: accent,
                            keyboardAppearance: Brightness.dark,
                            maxLines: 3,
                            minLines: 1,
                            textInputAction: TextInputAction.send,
                            onSubmitted: (_) => _handleSendMessage(),
                            decoration: InputDecoration(
                              hintText: _activeMode == SoloCareMode.companion
                                  ? 'Kể mình nghe chuyện hôm nay hoặc tâm sự...'
                                  : _activeMode == SoloCareMode.wound
                                      ? 'Mô tả vết thương hoặc bấm icon máy ảnh...'
                                      : 'Nhập tên thuốc hoặc triệu chứng cần hỏi...',
                              hintStyle: const TextStyle(color: Colors.white38, fontSize: 12.5),
                              filled: false,
                              isDense: true,
                              border: InputBorder.none,
                              contentPadding: const EdgeInsets.symmetric(vertical: 10),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        decoration: BoxDecoration(shape: BoxShape.circle, color: accent),
                        child: IconButton(
                          key: const Key('solocare_send_btn'),
                          icon: const Icon(Icons.send_rounded, color: Colors.white, size: 18),
                          onPressed: _isLoading ? null : () => _handleSendMessage(),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  const Text(
                    'SoloCare AI hỗ trợ tâm sự & sơ cứu ban đầu, không thay thế chẩn đoán bác sĩ. Nguy kịch hãy gọi 115.',
                    style: TextStyle(color: Colors.white38, fontSize: 9.5),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _toolPill({
    Key? key,
    required IconData icon,
    required String label,
    required bool active,
    required Color color,
    required VoidCallback onTap,
  }) {
    return InkWell(
      key: key,
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: active ? color.withValues(alpha: 0.22) : Colors.white.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: active ? color : Colors.white12),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: active ? color : Colors.white70),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: active ? color : Colors.white70,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildQuickChip(String label, String prompt) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ActionChip(
        backgroundColor: const Color(0xFF1E293B),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: Colors.white12),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        label: Text(label, style: const TextStyle(color: Colors.white70, fontSize: 11.5)),
        onPressed: () => _handleSendMessage(prompt),
      ),
    );
  }

  Widget _buildMessageBubble(SoloCareMessage message, bool isUser, bool isLatest) {
    final triageColor = switch (message.triageLevel) {
      'RED_CALL_115_NOW' => const Color(0xFFEF4444),
      'YELLOW_SEE_DOCTOR_24H' => const Color(0xFFF59E0B),
      'GREEN_HOME_CARE' => const Color(0xFF10B981),
      _ => Colors.transparent,
    };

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
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: isUser ? const Color(0xFF0284C7) : const Color(0xFF1E293B),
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
                              ? triageColor.withValues(alpha: 0.5)
                              : Colors.white12),
                    ),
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
                            color: triageColor.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: triageColor.withValues(alpha: 0.6)),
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
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: const Color(0xFF7F1D1D).withValues(alpha: 0.55),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: const Color(0xFFEF4444)),
                          ),
                          child: Text(
                            '⚠️ ${message.allergyWarning}',
                            style: const TextStyle(color: Color(0xFFFECACA), fontSize: 12, fontWeight: FontWeight.w700),
                          ),
                        ),

                      SelectableText(
                        message.content,
                        style: const TextStyle(color: Colors.white, fontSize: 13, height: 1.45),
                      ),

                      // Interactive Care Checklist
                      if (!isUser && message.careChecklist.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        const Text(
                          'Checklist sơ cứu từng bước:',
                          style: TextStyle(color: Color(0xFF34D399), fontSize: 11.5, fontWeight: FontWeight.w800),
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
                                    color: const Color(0xFF34D399),
                                    size: 16,
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      step,
                                      style: TextStyle(
                                        color: _checkedSteps.contains('${message.timestamp.millisecondsSinceEpoch}:$step')
                                            ? Colors.white54
                                            : Colors.white,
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
                    ],
                  ),
                ),
              ),
            ],
          ),

          // Smart Follow-up Suggestions under the latest assistant message
          if (!isUser && isLatest && message.followUpSuggestions.isNotEmpty) ...[
            const SizedBox(height: 8),
            Padding(
              key: const Key('solocare_followup_chips'),
              padding: const EdgeInsets.only(left: 36),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: message.followUpSuggestions.map((s) {
                  return ActionChip(
                    backgroundColor: const Color(0xFF172554).withValues(alpha: 0.7),
                    side: BorderSide(color: _modeAccent.withValues(alpha: 0.45)),
                    label: Text(s, style: const TextStyle(color: Colors.white, fontSize: 11.5)),
                    onPressed: () => _handleSendMessage(s),
                  );
                }).toList(),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildBreathingWidget() {
    final phaseNames = ['Hít vào sâu...', 'Giữ hơi thở...', 'Thở ra chậm rãi...'];
    final phaseColors = [const Color(0xFF38BDF8), const Color(0xFFF59E0B), const Color(0xFF10B981)];

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF1E293B),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: phaseColors[_breathingPhase].withValues(alpha: 0.5)),
      ),
      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: phaseColors[_breathingPhase].withValues(alpha: 0.2),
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
                const Text(
                  'Hít 4s · Giữ 7s · Thở 8s giúp hạ nhịp tim và dịu lo âu.',
                  style: TextStyle(color: Colors.white60, fontSize: 11),
                ),
              ],
            ),
          ),
          IconButton(
            icon: const Icon(Icons.close_rounded, color: Colors.white54, size: 18),
            onPressed: _toggleBreathingExercise,
          ),
        ],
      ),
    );
  }

  Widget _buildGroundingWidget() {
    final item = _groundingSteps[_groundingStep];
    return Container(
      key: const Key('solocare_grounding_card'),
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF1E1B4B),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFF8B5CF6).withValues(alpha: 0.6)),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 22,
            backgroundColor: const Color(0xFF8B5CF6),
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
                  style: const TextStyle(color: Color(0xFFC4B5FD), fontSize: 11.5, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 2),
                Text(
                  item['prompt']!,
                  style: const TextStyle(color: Colors.white, fontSize: 12, height: 1.3),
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
              style: const TextStyle(color: Color(0xFFC4B5FD), fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );
  }
}
