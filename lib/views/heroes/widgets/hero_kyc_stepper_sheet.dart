import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../../../core/providers/app_provider.dart';
import '../../../core/widgets/top_toast.dart';
import '../../../services/api_service.dart';
import '../../../services/watch_sync_manager.dart';

/// ============================================================================
/// NHÓM 35 — QUY TRÌNH KYC HIỆP SĨ 4 BƯỚC THEO 6 NGẠCH (TIER S / A / B)
/// Bước 1: Chọn 1 trong 6 Ngạch & Xem Phạm vi Hành nghề (Scope of Practice)
/// Bước 2: Chụp CCCD 2 mặt + Live Challenge Selfie + Chứng chỉ (theo ngạch)
/// Bước 3: Làm Bài Sát Hạch Chuyên Môn Thích Ứng 20 câu đúng Ngạch (Server-Graded)
/// Bước 4: Cam kết Điều 87 Luật KCB 2023 & Nộp hồ sơ (kèm AI Vision Pre-Screen)
/// ============================================================================

class HeroKycStepperSheet extends StatefulWidget {
  const HeroKycStepperSheet({super.key, this.onSubmitted});

  final VoidCallback? onSubmitted;

  static Future<bool?> show(BuildContext context, {VoidCallback? onSubmitted}) {
    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => HeroKycStepperSheet(onSubmitted: onSubmitted),
    );
  }

  @override
  State<HeroKycStepperSheet> createState() => _HeroKycStepperSheetState();
}

class _HeroKycStepperSheetState extends State<HeroKycStepperSheet> {
  final ImagePicker _picker = ImagePicker();
  int _step = 0; // 0..3

  static const List<Map<String, dynamic>> _tracks = [
    {
      'code': 'MEDICAL_NURSE',
      'tierGroup': 'TIER_S',
      'tierLabel': 'Tier S · Chuyên nghiệp',
      'specialtyTier': 'TIER_PARAMEDIC_MEDIC',
      'title': 'Bác sĩ / Điều dưỡng / 115',
      'subtitle': 'CCHN KCB · Ngưỡng thi ≥17/20 · Không tập sự',
      'requiresCert': true,
      'probation': 0,
      'color': 0xFF10B981,
      'icon': Icons.medical_services_rounded,
      'guardrail': 'Ưu tiên ca Ngừng tim, Đột quỵ, Chấn thương nặng. Không tự trấn áp vũ khí.',
      'defaultCred': 'Chứng chỉ Hành nghề Khám bệnh, chữa bệnh (CCHN)',
      'defaultOrg': 'Bộ Y tế / Sở Y tế',
    },
    {
      'code': 'FIRE_RESCUE',
      'tierGroup': 'TIER_S',
      'tierLabel': 'Tier S · Chuyên nghiệp',
      'specialtyTier': 'TIER_FIRE_RESCUE',
      'title': 'Lính Cứu hỏa / PCCC & CNCH',
      'subtitle': 'Thẻ ngành PCCC · Ngưỡng thi ≥17/20 · Không tập sự',
      'requiresCert': true,
      'probation': 0,
      'color': 0xFFEF4444,
      'icon': Icons.local_fire_department_rounded,
      'guardrail': 'Ưu tiên Cháy nổ, Ngập sâu, Mắc kẹt, Cứu đuối. Luôn ngắt nguồn điện/gas.',
      'defaultCred': 'Chứng nhận Nghiệp vụ PCCC & CNCH',
      'defaultOrg': 'Cục Cảnh sát PCCC & CNCH',
    },
    {
      'code': 'POLICE_SECURITY',
      'tierGroup': 'TIER_S',
      'tierLabel': 'Tier S · Chuyên nghiệp',
      'specialtyTier': 'TIER_POLICE_SECURITY',
      'title': 'Công an / An ninh Nghiệp vụ',
      'subtitle': 'Thẻ ngành / Xác nhận đơn vị · Thi ≥17/20',
      'requiresCert': true,
      'probation': 0,
      'color': 0xFF6366F1,
      'icon': Icons.local_police_rounded,
      'guardrail': 'Ưu tiên ca An ninh, Theo dõi, Duress, Nghi bẫy Buddy-Pair. Bàn giao 113.',
      'defaultCred': 'Thẻ ngành / Giấy xác nhận Đơn vị An ninh',
      'defaultOrg': 'Bộ Công an / Công an địa phương',
    },
    {
      'code': 'RED_CROSS_FIRST_AID',
      'tierGroup': 'TIER_A',
      'tierLabel': 'Tier A · Chuyên viên',
      'specialtyTier': 'TIER_BLS_FIRST_AID',
      'title': 'Chuyên viên Sơ cứu CTĐ / CPR',
      'subtitle': 'Chứng chỉ Chữ thập đỏ / AHA BLS · Thi ≥16/20',
      'requiresCert': true,
      'probation': 0,
      'color': 0xFFF59E0B,
      'icon': Icons.health_and_safety_rounded,
      'guardrail': 'Thực hiện CPR/AED, cầm máu, dị vật. Không dùng thuốc kê đơn/xâm lấn.',
      'defaultCred': 'Chứng chỉ Sơ cấp cứu Hội Chữ thập đỏ / AHA BLS',
      'defaultOrg': 'Hội Chữ thập đỏ Việt Nam',
    },
    {
      'code': 'WILDERNESS_EXPLORER',
      'tierGroup': 'TIER_A',
      'tierLabel': 'Tier A · Chuyên viên',
      'specialtyTier': 'TIER_WILDERNESS_EXPLORER',
      'title': 'Chuyên viên Địa hình / Thiên tai',
      'subtitle': 'Chứng chỉ WFR / Cứu hộ địa hình · Thi ≥16/20',
      'requiresCert': true,
      'probation': 0,
      'color': 0xFF0EA5E9,
      'icon': Icons.terrain_rounded,
      'guardrail': 'Ưu tiên Thiên tai, Ngập lụt, Lạc rừng, Hành trình quá hạn.',
      'defaultCred': 'Chứng chỉ Cứu hộ Địa hình & Thiên tai (WFR)',
      'defaultOrg': 'Tổ chức Huấn luyện Cứu hộ WFR',
    },
    {
      'code': 'COMMUNITY_VOLUNTEER',
      'tierGroup': 'TIER_B',
      'tierLabel': 'Tier B · Tình nguyện viên',
      'specialtyTier': 'TIER_COMMUNITY_VOLUNTEER',
      'title': 'Tình nguyện viên Cộng đồng',
      'subtitle': 'Không cần CCHN · Thi ≥16/20 · Tập sự 2 ca kèm Mentor',
      'requiresCert': false,
      'probation': 2,
      'color': 0xFF14B8A6,
      'icon': Icons.volunteer_activism_rounded,
      'guardrail': 'Tập sự 2 ca (P3 hoặc đi cùng Mentor). CẤM đi đơn lẻ vào ca bạo lực/nghi bẫy!',
      'defaultCred': 'Hồ sơ Tình nguyện viên Cộng đồng SafeSolo',
      'defaultOrg': 'Hội đồng Kiểm định SafeSolo TOC',
    },
  ];

  String _selectedCode = 'COMMUNITY_VOLUNTEER';
  final TextEditingController _cccdCtrl = TextEditingController();
  final TextEditingController _certNumCtrl = TextEditingController();
  final TextEditingController _unitCtrl = TextEditingController();
  final TextEditingController _expCtrl = TextEditingController(text: '1');

  XFile? _frontImg;
  XFile? _backImg;
  XFile? _selfieImg;
  XFile? _certImg;

  String? _challengeCode;
  String? _challengePose;
  bool _loadingChallenge = false;

  // Step 3: Adaptive Exam state
  bool _loadingExam = false;
  Map<String, dynamic>? _examSession;
  final Map<String, String> _selectedAnswers = {};
  Map<String, dynamic>? _examResult;
  bool _examPassed = false;

  // Step 4: Scope & Submit
  bool _scopeAgreed = true;
  bool _submitting = false;

  Map<String, dynamic> get _currentTrack =>
      _tracks.firstWhere((t) => t['code'] == _selectedCode, orElse: () => _tracks.last);

  @override
  void dispose() {
    _cccdCtrl.dispose();
    _certNumCtrl.dispose();
    _unitCtrl.dispose();
    _expCtrl.dispose();
    super.dispose();
  }

  Future<void> _generateChallenge() async {
    final userId = context.read<AppProvider>().user?.id ?? 'demo-user';
    setState(() => _loadingChallenge = true);
    try {
      if (WatchSyncManager.kIsTesting) {
        setState(() {
          _challengeCode = 'SS-7492';
          _challengePose = 'Giơ 2 ngón tay cạnh khuôn mặt kèm mã SS-7492';
        });
      } else {
        final data = await ApiService.instance.createHeroKycChallenge(userId: userId);
        if (!mounted) return;
        setState(() {
          _challengeCode = data['code']?.toString() ?? 'SS-7492';
          _challengePose = data['poseInstruction']?.toString() ?? 'Chụp chân dung kèm mã xác thực';
        });
      }
    } catch (e) {
      if (mounted) {
        TopToast.show(context, message: 'Không tạo được mã thử thách: $e', icon: Icons.error_outline_rounded);
      }
    } finally {
      if (mounted) setState(() => _loadingChallenge = false);
    }
  }

  Future<void> _pickImage(String slot) async {
    try {
      final picked = await _picker.pickImage(
        source: slot == 'selfie' ? ImageSource.camera : ImageSource.gallery,
        imageQuality: 80,
      );
      if (picked == null || !mounted) return;
      setState(() {
        if (slot == 'front') _frontImg = picked;
        if (slot == 'back') _backImg = picked;
        if (slot == 'selfie') _selfieImg = picked;
        if (slot == 'cert') _certImg = picked;
      });
    } catch (_) {
      if (mounted) {
        TopToast.show(context, message: 'Không thể mở thư viện ảnh/camera.', icon: Icons.camera_alt_outlined);
      }
    }
  }

  Future<void> _startExam() async {
    final userId = context.read<AppProvider>().user?.id ?? 'demo-user';
    setState(() {
      _loadingExam = true;
      _examResult = null;
      _selectedAnswers.clear();
    });
    try {
      if (WatchSyncManager.kIsTesting) {
        setState(() {
          _examSession = {
            'sessionId': 'EXM-TEST-01',
            'passThreshold': _currentTrack['tierGroup'] == 'TIER_S' ? 17 : 16,
            'questions': [
              {
                'order': 1,
                'questionId': 'TEST-Q1',
                'axis': 'CORE_DOMAIN',
                'critical': true,
                'prompt': 'Nguyên tắc vàng 3S đầu tiên khi tiếp cận hiện trường SOS là gì?',
                'options': [
                  {'optionId': 'OPT_A', 'label': 'A', 'text': 'Đánh giá an toàn hiện trường (Scene Safety) trước khi tiếp cận'},
                  {'optionId': 'OPT_B', 'label': 'B', 'text': 'Chạy thẳng vào không cần quan sát'},
                ],
              },
            ],
          };
        });
      } else {
        final session = await ApiService.instance.startAdaptiveHeroExam(
          userId: userId,
          professionCategory: _selectedCode,
        );
        if (!mounted) return;
        setState(() => _examSession = session);
      }
    } catch (e) {
      if (mounted) {
        TopToast.show(context, message: '$e', icon: Icons.warning_amber_rounded);
      }
    } finally {
      if (mounted) setState(() => _loadingExam = false);
    }
  }

  Future<void> _submitExam() async {
    final session = _examSession;
    if (session == null) return;
    final questions = (session['questions'] as List? ?? []);
    if (_selectedAnswers.length < questions.length) {
      TopToast.show(
        context,
        message: 'Vui lòng chọn đáp án cho đủ ${questions.length} câu hỏi.',
        icon: Icons.info_outline_rounded,
      );
      return;
    }

    setState(() => _loadingExam = true);
    try {
      final userId = context.read<AppProvider>().user?.id ?? 'demo-user';
      final answersList = _selectedAnswers.entries
          .map((e) => {'questionId': e.key, 'selectedOptionId': e.value})
          .toList();
      final resp = WatchSyncManager.kIsTesting
          ? {
              'message': 'Đạt chuẩn sát hạch!',
              'data': {
                'isPassed': true,
                'totalScore': 19,
                'totalQuestions': 20,
                'coreDomainScore': 11,
                'legalSafetyScore': 4,
                'antiFraudScore': 4,
                'criticalSafetyPassed': true,
              },
            }
          : await ApiService.instance.submitAdaptiveHeroExam(
              userId: userId,
              sessionId: session['sessionId'].toString(),
              answers: answersList,
            );
      if (!mounted) return;
      final data = (resp['data'] as Map<String, dynamic>?) ?? {};
      final passed = data['isPassed'] == true;
      setState(() {
        _examResult = data;
        _examPassed = passed;
      });
      TopToast.show(
        context,
        message: resp['message']?.toString() ?? (passed ? 'Đạt sát hạch!' : 'Chưa đạt sát hạch'),
        icon: passed ? Icons.verified_rounded : Icons.error_outline_rounded,
      );
    } catch (e) {
      if (mounted) {
        TopToast.show(context, message: 'Lỗi chấm bài: $e', icon: Icons.error_outline_rounded);
      }
    } finally {
      if (mounted) setState(() => _loadingExam = false);
    }
  }

  Future<void> _submitFinalKyc() async {
    if (_submitting) return;
    if (_frontImg == null || _backImg == null) {
      TopToast.show(context, message: 'Cần đủ ảnh CCCD mặt trước & mặt sau.', icon: Icons.badge_outlined);
      return;
    }
    if (_currentTrack['requiresCert'] == true && _certImg == null) {
      TopToast.show(context, message: 'Ngạch này bắt buộc ảnh chứng chỉ/thẻ ngành.', icon: Icons.card_membership_rounded);
      return;
    }
    if (!_examPassed) {
      TopToast.show(context, message: 'Vui lòng vượt qua bài sát hạch chuyên môn ở Bước 3 trước.', icon: Icons.quiz_outlined);
      return;
    }
    if (!_scopeAgreed) {
      TopToast.show(context, message: 'Vui lòng xác nhận cam kết Phạm vi hành nghề.', icon: Icons.gavel_rounded);
      return;
    }

    setState(() => _submitting = true);
    try {
      final userId = context.read<AppProvider>().user?.id;
      if (!WatchSyncManager.kIsTesting) {
        await ApiService.instance.uploadKycDocuments(
          frontPath: _frontImg!.path,
          backPath: _backImg!.path,
          selfiePath: _selfieImg?.path,
          certificatePath: _certImg?.path,
          nationalIdNumber: _cccdCtrl.text.trim(),
          challengeCode: _challengeCode,
          professionCategory: _selectedCode,
          specialtyTier: _currentTrack['specialtyTier'].toString(),
          credentialName: _currentTrack['defaultCred'].toString(),
          issuingAuthority: _currentTrack['defaultOrg'].toString(),
          certificateNumber: _certNumCtrl.text.trim().isEmpty ? null : _certNumCtrl.text.trim(),
          workingUnit: _unitCtrl.text.trim().isEmpty ? null : _unitCtrl.text.trim(),
          yearsOfExperience: int.tryParse(_expCtrl.text.trim()) ?? 1,
          scopeOfPracticeAgreed: _scopeAgreed,
          userId: userId,
        );
      }
      if (!mounted) return;
      widget.onSubmitted?.call();
      TopToast.show(
        context,
        message: 'Đã nộp hồ sơ KYC 4 lớp + AI Tiền kiểm! Trung tâm TOC sẽ thẩm định sớm.',
        icon: Icons.verified_user_rounded,
      );
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        TopToast.show(context, message: '$e', icon: Icons.error_outline_rounded);
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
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

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.88,
      maxChildSize: 0.96,
      minChildSize: 0.55,
      builder: (_, scrollCtrl) => Container(
        key: const Key('hero_kyc_stepper_sheet'),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
        ),
        child: Column(
          children: [
            const SizedBox(height: 10),
            Container(
              width: 44,
              height: 4,
              decoration: BoxDecoration(
                color: muted.withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(99),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 14, 8),
              child: Row(
                children: [
                  const Icon(Icons.verified_user_rounded, color: Color(0xFF0EA5E9), size: 22),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Thẩm định KYC Hiệp sĩ 6 Ngạch',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: fg, fontSize: 15.5, fontWeight: FontWeight.w900),
                        ),
                        Text(
                          'Bước ${_step + 1}/4 · Chống giả mạo SHA-256 & AI Pre-Screen',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: muted, fontSize: 11.5),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.close_rounded, color: muted),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            // Stepper progress pills
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Row(
                children: List.generate(4, (i) {
                  final active = i <= _step;
                  return Expanded(
                    child: GestureDetector(
                      onTap: () => setState(() => _step = i),
                      child: Container(
                        height: 5,
                        margin: EdgeInsets.only(right: i < 3 ? 6 : 0),
                        decoration: BoxDecoration(
                          color: active ? const Color(0xFF0EA5E9) : border,
                          borderRadius: BorderRadius.circular(99),
                        ),
                      ),
                    ),
                  );
                }),
              ),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: ListView(
                controller: scrollCtrl,
                padding: const EdgeInsets.fromLTRB(18, 4, 18, 24),
                children: [
                  if (_step == 0) _buildStep1Tracks(fg, muted, cardBg, border),
                  if (_step == 1) _buildStep2Documents(fg, muted, cardBg, border),
                  if (_step == 2) _buildStep3AdaptiveExam(fg, muted, cardBg, border),
                  if (_step == 3) _buildStep4ReviewAndSubmit(fg, muted, cardBg, border),
                ],
              ),
            ),
            Container(
              padding: EdgeInsets.fromLTRB(18, 10, 18, 12 + MediaQuery.of(context).padding.bottom),
              decoration: BoxDecoration(
                color: bg,
                border: Border(top: BorderSide(color: border)),
              ),
              child: Row(
                children: [
                  if (_step > 0)
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => setState(() => _step -= 1),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        child: const Text('Quay lại', style: TextStyle(fontWeight: FontWeight.w700)),
                      ),
                    ),
                  if (_step > 0) const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: ElevatedButton(
                      key: const Key('hero_kyc_next_or_submit_btn'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _step == 3 ? const Color(0xFF10B981) : const Color(0xFF0284C7),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: _submitting
                          ? null
                          : () {
                              if (_step < 3) {
                                setState(() => _step += 1);
                              } else {
                                _submitFinalKyc();
                              }
                            },
                      child: Text(
                        _step < 3
                            ? 'Tiếp tục (Bước ${_step + 2}/4)'
                            : (_submitting ? 'Đang gửi & AI Tiền kiểm...' : 'Nộp Hồ sơ KYC 4 Lớp'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStep1Tracks(Color fg, Color muted, Color cardBg, Color border) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Chọn đúng Ngạch Nghiệp vụ của bạn',
          style: TextStyle(color: fg, fontSize: 14, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 4),
        Text(
          'Hệ thống sẽ tự điều chỉnh bộ giấy tờ, ngân hàng đề thi 20 câu và phạm vi điều phối an toàn theo đúng năng lực thực tế.',
          style: TextStyle(color: muted, fontSize: 12, height: 1.35),
        ),
        const SizedBox(height: 12),
        for (final track in _tracks) ...[
          Builder(
            builder: (_) {
              final selected = track['code'] == _selectedCode;
              final accent = Color(track['color'] as int);
              return GestureDetector(
                key: Key('kyc_track_${track['code']}'),
                onTap: () => setState(() {
                  _selectedCode = track['code'] as String;
                  _examSession = null;
                  _examResult = null;
                  _examPassed = false;
                }),
                child: Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: selected ? accent.withValues(alpha: 0.12) : cardBg,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: selected ? accent : border, width: selected ? 1.6 : 1),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(track['icon'] as IconData, color: accent, size: 20),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  track['title'] as String,
                                  style: TextStyle(color: fg, fontSize: 13.5, fontWeight: FontWeight.w800),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: accent.withValues(alpha: 0.18),
                                    borderRadius: BorderRadius.circular(99),
                                  ),
                                  child: Text(
                                    track['tierLabel'] as String,
                                    style: TextStyle(color: accent, fontSize: 10, fontWeight: FontWeight.w800),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              track['subtitle'] as String,
                              style: TextStyle(color: muted, fontSize: 11.5, fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              track['guardrail'] as String,
                              style: TextStyle(color: muted, fontSize: 11, height: 1.3),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        selected ? Icons.check_circle_rounded : Icons.radio_button_off_rounded,
                        color: selected ? accent : muted,
                        size: 20,
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ],
      ],
    );
  }

  Widget _buildStep2Documents(Color fg, Color muted, Color cardBg, Color border) {
    final requiresCert = _currentTrack['requiresCert'] == true;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Hồ sơ Chống giả mạo 4 lớp (${_currentTrack['title']})',
          style: TextStyle(color: fg, fontSize: 14, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _cccdCtrl,
          keyboardType: TextInputType.number,
          style: TextStyle(color: fg, fontSize: 13),
          decoration: InputDecoration(
            labelText: 'Số CCCD 12 số (băm HMAC chống nhân bản nick)',
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            isDense: true,
          ),
        ),
        const SizedBox(height: 10),
        // Live Challenge Selfie Box
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFF0EA5E9).withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFF0EA5E9).withValues(alpha: 0.35)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.face_retouching_natural_rounded, color: Color(0xFF0EA5E9), size: 18),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Live Challenge Selfie (Chống Deepfake / Ảnh mạng)',
                      style: TextStyle(color: fg, fontSize: 12.5, fontWeight: FontWeight.w800),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              if (_challengeCode != null) ...[
                Text(
                  'Mã phiên (TTL 15p): $_challengeCode',
                  style: const TextStyle(color: Color(0xFF0284C7), fontSize: 14, fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 2),
                Text(_challengePose ?? '', style: TextStyle(color: muted, fontSize: 11.5)),
                const SizedBox(height: 8),
              ],
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ElevatedButton.icon(
                    key: const Key('kyc_generate_challenge_btn'),
                    onPressed: _loadingChallenge ? null : _generateChallenge,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0284C7),
                      foregroundColor: Colors.white,
                      visualDensity: VisualDensity.compact,
                    ),
                    icon: const Icon(Icons.refresh_rounded, size: 16),
                    label: Text(_challengeCode == null ? 'Tạo mã thử thách' : 'Đổi mã mới'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _pickImage('selfie'),
                    style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
                    icon: Icon(_selfieImg != null ? Icons.check_circle_rounded : Icons.camera_alt_rounded, size: 16),
                    label: Text(_selfieImg != null ? 'Đã chụp Selfie' : 'Chụp Live Selfie'),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _uploadTile('CCCD Mặt trước *', _frontImg != null, () => _pickImage('front'), fg, cardBg, border),
            _uploadTile('CCCD Mặt sau *', _backImg != null, () => _pickImage('back'), fg, cardBg, border),
            _uploadTile(
              requiresCert ? 'Bằng cấp / Thẻ ngành *' : 'Thẻ SV / Giới thiệu (tùy chọn)',
              _certImg != null,
              () => _pickImage('cert'),
              fg,
              cardBg,
              border,
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              flex: 2,
              child: TextField(
                controller: _certNumCtrl,
                style: TextStyle(color: fg, fontSize: 13),
                decoration: InputDecoration(
                  labelText: requiresCert ? 'Số CCHN / Thẻ ngành' : 'Mã thẻ SV / Định danh (nếu có)',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  isDense: true,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _expCtrl,
                keyboardType: TextInputType.number,
                style: TextStyle(color: fg, fontSize: 13),
                decoration: InputDecoration(
                  labelText: 'Số năm KN',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  isDense: true,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _unitCtrl,
          style: TextStyle(color: fg, fontSize: 13),
          decoration: InputDecoration(
            labelText: 'Đơn vị công tác / Trường học / Khu vực hoạt động',
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            isDense: true,
          ),
        ),
      ],
    );
  }

  Widget _uploadTile(
    String label,
    bool done,
    VoidCallback onTap,
    Color fg,
    Color cardBg,
    Color border,
  ) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: done ? const Color(0xFF10B981).withValues(alpha: 0.12) : cardBg,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: done ? const Color(0xFF10B981) : border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              done ? Icons.check_circle_rounded : Icons.upload_file_rounded,
              size: 16,
              color: done ? const Color(0xFF10B981) : const Color(0xFF0284C7),
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: fg, fontSize: 12, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStep3AdaptiveExam(Color fg, Color muted, Color cardBg, Color border) {
    final questions = (_examSession?['questions'] as List? ?? []).whereType<Map>().toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Sát hạch Chuyên môn Ngạch: ${_currentTrack['title']}',
          style: TextStyle(color: fg, fontSize: 14, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 4),
        Text(
          'Đề 20 câu xáo trộn trên Server: 12 câu Chuyên môn + 4 câu Pháp lý 3S + 4 câu Chống Bẫy Kẻ gian. Không được sai quá 1 câu tử thần!',
          style: TextStyle(color: muted, fontSize: 11.5, height: 1.35),
        ),
        const SizedBox(height: 10),
        if (_examSession == null)
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              key: const Key('kyc_start_adaptive_exam_btn'),
              onPressed: _loadingExam ? null : _startExam,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF6366F1),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.quiz_rounded, size: 18),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      _loadingExam ? 'Đang tạo đề thi ngẫu nhiên...' : 'Bắt đầu Sát hạch (20 phút)',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (_examResult != null) ...[
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: (_examPassed ? const Color(0xFF10B981) : const Color(0xFFEF4444)).withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: _examPassed ? const Color(0xFF10B981) : const Color(0xFFEF4444)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _examPassed
                      ? '✅ ĐẠT CHUẨN: ${_examResult!['totalScore']}/${_examResult!['totalQuestions']} điểm'
                      : '❌ CHƯA ĐẠT: ${_examResult!['totalScore']}/${_examResult!['totalQuestions']} điểm',
                  style: TextStyle(
                    color: _examPassed ? const Color(0xFF10B981) : const Color(0xFFEF4444),
                    fontWeight: FontWeight.w900,
                    fontSize: 13.5,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Chuyên môn: ${_examResult!['coreDomainScore']}/12 · Pháp lý 3S: ${_examResult!['legalSafetyScore']}/4 · Chống bẫy: ${_examResult!['antiFraudScore']}/4',
                  style: TextStyle(color: fg, fontSize: 11.5, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        ],
        if (questions.isNotEmpty) ...[
          for (final item in questions) ...[
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        'Câu ${item['order']}',
                        style: const TextStyle(color: Color(0xFF0284C7), fontSize: 11.5, fontWeight: FontWeight.w800),
                      ),
                      if (item['critical'] == true)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                          decoration: BoxDecoration(
                            color: const Color(0xFFEF4444).withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: const Text(
                            'An toàn trọng yếu',
                            style: TextStyle(color: Color(0xFFEF4444), fontSize: 9.5, fontWeight: FontWeight.w800),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    item['prompt']?.toString() ?? '',
                    style: TextStyle(color: fg, fontSize: 12.5, fontWeight: FontWeight.w700, height: 1.35),
                  ),
                  const SizedBox(height: 6),
                  for (final opt in (item['options'] as List? ?? []).whereType<Map>())
                    InkWell(
                      onTap: () => setState(() {
                        _selectedAnswers[item['questionId'].toString()] = opt['optionId'].toString();
                      }),
                      child: Container(
                        margin: const EdgeInsets.only(top: 5),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        decoration: BoxDecoration(
                          color: _selectedAnswers[item['questionId'].toString()] == opt['optionId'].toString()
                              ? const Color(0xFF0284C7).withValues(alpha: 0.14)
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: _selectedAnswers[item['questionId'].toString()] == opt['optionId'].toString()
                                ? const Color(0xFF0284C7)
                                : border,
                          ),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${opt['label']}. ',
                              style: TextStyle(color: fg, fontWeight: FontWeight.w800, fontSize: 12),
                            ),
                            Expanded(
                              child: Text(
                                opt['text']?.toString() ?? '',
                                style: TextStyle(color: fg, fontSize: 12, height: 1.3),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              key: const Key('kyc_submit_adaptive_exam_btn'),
              onPressed: _loadingExam ? null : _submitExam,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF10B981),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.fact_check_rounded, size: 18),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      'Nộp bài & Chấm điểm (${_selectedAnswers.length}/${questions.length})',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildStep4ReviewAndSubmit(Color fg, Color muted, Color cardBg, Color border) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Xác nhận Hồ sơ & Cam kết Hành nghề',
          style: TextStyle(color: fg, fontSize: 14, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _summaryRow('Ngạch đăng ký', '${_currentTrack['title']} (${_currentTrack['tierGroup']})', fg, muted),
              _summaryRow('Chế độ tập sự', _currentTrack['probation'] == 0 ? 'Không cần tập sự' : 'Bắt buộc 2 ca kèm Mentor / P3', fg, muted),
              _summaryRow('CCCD 2 mặt', (_frontImg != null && _backImg != null) ? 'Đã tải đủ ✅' : 'Chưa đủ ⚠️', fg, muted),
              _summaryRow('Live Challenge Selfie', _selfieImg != null ? 'Đã chụp (${_challengeCode ?? 'OK'}) ✅' : 'Khuyến nghị chụp ⚠️', fg, muted),
              _summaryRow('Sát hạch chuyên môn', _examPassed ? 'ĐÃ ĐẠT CHUẨN ✅' : 'Chưa đạt ⚠️', fg, muted),
            ],
          ),
        ),
        const SizedBox(height: 10),
        CheckboxListTile(
          value: _scopeAgreed,
          onChanged: (v) => setState(() => _scopeAgreed = v ?? false),
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          title: Text(
            'Tôi cam kết tuân thủ Điều 87 Luật Khám bệnh, chữa bệnh 2023, đúng Phạm vi hành nghề của ngạch đã chọn, không lạm dụng dữ liệu nạn nhân (Zero-Retention PII) và không gian lận cày điểm thưởng.',
            style: TextStyle(color: fg, fontSize: 12, height: 1.35),
          ),
        ),
      ],
    );
  }

  Widget _summaryRow(String k, String v, Color fg, Color muted) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(flex: 2, child: Text(k, style: TextStyle(color: muted, fontSize: 12))),
          const SizedBox(width: 8),
          Expanded(
            flex: 3,
            child: Text(
              v,
              textAlign: TextAlign.right,
              style: TextStyle(color: fg, fontSize: 12, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}
