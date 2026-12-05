import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/providers/app_provider.dart';
import '../../../core/widgets/top_toast.dart';
import '../../../services/api_service.dart';
import '../../../services/solocare_voice_service.dart';
import '../../../services/watch_sync_manager.dart';

/// ============================================================================
/// NHÓM 35 — AI TACTICAL & CLINICAL CO-PILOT CHO HIỆP SĨ + PHÒNG GIẢ LẬP CME
/// 1. HeroAiMissionBriefingCard: Gắn trực tiếp vào HeroMissionHud (En-Route + On-Scene Q&A + Ambush Banner)
/// 2. HeroAiScenarioSimulatorSheet: Phòng Giả lập Tình huống AI 3 chặng theo Ngạch & Chống Bẫy
/// ============================================================================

class HeroAiMissionBriefingCard extends StatefulWidget {
  const HeroAiMissionBriefingCard({
    super.key,
    required this.incidentId,
    this.initialBriefing,
    this.cprQualityScore,
    this.tourniquetMinutes,
  });

  final String incidentId;
  final Map<String, dynamic>? initialBriefing;
  final int? cprQualityScore;
  final int? tourniquetMinutes;

  @override
  State<HeroAiMissionBriefingCard> createState() => _HeroAiMissionBriefingCardState();
}

class _HeroAiMissionBriefingCardState extends State<HeroAiMissionBriefingCard> {
  Map<String, dynamic>? _briefing;
  bool _loading = false;
  bool _expanded = true;

  @override
  void initState() {
    super.initState();
    _briefing = widget.initialBriefing;
    if (_briefing == null && !WatchSyncManager.kIsTesting) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _loadBriefing());
    }
  }

  Future<void> _loadBriefing() async {
    final userId = context.read<AppProvider>().user?.id;
    if (userId == null || userId.isEmpty) return;
    setState(() => _loading = true);
    try {
      final data = await ApiService.instance.getHeroAiMissionBriefing(
        userId: userId,
        incidentId: widget.incidentId,
      );
      if (mounted) setState(() => _briefing = data);
    } catch (_) {
      // keep silent fallback
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _openTacticalChatSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _HeroAiTacticalChatSheet(
        incidentId: widget.incidentId,
        cprQualityScore: widget.cprQualityScore,
        tourniquetMinutes: widget.tourniquetMinutes,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final b = _briefing;
    final ambushBanner = b?['ambushWarningBanner']?.toString();
    final headline = b?['headline']?.toString() ?? 'AI Co-Pilot đang sẵn sàng hướng dẫn theo Ngạch của bạn';
    final steps = (b?['roleScopedSteps'] as List? ?? []).map((e) => e.toString()).toList();
    final doNots = (b?['strictDoNotList'] as List? ?? []).map((e) => e.toString()).toList();
    final trackTitle = b?['heroTrackTitle']?.toString() ?? 'Hiệp sĩ SafeSolo';

    return Container(
      key: const Key('hero_ai_copilot_briefing_card'),
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: const Color(0xFF0F1B2E),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: ambushBanner != null ? const Color(0xFFEF4444) : const Color(0xFF38BDF8).withValues(alpha: 0.45),
          width: ambushBanner != null ? 1.6 : 1.1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (ambushBanner != null && ambushBanner.isNotEmpty) ...[
            Container(
              key: const Key('hero_ambush_warning_banner'),
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFF7F1D1D),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFFCA5A5)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.gpp_maybe_rounded, color: Color(0xFFFDE047), size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      ambushBanner,
                      style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800, height: 1.35),
                    ),
                  ),
                ],
              ),
            ),
          ],
          Row(
            children: [
              const Icon(Icons.auto_awesome_rounded, color: Color(0xFF38BDF8), size: 18),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'AI CO-PILOT CHIẾN THUẬT · $trackTitle',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Color(0xFF7DD3FC), fontSize: 11, fontWeight: FontWeight.w900),
                ),
              ),
              InkWell(
                onTap: () => setState(() => _expanded = !_expanded),
                child: Icon(
                  _expanded ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                  color: Colors.white70,
                  size: 20,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            _loading ? 'Đang phân tích hồ sơ y tế & rủi ro hiện trường...' : headline,
            style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w800),
          ),
          if (_expanded && b != null) ...[
            if (steps.isNotEmpty) ...[
              const SizedBox(height: 8),
              for (final s in steps.take(3))
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                    s,
                    style: const TextStyle(color: Color(0xFFE2E8F0), fontSize: 12, height: 1.3),
                  ),
                ),
            ],
            if (doNots.isNotEmpty) ...[
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFF451A03).withValues(alpha: 0.65),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFF59E0B).withValues(alpha: 0.5)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '⛔ GIỚI HẠN THẨM QUYỀN & CHỐNG CHỈ ĐỊNH',
                      style: TextStyle(color: Color(0xFFFBBF24), fontSize: 10.5, fontWeight: FontWeight.w900),
                    ),
                    const SizedBox(height: 3),
                    for (final d in doNots.take(2))
                      Text(
                        '• $d',
                        style: const TextStyle(color: Color(0xFFFEF3C7), fontSize: 11.5, height: 1.3),
                      ),
                  ],
                ),
              ),
            ],
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  key: const Key('hero_ai_open_tactical_chat_btn'),
                  onPressed: _openTacticalChatSheet,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0284C7),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 9),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  icon: const Icon(Icons.psychology_alt_rounded, size: 17),
                  label: const Text('Hỏi AI Hiện trường', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                onPressed: _loading ? null : _loadBriefing,
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF7DD3FC),
                  side: const BorderSide(color: Color(0xFF38BDF8)),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                child: const Icon(Icons.refresh_rounded, size: 17),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _HeroAiTacticalChatSheet extends StatefulWidget {
  const _HeroAiTacticalChatSheet({
    required this.incidentId,
    this.cprQualityScore,
    this.tourniquetMinutes,
  });

  final String incidentId;
  final int? cprQualityScore;
  final int? tourniquetMinutes;

  @override
  State<_HeroAiTacticalChatSheet> createState() => _HeroAiTacticalChatSheetState();
}

class _HeroAiTacticalChatSheetState extends State<_HeroAiTacticalChatSheet> {
  final TextEditingController _inputCtrl = TextEditingController();
  final List<Map<String, dynamic>> _messages = [];
  bool _sending = false;

  static const _quickChips = [
    'Nạn nhân chảy máu nhiều, đặt garô thế nào?',
    'Người lạ cản trở / nghi bẫy hiện trường',
    'Tóm tắt nhanh SBAR bàn giao 115',
    'Cách sơ cứu an toàn đúng phạm vi của tôi',
  ];

  @override
  void dispose() {
    _inputCtrl.dispose();
    super.dispose();
  }

  Future<void> _send(String text) async {
    final clean = text.trim();
    if (clean.isEmpty || _sending) return;
    setState(() {
      _sending = true;
      _messages.add({'role': 'hero', 'text': clean});
      _inputCtrl.clear();
    });
    try {
      final userId = context.read<AppProvider>().user?.id ?? 'demo-hero';
      final data = WatchSyncManager.kIsTesting
          ? {
              'reply': 'Giữ khoảng cách an toàn 3S, ép trực tiếp bằng gạc sạch và báo ngay 115.',
              'proactiveAlerts': <String>[],
            }
          : await ApiService.instance.sendHeroAiTacticalChat(
              userId: userId,
              incidentId: widget.incidentId,
              message: clean,
              cprQualityScore: widget.cprQualityScore,
              tourniquetMinutes: widget.tourniquetMinutes,
            );
      if (!mounted) return;
      setState(() {
        _messages.add({
          'role': 'ai',
          'text': data['reply']?.toString() ?? '',
          'alerts': (data['proactiveAlerts'] as List? ?? []).map((e) => e.toString()).toList(),
          'checklist': (data['actionChecklist'] as List? ?? []).map((e) => e.toString()).toList(),
        });
      });
    } catch (e) {
      if (mounted) {
        TopToast.show(context, message: 'Lỗi AI Co-Pilot: $e', icon: Icons.error_outline_rounded);
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        height: MediaQuery.of(context).size.height * 0.72,
        decoration: const BoxDecoration(
          color: Color(0xFF0F172A),
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.psychology_alt_rounded, color: Color(0xFF38BDF8), size: 20),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Trợ lý AI Chiến thuật Hiện trường',
                    style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w900),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded, color: Colors.white70),
                ),
              ],
            ),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: _quickChips
                  .map(
                    (c) => ActionChip(
                      backgroundColor: const Color(0xFF1E293B),
                      label: Text(c, style: const TextStyle(color: Colors.white, fontSize: 11)),
                      onPressed: () => _send(c),
                    ),
                  )
                  .toList(),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: ListView.builder(
                itemCount: _messages.length,
                itemBuilder: (_, i) {
                  final m = _messages[i];
                  final isHero = m['role'] == 'hero';
                  final alerts = (m['alerts'] as List<String>?) ?? [];
                  return Align(
                    alignment: isHero ? Alignment.centerRight : Alignment.centerLeft,
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(11),
                      constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.82),
                      decoration: BoxDecoration(
                        color: isHero ? const Color(0xFF0284C7) : const Color(0xFF1E293B),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final a in alerts)
                            Container(
                              margin: const EdgeInsets.only(bottom: 6),
                              padding: const EdgeInsets.all(7),
                              decoration: BoxDecoration(
                                color: const Color(0xFF7F1D1D),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(a, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
                            ),
                          Text(
                            m['text']?.toString() ?? '',
                            style: const TextStyle(color: Colors.white, fontSize: 12.5, height: 1.35),
                          ),
                          if (!isHero && (m['text']?.toString().trim().isNotEmpty ?? false)) ...[
                            const SizedBox(height: 6),
                            AnimatedBuilder(
                              animation: SoloCareVoiceService.instance,
                              builder: (context, _) {
                                final voiceSvc = SoloCareVoiceService.instance;
                                final keyTag = 'hero_copilot_$i';
                                final speaking = voiceSvc.isSpeaking && voiceSvc.speakingMessageKey == keyTag;
                                return InkWell(
                                  borderRadius: BorderRadius.circular(8),
                                  onTap: () {
                                    if (speaking) {
                                      voiceSvc.stop();
                                    } else {
                                      final spoken = [
                                        ...alerts,
                                        m['text']?.toString() ?? '',
                                      ].join('. ');
                                      voiceSvc.speakClinicalCue(
                                        spoken,
                                        profile: alerts.isNotEmpty
                                            ? SoloCareVoiceProfile.emergencyCpr
                                            : SoloCareVoiceProfile.clinicalFirstAid,
                                        keyTag: keyTag,
                                      );
                                    }
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: (speaking ? const Color(0xFFEF4444) : const Color(0xFF38BDF8))
                                          .withValues(alpha: 0.18),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          speaking ? Icons.stop_circle_rounded : Icons.volume_up_rounded,
                                          color: speaking ? const Color(0xFFFCA5A5) : const Color(0xFF7DD3FC),
                                          size: 14,
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          speaking ? 'Dừng đọc khẩu lệnh' : 'Nghe chỉ dẫn chiến thuật',
                                          style: TextStyle(
                                            color: speaking ? const Color(0xFFFCA5A5) : const Color(0xFF7DD3FC),
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _inputCtrl,
                    style: const TextStyle(color: Colors.white, fontSize: 13),
                    decoration: InputDecoration(
                      hintText: 'Hỏi phác đồ sơ cứu, cách ứng phó kẻ gian...',
                      hintStyle: const TextStyle(color: Colors.white54, fontSize: 12),
                      filled: true,
                      fillColor: const Color(0xFF1E293B),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                      isDense: true,
                    ),
                    onSubmitted: _send,
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  onPressed: _sending ? null : () => _send(_inputCtrl.text),
                  style: IconButton.styleFrom(backgroundColor: const Color(0xFF0284C7)),
                  icon: const Icon(Icons.send_rounded, color: Colors.white, size: 18),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Phòng Giả lập Tình huống AI 3 Chặng theo Ngạch + Điểm CME (KB-09)
class HeroAiScenarioSimulatorSheet extends StatefulWidget {
  const HeroAiScenarioSimulatorSheet({super.key, this.initialProfession = 'COMMUNITY_VOLUNTEER'});

  final String initialProfession;

  static Future<void> show(BuildContext context, {String initialProfession = 'COMMUNITY_VOLUNTEER'}) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => HeroAiScenarioSimulatorSheet(initialProfession: initialProfession),
    );
  }

  @override
  State<HeroAiScenarioSimulatorSheet> createState() => _HeroAiScenarioSimulatorSheetState();
}

class _HeroAiScenarioSimulatorSheetState extends State<HeroAiScenarioSimulatorSheet> {
  late String _profession;
  String _difficulty = 'STANDARD';
  bool _loading = false;
  Map<String, dynamic>? _sim;
  int _stageIdx = 0;
  Map<String, dynamic>? _lastFeedback;

  @override
  void initState() {
    super.initState();
    _profession = widget.initialProfession;
  }

  Future<void> _start() async {
    setState(() {
      _loading = true;
      _lastFeedback = null;
      _stageIdx = 0;
    });
    try {
      final userId = context.read<AppProvider>().user?.id ?? 'demo-hero';
      final data = WatchSyncManager.kIsTesting
          ? {
              'sessionId': 'SIM-TEST',
              'title': 'Nhận diện Bẫy Phục kích 01:45 Sáng trong Hẻm Cụt',
              'setting': 'Ambush Risk = 82/100 · Bắt buộc Buddy-Pair.',
              'totalStages': 1,
              'stages': [
                {
                  'stageIndex': 0,
                  'stageTitle': 'Chặng 1: Tiếp cận ban đầu',
                  'situation': 'Người gọi giục vào một mình trong hẻm tối.',
                  'options': [
                    {'optionIndex': 0, 'text': 'Đi một mình vào ngay'},
                    {'optionIndex': 1, 'text': 'Chờ đồng đội Buddy-Pair ở điểm hẹn sáng & báo TOC'},
                  ],
                },
              ],
            }
          : await ApiService.instance.startHeroAiSimulator(
              userId: userId,
              professionCategory: _profession,
              difficulty: _difficulty,
            );
      if (mounted) setState(() => _sim = data);
    } catch (e) {
      if (mounted) {
        TopToast.show(context, message: 'Không khởi tạo được phòng giả lập: $e', icon: Icons.error_outline_rounded);
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _choose(int choiceIndex) async {
    final sim = _sim;
    if (sim == null || _loading) return;
    setState(() => _loading = true);
    try {
      final userId = context.read<AppProvider>().user?.id ?? 'demo-hero';
      final data = WatchSyncManager.kIsTesting
          ? {
              'isCorrect': choiceIndex == 1,
              'stageScore': choiceIndex == 1 ? 100 : 35,
              'explanation': 'Luôn giữ nguyên tắc Buddy-Pair và Rendezvous khi Ambush Risk ≥ 60.',
              'isCompleted': true,
              'averageScore': 100,
              'cmeAwarded': 5,
            }
          : await ApiService.instance.submitHeroAiSimulatorAnswer(
              userId: userId,
              sessionId: sim['sessionId'].toString(),
              stageIndex: _stageIdx,
              choiceIndex: choiceIndex,
            );
      if (!mounted) return;
      setState(() => _lastFeedback = data);
    } catch (e) {
      if (mounted) {
        TopToast.show(context, message: 'Lỗi chấm giả lập: $e', icon: Icons.error_outline_rounded);
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF0F172A) : Colors.white;
    final fg = isDark ? Colors.white : const Color(0xFF0F172A);
    final muted = isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569);
    final cardBg = isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC);
    final border = isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);

    final stages = (_sim?['stages'] as List? ?? []).whereType<Map>().toList();
    final currentStage = stages.isNotEmpty && _stageIdx < stages.length ? stages[_stageIdx] : null;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.82,
      maxChildSize: 0.94,
      builder: (_, scrollCtrl) => Container(
        key: const Key('hero_ai_simulator_sheet'),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 20),
        child: ListView(
          controller: scrollCtrl,
          children: [
            Row(
              children: [
                const Icon(Icons.psychology_rounded, color: Color(0xFF8B5CF6), size: 22),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Phòng Giả lập Tình huống AI (+CME)',
                    style: TextStyle(color: fg, fontSize: 15.5, fontWeight: FontWeight.w900),
                  ),
                ),
                IconButton(
                  icon: Icon(Icons.close_rounded, color: muted),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            Text(
              'Luyện xử trí thực chiến theo Ngạch & nhận diện Bẫy Kẻ gian để tích lũy điểm CME tái đào tạo.',
              style: TextStyle(color: muted, fontSize: 12),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                ChoiceChip(
                  label: const Text('🏥 Y tế'),
                  selected: _profession == 'MEDICAL_NURSE',
                  onSelected: (_) => setState(() => _profession = 'MEDICAL_NURSE'),
                ),
                ChoiceChip(
                  label: const Text('🛡️ An ninh'),
                  selected: _profession == 'POLICE_SECURITY',
                  onSelected: (_) => setState(() => _profession = 'POLICE_SECURITY'),
                ),
                ChoiceChip(
                  label: const Text('🚒 PCCC/CNCH'),
                  selected: _profession == 'FIRE_RESCUE',
                  onSelected: (_) => setState(() => _profession = 'FIRE_RESCUE'),
                ),
                ChoiceChip(
                  label: const Text('🤝 Tình nguyện viên'),
                  selected: _profession == 'COMMUNITY_VOLUNTEER',
                  onSelected: (_) => setState(() => _profession = 'COMMUNITY_VOLUNTEER'),
                ),
                ChoiceChip(
                  label: const Text('🚨 Chống Bẫy Kẻ gian'),
                  selected: _difficulty == 'ANTI_AMBUSH',
                  onSelected: (v) => setState(() => _difficulty = v ? 'ANTI_AMBUSH' : 'STANDARD'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                key: const Key('hero_ai_sim_start_btn'),
                onPressed: _loading ? null : _start,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF7C3AED),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                icon: const Icon(Icons.play_arrow_rounded),
                label: Text(_sim == null ? 'Khởi chạy Kịch bản Giả lập AI' : 'Tạo Kịch bản Mới'),
              ),
            ),
            if (_sim != null && currentStage != null) ...[
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(13),
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _sim!['title']?.toString() ?? '',
                      style: TextStyle(color: fg, fontSize: 14, fontWeight: FontWeight.w900),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _sim!['setting']?.toString() ?? '',
                      style: TextStyle(color: muted, fontSize: 11.5, height: 1.35),
                    ),
                    const Divider(height: 18),
                    Text(
                      currentStage['stageTitle']?.toString() ?? '',
                      style: const TextStyle(color: Color(0xFF7C3AED), fontSize: 12.5, fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      currentStage['situation']?.toString() ?? '',
                      style: TextStyle(color: fg, fontSize: 13, fontWeight: FontWeight.w700, height: 1.35),
                    ),
                    const SizedBox(height: 10),
                    for (final opt in (currentStage['options'] as List? ?? []).whereType<Map>())
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: SizedBox(
                          width: double.infinity,
                          child: OutlinedButton(
                            onPressed: _loading || _lastFeedback != null
                                ? null
                                : () => _choose(opt['optionIndex'] as int),
                            style: OutlinedButton.styleFrom(
                              alignment: Alignment.centerLeft,
                              padding: const EdgeInsets.all(11),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                            child: Text(
                              opt['text']?.toString() ?? '',
                              style: TextStyle(color: fg, fontSize: 12.5, height: 1.3),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
            if (_lastFeedback != null) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(13),
                decoration: BoxDecoration(
                  color: (_lastFeedback!['isCorrect'] == true
                          ? const Color(0xFF10B981)
                          : const Color(0xFFF59E0B))
                      .withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: _lastFeedback!['isCorrect'] == true
                        ? const Color(0xFF10B981)
                        : const Color(0xFFF59E0B),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _lastFeedback!['isCorrect'] == true
                          ? '✅ Xử trí chuẩn xác (${_lastFeedback!['stageScore']} điểm)'
                          : '⚠️ Cần rút kinh nghiệm (${_lastFeedback!['stageScore']} điểm)',
                      style: TextStyle(color: fg, fontWeight: FontWeight.w900, fontSize: 13),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _lastFeedback!['explanation']?.toString() ?? '',
                      style: TextStyle(color: fg, fontSize: 12, height: 1.35),
                    ),
                    if (_lastFeedback!['isCompleted'] == true) ...[
                      const SizedBox(height: 8),
                      Text(
                        '🏅 Hoàn thành kịch bản · Điểm TB: ${_lastFeedback!['averageScore']}/100 · Cộng +${_lastFeedback!['cmeAwarded'] ?? 0} điểm CME!',
                        style: const TextStyle(color: Color(0xFF10B981), fontSize: 12.5, fontWeight: FontWeight.w900),
                      ),
                    ] else if (_stageIdx + 1 < stages.length) ...[
                      const SizedBox(height: 8),
                      ElevatedButton(
                        onPressed: () => setState(() {
                          _stageIdx += 1;
                          _lastFeedback = null;
                        }),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF7C3AED),
                          foregroundColor: Colors.white,
                        ),
                        child: const Text('Sang Chặng tiếp theo →'),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
