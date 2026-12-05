import 'package:flutter/foundation.dart';

import '../core/providers/app_provider.dart';
import 'friend_service.dart';

enum FamilyMemberTier {
  child,
  elderly,
  soloAdult,
}

class FamilyMemberProfile {
  const FamilyMemberProfile({
    required this.id,
    this.userId,
    required this.name,
    required this.relationship,
    required this.tier,
    required this.phone,
    this.avatarUrl,
    required this.lastKnownLat,
    required this.lastKnownLng,
    required this.lastUpdated,
    required this.isSafe,
    this.isOnline = false,
    this.alertMessage,
  });

  final String id;
  final String? userId;
  final String name;
  final String relationship;
  final FamilyMemberTier tier;
  final String phone;
  final String? avatarUrl;
  final double lastKnownLat;
  final double lastKnownLng;
  final DateTime lastUpdated;
  final bool isSafe;
  final bool isOnline;
  final String? alertMessage;
}

/// Service Vòng Tròn Gia Đình chạy từ dữ liệu thật của User, EmergencyContacts & Bạn bè GUARDIAN_SOS.
class FamilyCircleService extends ChangeNotifier {
  FamilyCircleService._();
  static final FamilyCircleService instance = FamilyCircleService._();

  final List<FamilyMemberProfile> _members = [];
  List<FamilyMemberProfile> get members => List.unmodifiable(_members);

  /// Đồng bộ thành viên thật từ AppProvider + FriendService (GUARDIAN_SOS)
  void syncFromProvider(AppProvider provider, {Map<String, dynamic>? peaceOfMind}) {
    final user = provider.user;
    final next = <FamilyMemberProfile>[];
    final seenPhones = <String>{};
    final seenUserIds = <String>{};

    if (user != null) {
      seenUserIds.add(user.id);
      final loc = user.lastKnownLocation;
      final peaceScore = peaceOfMind?['peaceOfMindIndex'];
      final peaceLabel = peaceOfMind?['statusLabel']?.toString();
      next.add(
        FamilyMemberProfile(
          id: user.id,
          userId: user.id,
          name: user.name.isNotEmpty ? user.name : 'Tài khoản của bạn',
          relationship: 'Bản thân',
          tier: FamilyMemberTier.soloAdult,
          phone: user.phoneNumber,
          lastKnownLat: loc?.lat ?? 0,
          lastKnownLng: loc?.lng ?? 0,
          lastUpdated: user.lastCheckinTime ?? DateTime.now(),
          isSafe: user.currentStatus.toUpperCase() != 'SOS',
          isOnline: true,
          alertMessage: peaceLabel != null
              ? '$peaceLabel${peaceScore != null ? " ($peaceScore/100)" : ""}'
              : 'Chu kỳ Dead-Man ${user.graceHours}h · Trạng thái ${user.currentStatus}',
        ),
      );

      // 1. Hợp nhất bạn bè đã gắn nhãn Bảo hộ SOS (GUARDIAN_SOS) để nhắn tin & gọi trực tiếp
      for (final f in FriendService.instance.friends) {
        final relType = (f['relationshipType'] ?? '').toString().toUpperCase();
        if (relType != 'GUARDIAN_SOS') continue;
        final fid = (f['id'] ?? '').toString().trim();
        if (fid.isEmpty || seenUserIds.contains(fid)) continue;
        seenUserIds.add(fid);
        final fPhone = (f['phoneNumber'] ?? '').toString().trim();
        final digits = fPhone.replaceAll(RegExp(r'\D'), '');
        if (digits.isNotEmpty) seenPhones.add(digits);
        final status = (f['currentStatus'] ?? 'SAFE').toString().toUpperCase();
        next.add(
          FamilyMemberProfile(
            id: fid,
            userId: fid,
            name: (f['fullName'] ?? 'Người thân').toString(),
            relationship: '🛡️ Bảo hộ SOS',
            tier: FamilyMemberTier.soloAdult,
            phone: fPhone,
            avatarUrl: f['avatar']?.toString(),
            lastKnownLat: 0,
            lastKnownLng: 0,
            lastUpdated: DateTime.now(),
            isSafe: status != 'SOS',
            isOnline: f['isOnline'] == true,
            alertMessage: f['isOnline'] == true
                ? '● Đang hoạt động · Đã liên kết Nhóm Gia đình'
                : 'Đã liên kết Nhóm Gia đình SafeSolo',
          ),
        );
      }

      // 2. Hợp nhất Người bảo hộ từ EmergencyContacts (tránh trùng SĐT)
      for (final contact in user.emergencyContacts) {
        final digits = contact.phone.replaceAll(RegExp(r'\D'), '');
        if (digits.isNotEmpty && seenPhones.contains(digits)) continue;
        if (digits.isNotEmpty) seenPhones.add(digits);
        final lowerRel = contact.relation.toLowerCase();
        final tier = (lowerRel.contains('bố') || lowerRel.contains('ba') || lowerRel.contains('mẹ') || lowerRel.contains('ông') || lowerRel.contains('bà'))
            ? FamilyMemberTier.elderly
            : (lowerRel.contains('con') || lowerRel.contains('bé'))
                ? FamilyMemberTier.child
                : FamilyMemberTier.soloAdult;
        next.add(
          FamilyMemberProfile(
            id: 'guardian_${contact.phone}',
            name: contact.name,
            relationship: contact.relation,
            tier: tier,
            phone: contact.phone,
            lastKnownLat: 0,
            lastKnownLng: 0,
            lastUpdated: DateTime.now(),
            isSafe: true,
            alertMessage: 'Người bảo hộ ưu tiên #${contact.priority} · SĐT ${contact.phone}',
          ),
        );
      }
    }

    _members
      ..clear()
      ..addAll(next);
    notifyListeners();
  }
}
