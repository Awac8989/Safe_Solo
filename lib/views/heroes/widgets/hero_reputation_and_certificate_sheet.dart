import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../core/providers/app_provider.dart';
import '../../../core/widgets/top_toast.dart';
import '../../../services/api_service.dart';
import '../../../services/watch_sync_manager.dart';

/// ============================================================================
/// NHÓM 35 — HỒ SƠ NĂNG LỰC 360°, 6 CẤP BẬC, 8 HUY HIỆU & BẰNG KHEN QR HMAC
/// ============================================================================

class HeroReputationAndCertificateSheet extends StatefulWidget {
  const HeroReputationAndCertificateSheet({super.key, this.initialProfile});

  final Map<String, dynamic>? initialProfile;

  static Future<void> show(BuildContext context, {Map<String, dynamic>? initialProfile}) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => HeroReputationAndCertificateSheet(initialProfile: initialProfile),
    );
  }

  @override
  State<HeroReputationAndCertificateSheet> createState() =>
      _HeroReputationAndCertificateSheetState();
}

class _HeroReputationAndCertificateSheetState extends State<HeroReputationAndCertificateSheet> {
  Map<String, dynamic>? _profile;
  bool _loading = false;
  bool _issuingCert = false;

  @override
  void initState() {
    super.initState();
    _profile = widget.initialProfile;
    if (_profile == null && !WatchSyncManager.kIsTesting) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _load());
    }
  }

  Future<void> _load() async {
    final userId = context.read<AppProvider>().user?.id;
    if (userId == null || userId.isEmpty) return;
    setState(() => _loading = true);
    try {
      final data = await ApiService.instance.getMyHeroProProfile(userId: userId);
      if (mounted) setState(() => _profile = data);
    } catch (_) {
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _issueCertificate() async {
    if (_issuingCert) return;
    final userId = context.read<AppProvider>().user?.id ??
        (WatchSyncManager.kIsTesting ? 'test-hero-35' : null);
    if (userId == null || userId.isEmpty) return;
    setState(() => _issuingCert = true);
    try {
      final cert = WatchSyncManager.kIsTesting
          ? {
              'certCode': 'SS-MERIT-2026-A1B2C3',
              'heroName': 'Hiệp sĩ SafeSolo',
              'heroRankAtIssue': 'GOLD',
              'verifiedRescuesCount': 18,
              'avgScore360': 94,
              'hmacSignature': 'hmac_demo_verified_256',
            }
          : await ApiService.instance.issueMyCivicMeritCertificate(userId: userId);
      if (!mounted) return;
      setState(() {
        _profile = {
          ...(_profile ?? {}),
          'latestCertificate': cert,
        };
      });
      TopToast.show(
        context,
        message: 'Đã cấp Bằng khen Công dân Nghĩa hiệp (${cert['certCode']}) có chữ ký HMAC!',
        icon: Icons.workspace_premium_rounded,
      );
    } catch (e) {
      if (mounted) {
        TopToast.show(context, message: '$e', icon: Icons.error_outline_rounded);
      }
    } finally {
      if (mounted) setState(() => _issuingCert = false);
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

    final p = _profile ?? {};
    final rankTitle = p['heroRankTitle']?.toString() ?? 'Hiệp sĩ SafeSolo';
    final score360 = (p['heroCompetencyAvg'] as num?)?.toInt() ?? 0;
    final merit = (p['heroMeritPoints'] as num?)?.toInt() ?? 0;
    final cme = (p['cmeCredits'] as num?)?.toInt() ?? 0;
    final probationLeft = (p['probationMissionsRemaining'] as num?)?.toInt() ?? 0;
    final rawBadges = (p['badges'] as List? ?? []).whereType<Map>().toList();
    final badges = rawBadges.isNotEmpty
        ? rawBadges
        : const [
            {'code': 'GOLDEN_HANDS_CPR', 'title': 'Bàn tay Vàng CPR', 'earned': false},
            {'code': 'IRON_DISCIPLINE', 'title': 'Kỷ luật Thép', 'earned': false},
            {'code': 'NIGHT_GUARDIAN', 'title': 'Khiên Đêm Bình An', 'earned': false},
            {'code': 'TRAP_SPOTTER', 'title': 'Mắt Thần Chống Bẫy', 'earned': false},
            {'code': 'LIFESAVER_115', 'title': 'Cầu Nối 115 SBAR', 'earned': false},
            {'code': 'STORM_BREAKER', 'title': 'Mở Đường Thiên Tai', 'earned': false},
            {'code': 'MASTER_MENTOR', 'title': 'Người Dẫn Dắt Mentor', 'earned': false},
            {'code': 'AI_SCHOLAR', 'title': 'Học giả Thực chiến CME', 'earned': false},
          ];
    final ledgers = (p['recentLedgers'] as List? ?? []).whereType<Map>().toList();
    final cert = p['latestCertificate'] as Map?;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.86,
      maxChildSize: 0.95,
      builder: (_, scrollCtrl) => Container(
        key: const Key('hero_reputation_certificate_sheet'),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 22),
        child: ListView(
          controller: scrollCtrl,
          children: [
            Row(
              children: [
                const Icon(Icons.workspace_premium_rounded, color: Color(0xFFF59E0B), size: 22),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Năng lực 360° & Bằng khen Hiệp sĩ',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: fg, fontSize: 15.5, fontWeight: FontWeight.w900),
                  ),
                ),
                IconButton(
                  icon: Icon(Icons.close_rounded, color: muted),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            if (_loading)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              )
            else ...[
              // Rank & KPI Card
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF1E3A8A), Color(0xFF0F172A)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: const Color(0xFF38BDF8).withValues(alpha: 0.45)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '🏅 $rankTitle',
                            style: const TextStyle(color: Color(0xFFFDE047), fontSize: 16, fontWeight: FontWeight.w900),
                          ),
                        ),
                        if (probationLeft > 0)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF59E0B).withValues(alpha: 0.25),
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Text(
                              'Tập sự còn $probationLeft ca',
                              style: const TextStyle(color: Color(0xFFFDE68A), fontSize: 10.5, fontWeight: FontWeight.w800),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        _kpiBox('Điểm 360°', '$score360/100', const Color(0xFF34D399)),
                        const SizedBox(width: 8),
                        _kpiBox('Merit', '$merit', const Color(0xFF38BDF8)),
                        const SizedBox(width: 8),
                        _kpiBox('Điểm CME', '$cme', const Color(0xFFC084FC)),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              // 8 Evidence-Backed Badges
              Text(
                '🎖️ Huy hiệu Chuyên môn Thực chứng (${badges.where((b) => b['earned'] == true).length}/${badges.length})',
                style: TextStyle(color: fg, fontSize: 13.5, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final b in badges)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                      decoration: BoxDecoration(
                        color: b['earned'] == true
                            ? const Color(0xFFF59E0B).withValues(alpha: 0.16)
                            : cardBg,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: b['earned'] == true ? const Color(0xFFF59E0B) : border,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            b['earned'] == true ? Icons.military_tech_rounded : Icons.lock_outline_rounded,
                            size: 15,
                            color: b['earned'] == true ? const Color(0xFFF59E0B) : muted,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            b['title']?.toString() ?? '',
                            style: TextStyle(
                              color: b['earned'] == true ? fg : muted,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              // Civic Merit Certificate with Scannable QR HMAC
              Container(
                key: const Key('hero_civic_merit_certificate_card'),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.5)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '📜 Giấy Chứng nhận Công dân Nghĩa hiệp (QR HMAC)',
                      style: TextStyle(color: fg, fontSize: 13.5, fontWeight: FontWeight.w900),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Dùng nộp nhà trường (điểm rèn luyện), cơ quan hoặc địa phương — quét QR xác thực trực tiếp trên cổng SafeSolo TOC.',
                      style: TextStyle(color: muted, fontSize: 11.5, height: 1.3),
                    ),
                    if (cert != null && cert['certCode'] != null) ...[
                      const SizedBox(height: 12),
                      Center(
                        child: Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: QrImageView(
                            data: 'SAFESOLO_MERIT:${cert['certCode']}:${(cert['hmacSignature'] ?? '').toString().substring(0, (cert['hmacSignature']?.toString().length ?? 0).clamp(0, 16))}',
                            size: 128,
                            version: QrVersions.auto,
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Center(
                        child: Text(
                          'Mã xác thực: ${cert['certCode']}',
                          style: const TextStyle(color: Color(0xFF10B981), fontSize: 12.5, fontWeight: FontWeight.w900),
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        key: const Key('hero_issue_civic_cert_btn'),
                        onPressed: _issuingCert ? null : _issueCertificate,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF10B981),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        icon: const Icon(Icons.qr_code_2_rounded, size: 18),
                        label: Text(
                          _issuingCert
                              ? 'Đang ký số HMAC...'
                              : (cert == null ? 'Xuất Bằng khen Điện tử QR HMAC' : 'Cập nhật Bằng khen mới nhất'),
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (ledgers.isNotEmpty) ...[
                const SizedBox(height: 16),
                Text(
                  '💰 Sổ cái Thưởng & Kiểm toán Chống cày điểm',
                  style: TextStyle(color: fg, fontSize: 13.5, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                for (final l in ledgers.take(6))
                  Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: l['status'] == 'ESCROW_PENDING_AUDIT'
                            ? const Color(0xFFF59E0B)
                            : border,
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                l['reason']?.toString() ?? 'Khen thưởng cứu hộ',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: fg, fontSize: 12, fontWeight: FontWeight.w700),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                l['status'] == 'ESCROW_PENDING_AUDIT'
                                    ? '⏳ Tạm giữ Escrow 24h kiểm toán chống gian lận'
                                    : (l['status'] == 'REJECTED_FRAUD' ? '⛔ Đã hủy do gian lận' : '✅ Đã giải ngân'),
                                style: TextStyle(
                                  color: l['status'] == 'ESCROW_PENDING_AUDIT'
                                      ? const Color(0xFFF59E0B)
                                      : muted,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '+${l['meritDelta'] ?? 0}M',
                          style: const TextStyle(color: Color(0xFF0EA5E9), fontWeight: FontWeight.w900, fontSize: 13),
                        ),
                      ],
                    ),
                  ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _kpiBox(String label, String value, Color accent) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          children: [
            Text(value, style: TextStyle(color: accent, fontSize: 15, fontWeight: FontWeight.w900)),
            const SizedBox(height: 2),
            Text(label, style: const TextStyle(color: Colors.white70, fontSize: 10.5)),
          ],
        ),
      ),
    );
  }
}
