import 'package:flutter/foundation.dart';

import '../core/providers/app_provider.dart';

enum FamilyMemberTier {
  child,
  elderly,
  soloAdult,
}

class FamilyMemberProfile {
  const FamilyMemberProfile({
    required this.id,
    required this.name,
    required this.relationship,
    required this.tier,
    required this.phone,
    this.avatarUrl,
    required this.lastKnownLat,
    required this.lastKnownLng,
    required this.lastUpdated,
    required this.isSafe,
    this.alertMessage,
  });

  final String id;
  final String name;
  final String relationship;
  final FamilyMemberTier tier;
  final String phone;
  final String? avatarUrl;
  final double lastKnownLat;
  final double lastKnownLng;
  final DateTime lastUpdated;
  final bool isSafe;
  final String? alertMessage;
}

/// Service Vòng Tròn Gia Đình chạy từ dữ liệu thật của User & EmergencyContacts (không còn nhân vật giả lập).
class FamilyCircleService extends ChangeNotifier {
  FamilyCircleService._();
  static final FamilyCircleService instance = FamilyCircleService._();

  final List<FamilyMemberProfile> _members = [];
  List<FamilyMemberProfile> get members => List.unmodifiable(_members);

  /// Đồng bộ thành viên thật từ AppProvider (chủ tài khoản + danh sách Người bảo hộ thật)
  void syncFromProvider(AppProvider provider, {Map<String, dynamic>? peaceOfMind}) {
    final user = provider.user;
    final next = <FamilyMemberProfile>[];

    if (user != null) {
      final loc = user.lastKnownLocation;
      final peaceScore = peaceOfMind?['peaceOfMindIndex'];
      final peaceLabel = peaceOfMind?['statusLabel']?.toString();
      next.add(
        FamilyMemberProfile(
          id: user.id,
          name: user.name.isNotEmpty ? user.name : 'Tài khoản của bạn',
          relationship: 'Bản thân',
          tier: FamilyMemberTier.soloAdult,
          phone: user.phoneNumber,
          lastKnownLat: loc?.lat ?? 0,
          lastKnownLng: loc?.lng ?? 0,
          lastUpdated: user.lastCheckinTime ?? DateTime.now(),
          isSafe: user.currentStatus.toUpperCase() != 'SOS',
          alertMessage: peaceLabel != null
              ? '$peaceLabel${peaceScore != null ? " ($peaceScore/100)" : ""}'
              : 'Chu kỳ Dead-Man ${user.graceHours}h · Trạng thái ${user.currentStatus}',
        ),
      );

      for (final contact in user.emergencyContacts) {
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
