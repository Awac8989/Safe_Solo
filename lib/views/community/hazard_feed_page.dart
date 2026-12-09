import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_theme.dart';
import '../../core/providers/app_provider.dart';
import '../../core/widgets/top_toast.dart';
import '../../models/disaster_alert_model.dart';
import '../../models/hazard_report_model.dart';
import '../../services/api_service.dart';
import '../../services/hazard_geofence_guard.dart';
import '../../services/watch_sync_manager.dart';
import '../home/widgets/disaster_alert_detail_sheet.dart';
import 'create_hazard_sheet.dart';

enum _HazardSourceTab { all, admin, community }

/// Nhóm 32: Trung tâm Bản tin Cảnh báo Radar Hợp nhất
/// - Hợp nhất Cảnh báo thiên tai từ Admin 115/114 & Điểm nguy cơ cộng đồng trong 1 màn hình gọn đẹp
/// - Thích ứng 100% Light & Dark Mode, không chứa 5 cảnh báo giả lập cứng mặc định
/// - Định dạng khoảng cách chuẩn (m / km), bộ lọc bán kính 1-10 km gọi API thật, mở bản đồ Google Maps từng điểm
class HazardFeedPage extends StatefulWidget {
  const HazardFeedPage({super.key});

  @override
  State<HazardFeedPage> createState() => _HazardFeedPageState();
}

class _HazardFeedPageState extends State<HazardFeedPage> {
  _HazardSourceTab _sourceTab = _HazardSourceTab.all;
  HazardCategory? _selectedCategory;
  int _radiusMeters = 2000; // Mặc định 2 km, trần tối đa 5 km (Lớp 2 & 3)
  bool _isLoading = false;
  List<HazardReportModel> _hazards = [];

  @override
  void initState() {
    super.initState();
    if (!WatchSyncManager.kIsTesting) {
      _loadHazards();
    }
  }

  Future<void> _loadHazards() async {
    if (!mounted) return;
    setState(() => _isLoading = true);
    try {
      final app = context.read<AppProvider>();
      final loc = app.user?.lastKnownLocation;
      if (loc == null || !HazardGeofenceGuard.isValidCoord(loc.lat, loc.lng)) {
        if (mounted) {
          setState(() {
            _hazards = [];
            _isLoading = false;
          });
        }
        return;
      }
      final list = await ApiService.instance.fetchCommunityHazards(
        lat: loc.lat,
        lng: loc.lng,
        radiusMeters: _radiusMeters,
      );
      if (mounted) {
        final models = list.map((e) => HazardReportModel.fromJson(e)).toList();
        final guarded = HazardGeofenceGuard.filterMapFeed(
          raw: models,
          userLocation: loc,
          feedRadiusMeters: _radiusMeters,
        );
        setState(() {
          _hazards = guarded;
          _isLoading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _refreshAll() async {
    if (WatchSyncManager.kIsTesting) return;
    final app = context.read<AppProvider>();
    await Future.wait([
      _loadHazards(),
      app.refreshNearbyHazards(radiusMeters: _radiusMeters).catchError((_) {}),
      app.refreshDisasterAlerts().catchError((_) {}),
    ]);
  }

  Future<void> _verifyHazard(HazardReportModel report, bool isResolved) async {
    final app = context.read<AppProvider>();
    final userId = app.user?.id;
    HazardReportModel? serverUpdated;
    try {
      if (!WatchSyncManager.kIsTesting) {
        final raw = isResolved
            ? await ApiService.instance.resolveCommunityHazard(report.id, userId: userId)
            : await ApiService.instance.confirmCommunityHazard(report.id, userId: userId);
        if (raw.isNotEmpty) {
          serverUpdated = HazardReportModel.fromJson(raw);
        }
      }
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      final index = _hazards.indexWhere((h) => h.id == report.id);
      if (index != -1) {
        if (serverUpdated != null) {
          if (!serverUpdated.isActiveStatus) {
            _hazards.removeAt(index);
          } else {
            _hazards[index] = serverUpdated.copyWith(
              distanceMeters: report.distanceMeters,
              distanceKm: report.distanceKm,
            );
          }
        } else if (isResolved) {
          _hazards[index] = report.copyWith(resolvedCount: report.resolvedCount + 1);
        } else {
          _hazards[index] = report.copyWith(confirmCount: report.confirmCount + 1);
        }
      }
    });
    if (isResolved) {
      TopToast.show(
        context,
        message: serverUpdated != null && !serverUpdated.isActiveStatus
            ? 'Điểm hiểm họa đã đủ xác nhận an toàn và được gỡ khỏi bản đồ!'
            : 'Đã ghi nhận điểm này đã an toàn / được khắc phục.',
      );
    } else {
      TopToast.show(context, message: 'Đã xác thực nguy cơ vẫn còn tồn tại & gia hạn cảnh báo.');
    }
  }

  String _formatTtlRemaining(DateTime? expiresAt) {
    if (expiresAt == null) return '';
    final diff = expiresAt.difference(DateTime.now());
    if (diff.isNegative || diff.inMinutes <= 0) return 'Sắp hết hạn';
    if (diff.inHours >= 1) {
      final m = diff.inMinutes % 60;
      return m > 0 ? 'Còn ${diff.inHours}h ${m}p' : 'Còn ${diff.inHours}h';
    }
    return 'Còn ${diff.inMinutes}p';
  }

  Future<void> _openPointOnMaps(double lat, double lng) async {
    final uri = Uri.parse('https://www.google.com/maps/search/?api=1&query=$lat,$lng');
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  String _formatDistance(double km) {
    if (km <= 0) return 'Gần bạn';
    if (km < 1.0) return '${(km * 1000).round()} m';
    return '${km.toStringAsFixed(1)} km';
  }

  bool _matchesCategoryForDisaster(DisasterAlertModel d) {
    if (_selectedCategory == null) return true;
    switch (_selectedCategory!) {
      case HazardCategory.flooding:
        return d.category == DisasterCategory.flooding || d.category == DisasterCategory.stormSurge;
      case HazardCategory.landslide:
        return d.category == DisasterCategory.landslide;
      case HazardCategory.roadHazard:
        return d.category == DisasterCategory.roadHazard;
      default:
        return d.category == DisasterCategory.criticalDanger;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final app = context.watch<AppProvider>();
    final disasterAlerts = app.activeDisasterAlerts;
    final userLoc = app.user?.lastKnownLocation;

    // Hợp nhất danh sách cục bộ với danh sách realtime từ AppProvider (Socket hazard:created/updated/resolved)
    final mergedById = <String, HazardReportModel>{};
    for (final h in _hazards) {
      mergedById[h.id] = h;
    }
    for (final h in app.nearbyHazards) {
      mergedById[h.id] = h;
    }
    final activeCommunityPool = HazardGeofenceGuard.filterMapFeed(
      raw: mergedById.values.toList(),
      userLocation: userLoc,
      feedRadiusMeters: _radiusMeters,
    );

    final filteredDisasters = _sourceTab == _HazardSourceTab.community
        ? const <DisasterAlertModel>[]
        : disasterAlerts.where(_matchesCategoryForDisaster).toList();

    final filteredCommunity = activeCommunityPool.where((h) {
      if (_sourceTab == _HazardSourceTab.admin && !h.isAdminBroadcast) return false;
      if (_sourceTab == _HazardSourceTab.community && h.isAdminBroadcast) return false;
      if (_selectedCategory != null && h.category != _selectedCategory) return false;
      return h.effectiveDistanceMeters <= _radiusMeters;
    }).toList()
      ..sort((a, b) {
        if (a.isAdminBroadcast != b.isAdminBroadcast) return a.isAdminBroadcast ? -1 : 1;
        return a.effectiveDistanceMeters.compareTo(b.effectiveDistanceMeters);
      });

    final totalCount = filteredDisasters.length + filteredCommunity.length;
    final surfaceBg = isDark ? AppDarkColors.surface : AppColors.surface;
    final pageBg = isDark ? AppDarkColors.background : AppColors.background;
    final borderColor = isDark ? AppDarkColors.border : AppColors.border;
    final textPrimary = isDark ? AppDarkColors.textPrimary : AppColors.textPrimary;
    final textSecondary = isDark ? AppDarkColors.textSecondary : AppColors.textSecondary;

    return Scaffold(
      backgroundColor: pageBg,
      appBar: AppBar(
        title: const Text(
          'Bản tin Cảnh báo Radar',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
        ),
        backgroundColor: surfaceBg,
        foregroundColor: textPrimary,
        elevation: 0,
        actions: [
          IconButton(
            tooltip: 'Làm mới',
            onPressed: _isLoading ? null : _refreshAll,
            icon: _isLoading
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.primary),
                  )
                : Icon(Icons.refresh_rounded, color: isDark ? AppDarkColors.primaryGlow : AppColors.primary),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('hazard_report_fab'),
        onPressed: () {
          CreateHazardSheet.show(
            context,
            onCreated: (newReport) {
              setState(() => _hazards.insert(0, newReport));
            },
          );
        },
        backgroundColor: AppColors.destructive,
        foregroundColor: Colors.white,
        elevation: 3,
        shape: const StadiumBorder(),
        icon: const Icon(Icons.add_alert_rounded, size: 20),
        label: const Text(
          'BÁO CÁO NGUY CƠ',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5, letterSpacing: 0.3),
        ),
      ),
      body: Column(
        children: [
          // Khu vực điều khiển gọn: 3 tab nguồn + chip danh mục + bán kính
          Container(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            decoration: BoxDecoration(
              color: surfaceBg,
              border: Border(bottom: BorderSide(color: borderColor)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 1. Segmented Source Tabs
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: isDark ? AppDarkColors.cardSoft : const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    children: [
                      _buildSourceTabButton(
                        key: const Key('hazard_tab_all'),
                        label: 'Tất cả',
                        count: disasterAlerts.length + activeCommunityPool.length,
                        selected: _sourceTab == _HazardSourceTab.all,
                        isDark: isDark,
                        onTap: () => setState(() => _sourceTab = _HazardSourceTab.all),
                      ),
                      _buildSourceTabButton(
                        key: const Key('hazard_tab_admin'),
                        label: 'Admin 115/114',
                        count: disasterAlerts.length + activeCommunityPool.where((h) => h.isAdminBroadcast).length,
                        selected: _sourceTab == _HazardSourceTab.admin,
                        isDark: isDark,
                        onTap: () => setState(() => _sourceTab = _HazardSourceTab.admin),
                      ),
                      _buildSourceTabButton(
                        key: const Key('hazard_tab_community'),
                        label: 'Cộng đồng',
                        count: activeCommunityPool.where((h) => !h.isAdminBroadcast).length,
                        selected: _sourceTab == _HazardSourceTab.community,
                        isDark: isDark,
                        onTap: () => setState(() => _sourceTab = _HazardSourceTab.community),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),

                // 2. Category Chips cuộn ngang
                SizedBox(
                  height: 34,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      _buildCategoryPill(
                        label: 'Tất cả',
                        icon: Icons.layers_rounded,
                        color: isDark ? AppDarkColors.primaryGlow : AppColors.primary,
                        selected: _selectedCategory == null,
                        isDark: isDark,
                        onTap: () => setState(() => _selectedCategory = null),
                      ),
                      ...HazardCategory.values.map((cat) {
                        final dummy = HazardReportModel(
                          id: '',
                          authorName: '',
                          title: '',
                          category: cat,
                          lat: 0,
                          lng: 0,
                          createdAt: DateTime.now(),
                        );
                        return _buildCategoryPill(
                          label: dummy.categoryLabel,
                          icon: dummy.categoryIcon,
                          color: dummy.categoryColor,
                          selected: _selectedCategory == cat,
                          isDark: isDark,
                          onTap: () => setState(() => _selectedCategory = cat),
                        );
                      }),
                    ],
                  ),
                ),
                const SizedBox(height: 10),

                // 3. Hàng chọn bán kính 500m - 5 km (trần tối đa 5000m theo Lớp 2)
                Row(
                  children: [
                    Icon(Icons.radar_rounded, size: 15, color: isDark ? AppDarkColors.primaryGlow : AppColors.primary),
                    const SizedBox(width: 5),
                    Text(
                      'Bán kính',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: textSecondary),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: const [
                            (500, '500m'),
                            (1000, '1 km'),
                            (2000, '2 km'),
                            (5000, '5 km'),
                          ].map((opt) {
                            final isSelected = _radiusMeters == opt.$1;
                            return Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: InkWell(
                                key: Key('hazard_feed_radius_${opt.$1}'),
                                borderRadius: BorderRadius.circular(99),
                                onTap: () {
                                  setState(() => _radiusMeters = opt.$1);
                                  if (!WatchSyncManager.kIsTesting) {
                                    _loadHazards();
                                  }
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: isSelected
                                        ? (isDark ? AppDarkColors.primary : AppColors.primary)
                                        : (isDark ? AppDarkColors.cardSoft : const Color(0xFFF1F5F9)),
                                    borderRadius: BorderRadius.circular(99),
                                  ),
                                  child: Text(
                                    opt.$2,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: isSelected ? Colors.white : textSecondary,
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          // Danh sách hợp nhất
          Expanded(
            child: _isLoading && totalCount == 0
                ? const Center(child: CircularProgressIndicator(color: AppColors.primary))
                : RefreshIndicator(
                    onRefresh: _refreshAll,
                    color: AppColors.primary,
                    child: totalCount == 0
                        ? ListView(
                            physics: const AlwaysScrollableScrollPhysics(),
                            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 64),
                            children: [
                              Center(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      width: 68,
                                      height: 68,
                                      decoration: BoxDecoration(
                                        color: AppColors.primary.withValues(alpha: 0.12),
                                        shape: BoxShape.circle,
                                      ),
                                      child: Icon(
                                        Icons.verified_user_rounded,
                                        size: 34,
                                        color: isDark ? AppDarkColors.primaryGlow : AppColors.primary,
                                      ),
                                    ),
                                    const SizedBox(height: 14),
                                    Text(
                                      'Khu vực xung quanh bạn đang an toàn',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 15.5,
                                        color: textPrimary,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      'Không có cảnh báo nguy cơ nào trong bán kính ${_radiusMeters < 1000 ? '${_radiusMeters}m' : '${(_radiusMeters / 1000).round()} km'}.',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(fontSize: 12.5, color: textSecondary),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          )
                        : ListView(
                            physics: const AlwaysScrollableScrollPhysics(),
                            padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
                            children: [
                              for (final d in filteredDisasters)
                                _buildAdminDisasterCard(d, disasterAlerts, isDark),
                              for (final h in filteredCommunity)
                                _buildCommunityHazardCard(h, isDark),
                            ],
                          ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildSourceTabButton({
    required Key key,
    required String label,
    required int count,
    required bool selected,
    required bool isDark,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: InkWell(
        key: key,
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 6),
          decoration: BoxDecoration(
            color: selected
                ? (isDark ? AppDarkColors.card : Colors.white)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            boxShadow: selected && !isDark
                ? const [BoxShadow(color: Color(0x12000000), blurRadius: 6, offset: Offset(0, 2))]
                : const [],
          ),
          child: Text(
            count > 0 ? '$label ($count)' : label,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
              color: selected
                  ? (isDark ? Colors.white : AppColors.textPrimary)
                  : (isDark ? AppDarkColors.textSecondary : AppColors.textSecondary),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCategoryPill({
    required String label,
    required IconData icon,
    required Color color,
    required bool selected,
    required bool isDark,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: InkWell(
        borderRadius: BorderRadius.circular(99),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: selected
                ? color.withValues(alpha: isDark ? 0.28 : 0.16)
                : (isDark ? AppDarkColors.cardSoft : const Color(0xFFF1F5F9)),
            borderRadius: BorderRadius.circular(99),
            border: Border.all(
              color: selected
                  ? color
                  : (isDark ? AppDarkColors.border : const Color(0xFFE2E8F0)),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 13.5, color: selected ? color : (isDark ? AppDarkColors.textSecondary : AppColors.textSecondary)),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                  color: selected
                      ? (isDark ? Colors.white : color)
                      : (isDark ? AppDarkColors.textSecondary : AppColors.textPrimary),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAdminDisasterCard(
    DisasterAlertModel alert,
    List<DisasterAlertModel> allAlerts,
    bool isDark,
  ) {
    final alertColor = alert.severityColor;
    final cardBg = isDark ? const Color(0xFF1D1317) : const Color(0xFFFFF8F8);
    final borderColor = isDark ? alertColor.withValues(alpha: 0.45) : const Color(0xFFFECACA);
    final titleColor = isDark ? Colors.white : const Color(0xFF991B1B);
    final subColor = isDark ? AppDarkColors.textSecondary : const Color(0xFF475569);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor, width: 1.2),
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => DisasterAlertDetailSheet.show(context, alert, allAlerts: allAlerts),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(width: 4, color: alertColor),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(13),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                                    decoration: BoxDecoration(
                                      color: alertColor,
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: const Text(
                                      'ADMIN 115/114',
                                      style: TextStyle(color: Colors.white, fontSize: 9.5, fontWeight: FontWeight.w800),
                                    ),
                                  ),
                                  Text(
                                    alert.categoryLabel,
                                    style: TextStyle(color: alertColor, fontSize: 11, fontWeight: FontWeight.w700),
                                  ),
                                ],
                              ),
                            ),
                            if (alert.distanceKm > 0)
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF0284C7).withValues(alpha: isDark ? 0.22 : 0.10),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  _formatDistance(alert.distanceKm),
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w800,
                                    color: isDark ? const Color(0xFF7DD3FC) : const Color(0xFF0369A1),
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          alert.title,
                          style: TextStyle(color: titleColor, fontSize: 14, fontWeight: FontWeight.w800, height: 1.25),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (alert.address.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              Icon(Icons.location_on_outlined, size: 14, color: subColor),
                              const SizedBox(width: 4),
                              Expanded(
                                child: Text(
                                  alert.address,
                                  style: TextStyle(fontSize: 11.5, color: subColor),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ],
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                alert.evacuationRouteTip.isNotEmpty
                                    ? '➔ ${alert.evacuationRouteTip}'
                                    : (alert.safetyAdvice.isNotEmpty ? alert.safetyAdvice : alert.description),
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: isDark ? const Color(0xFF7DD3FC) : const Color(0xFF0369A1),
                                  fontWeight: FontWeight.w600,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Icon(Icons.chevron_right_rounded, size: 18, color: alertColor),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCommunityHazardCard(HazardReportModel h, bool isDark) {
    final isAdmin = h.isAdminBroadcast;
    final accent = isAdmin ? const Color(0xFFEF4444) : h.categoryColor;
    final cardBg = isDark
        ? (isAdmin ? const Color(0xFF1D1317) : AppDarkColors.card)
        : (isAdmin ? const Color(0xFFFFF8F8) : AppColors.card);
    final borderColor = isDark
        ? (isAdmin ? accent.withValues(alpha: 0.45) : AppDarkColors.border)
        : (isAdmin ? const Color(0xFFFECACA) : AppColors.border);
    final titleColor = isDark ? AppDarkColors.textPrimary : AppColors.textPrimary;
    final subColor = isDark ? AppDarkColors.textSecondary : AppColors.textSecondary;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor),
        boxShadow: isDark
            ? const []
            : const [BoxShadow(color: Color(0x0A000000), blurRadius: 10, offset: Offset(0, 3))],
      ),
      clipBehavior: Clip.antiAlias,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(width: 4, color: accent),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(13),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: accent.withValues(alpha: isDark ? 0.22 : 0.12),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(h.categoryIcon, size: 13, color: accent),
                                    const SizedBox(width: 4),
                                    Text(
                                      h.categoryLabel,
                                      style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: accent),
                                    ),
                                  ],
                                ),
                              ),
                              if (isAdmin)
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFDC2626),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: const Text(
                                    'ADMIN',
                                    style: TextStyle(color: Colors.white, fontSize: 9.5, fontWeight: FontWeight.w800),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                          decoration: BoxDecoration(
                            color: isDark ? AppDarkColors.cardSoft : const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            _formatDistance(h.distanceKm),
                            style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: subColor),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      h.title,
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: titleColor, height: 1.25),
                    ),
                    if (h.description.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        h.description,
                        style: TextStyle(fontSize: 12.2, color: subColor, height: 1.38),
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                    if (h.address.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Icon(Icons.location_on_outlined, size: 13.5, color: subColor),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              h.address,
                              style: TextStyle(fontSize: 11.5, color: subColor),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 10),
                    Divider(height: 1, color: borderColor),
                    const SizedBox(height: 8),
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        Text(
                          'Bởi ${h.authorName}${h.expiresAt != null ? ' · ${_formatTtlRemaining(h.expiresAt)}' : ''}',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: subColor),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            _miniVoteChip(
                              icon: Icons.warning_amber_rounded,
                              label: 'Vẫn còn nguy hiểm (${h.confirmCount})',
                              color: AppColors.destructive,
                              isDark: isDark,
                              onTap: () => _verifyHazard(h, false),
                            ),
                            _miniVoteChip(
                              icon: Icons.check_circle_outline_rounded,
                              label: 'Đã an toàn (${h.resolvedCount})',
                              color: AppColors.success,
                              isDark: isDark,
                              onTap: () => _verifyHazard(h, true),
                            ),
                            InkWell(
                              borderRadius: BorderRadius.circular(8),
                              onTap: () => _openPointOnMaps(h.lat, h.lng),
                              child: Container(
                                padding: const EdgeInsets.all(5),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF0284C7).withValues(alpha: isDark ? 0.22 : 0.10),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Icon(
                                  Icons.map_outlined,
                                  size: 15,
                                  color: isDark ? const Color(0xFF7DD3FC) : const Color(0xFF0369A1),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _miniVoteChip({
    required IconData icon,
    required String label,
    required Color color,
    required bool isDark,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
        decoration: BoxDecoration(
          color: color.withValues(alpha: isDark ? 0.20 : 0.10),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 12.5, color: color),
            const SizedBox(width: 3),
            Text(
              label,
              style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: color),
            ),
          ],
        ),
      ),
    );
  }
}
