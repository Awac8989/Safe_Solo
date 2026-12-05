import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/providers/app_provider.dart';
import '../../core/widgets/top_toast.dart';
import '../../services/api_service.dart';
import '../../services/chat_service.dart';
import '../../services/family_circle_service.dart';
import '../messenger/messenger_page.dart';

/// Màn hình Vòng Tròn Gia Đình — hiển thị 100% thành viên thật & Chỉ số An tâm từ Backend
class FamilyCircleHubPage extends StatefulWidget {
  const FamilyCircleHubPage({super.key});

  @override
  State<FamilyCircleHubPage> createState() => _FamilyCircleHubPageState();
}

class _FamilyCircleHubPageState extends State<FamilyCircleHubPage> {
  final _family = FamilyCircleService.instance;
  Map<String, dynamic>? _peaceOfMind;

  @override
  void initState() {
    super.initState();
    _family.addListener(_onUpdate);
    WidgetsBinding.instance.addPostFrameCallback((_) => _refreshRealData());
  }

  Future<void> _refreshRealData() async {
    if (!mounted) return;
    final provider = context.read<AppProvider>();
    _family.syncFromProvider(provider);
    final userId = provider.user?.id;
    if (userId != null && userId.isNotEmpty) {
      try {
        final data = await ApiService.instance.getPeaceOfMindIndex(userId);
        if (mounted) {
          setState(() => _peaceOfMind = data);
          _family.syncFromProvider(provider, peaceOfMind: data);
        }
      } catch (_) {}
    }
  }

  @override
  void dispose() {
    _family.removeListener(_onUpdate);
    super.dispose();
  }

  void _onUpdate() {
    if (mounted) setState(() {});
  }

  Future<void> _callPhone(String phone) async {
    final clean = phone.replaceAll(RegExp(r'[^0-9+]'), '');
    if (clean.isEmpty) return;
    final uri = Uri(scheme: 'tel', path: clean);
    try {
      await launchUrl(uri);
    } catch (_) {}
  }

  Future<void> _openFamilyGroupChat() async {
    final provider = context.read<AppProvider>();
    try {
      final room = await ChatService.instance.getOrCreateFamilyRoom(
        token: provider.authToken,
        userId: provider.user?.id,
      );
      if (!mounted) return;
      final roomId = (room['id'] ?? room['_id'] ?? '').toString();
      if (roomId.isEmpty) return;
      final rawParticipants = room['participants'] is List ? room['participants'] as List : const [];
      final participants = rawParticipants
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => RealChatRoomScreen(
            roomId: roomId,
            roomTitle: (room['displayTitle'] ?? room['title'] ?? 'Gia đình SafeSolo').toString(),
            roomType: 'GROUP',
            isFamilyRoom: true,
            participants: participants,
            memberCount: (room['memberCount'] as num?)?.toInt() ?? participants.length,
            onlineCount: (room['onlineCount'] as num?)?.toInt() ?? 0,
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        TopToast.show(context, message: 'Không thể mở Nhóm Gia đình: $e', icon: Icons.error_outline_rounded);
      }
    }
  }

  Future<void> _openDirectChatWithMember(FamilyMemberProfile member) async {
    final provider = context.read<AppProvider>();
    try {
      final room = await ChatService.instance.getOrCreateDirectRoom(
        token: provider.authToken,
        userId: provider.user?.id,
        targetUserId: member.userId,
        targetPhone: (member.userId == null || member.userId!.isEmpty) ? member.phone : null,
      );
      if (!mounted) return;
      final roomId = (room['id'] ?? room['_id'] ?? '').toString();
      if (roomId.isEmpty) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => RealChatRoomScreen(
            roomId: roomId,
            roomTitle: member.name,
            roomType: 'DIRECT',
            peerId: member.userId,
            peerPhone: member.phone,
            peerOnline: member.isOnline,
            isFamilyContact: true,
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        TopToast.show(context, message: 'Không thể nhắn tin trực tiếp: $e', icon: Icons.info_outline_rounded);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final members = _family.members;
    final peaceScore = _peaceOfMind?['peaceOfMindIndex'];

    return Scaffold(
      backgroundColor: const Color(0xFF0F172A),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: const Text(
          'Vòng Tròn Gia Đình & Người Bảo Hộ',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
        ),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.white),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: RefreshIndicator(
        onRefresh: _refreshRealData,
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF1E3A8A), Color(0xFF059669)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                children: [
                  const Icon(Icons.family_restroom_rounded, color: Colors.white, size: 36),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          peaceScore != null
                              ? 'Chỉ Số An Tâm Gia Đình: $peaceScore/100'
                              : 'Vòng Tròn Bảo Vệ Thật',
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _peaceOfMind?['statusLabel']?.toString() ??
                              'Hiển thị đúng chủ tài khoản & Người bảo hộ đã lưu trong hồ sơ.',
                          style: const TextStyle(color: Colors.white70, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                key: const Key('family_circle_open_group_chat_btn'),
                onPressed: _openFamilyGroupChat,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF059669),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                icon: const Icon(Icons.forum_rounded, size: 19),
                label: const Text(
                  'Mở Nhóm Chat Gia Đình trong Messenger',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
                ),
              ),
            ),
            const SizedBox(height: 18),
            if (members.isEmpty)
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: const Color(0xFF1E293B),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  children: [
                    const Icon(Icons.group_add_rounded, color: Colors.white54, size: 42),
                    const SizedBox(height: 10),
                    const Text(
                      'Chưa có Người Bảo Hộ nào được thêm',
                      style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Hãy thêm hoặc gửi link mời /invite cho bố mẹ, bạn thân để hình thành Vòng Tròn An Tâm thật.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white70, fontSize: 12),
                    ),
                    const SizedBox(height: 14),
                    ElevatedButton.icon(
                      onPressed: () => Navigator.pushNamed(context, '/network'),
                      icon: const Icon(Icons.person_add_alt_1_rounded),
                      label: const Text('Thêm & Mời Người Bảo Hộ'),
                    ),
                  ],
                ),
              )
            else ...[
              Text(
                'Thành viên đã liên kết (${members.length}):',
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15),
              ),
              const SizedBox(height: 12),
              ...members.map(_buildMemberCard),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildMemberCard(FamilyMemberProfile member) {
    final isSelf = member.relationship == 'Bản thân';
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: const Color(0xFF1E293B),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: member.isSafe ? const Color(0xFF334155) : const Color(0xFFEF4444),
        ),
      ),
      child: Row(
        children: [
          CircleAvatar(
            backgroundColor: const Color(0xFF10B981).withValues(alpha: 0.2),
            child: Icon(
              isSelf ? Icons.shield_rounded : Icons.person_rounded,
              color: const Color(0xFF34D399),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  member.name,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14.5),
                ),
                Text(
                  '${member.relationship} · ${member.phone}',
                  style: const TextStyle(color: Colors.white60, fontSize: 11.5),
                ),
                if (member.alertMessage != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    member.alertMessage!,
                    style: const TextStyle(color: Color(0xFF93C5FD), fontSize: 11.5),
                  ),
                ],
              ],
            ),
          ),
          if (!isSelf && (member.userId != null || member.phone.isNotEmpty))
            IconButton(
              tooltip: 'Nhắn tin',
              icon: const Icon(Icons.chat_bubble_rounded, color: Color(0xFF60A5FA)),
              onPressed: () => _openDirectChatWithMember(member),
            ),
          if (!isSelf && member.phone.isNotEmpty)
            IconButton(
              tooltip: 'Gọi điện',
              icon: const Icon(Icons.call_rounded, color: Color(0xFF34D399)),
              onPressed: () => _callPhone(member.phone),
            ),
        ],
      ),
    );
  }
}
