import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:provider/provider.dart';

import '../../core/app_theme.dart';
import '../../core/providers/app_provider.dart';
import '../../core/widgets/top_toast.dart';
import '../../models/hazard_report_model.dart';
import '../../services/api_service.dart';
import '../../services/watch_sync_manager.dart';

/// Nhóm 32: Hộp thoại Báo cáo Nguy cơ 1 Chạm
/// - Thích ứng 100% Light & Dark Mode
/// - Lưới chip chọn loại nguy cơ trực quan + gợi ý tiêu đề nhanh 1 chạm
/// - Đọc tọa độ GPS thật từ tài khoản hoặc Geolocator (không hardcode tọa độ giả)
class CreateHazardSheet extends StatefulWidget {
  const CreateHazardSheet({super.key, this.onCreated});

  final void Function(HazardReportModel report)? onCreated;

  static Future<void> show(
    BuildContext context, {
    void Function(HazardReportModel report)? onCreated,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => CreateHazardSheet(onCreated: onCreated),
    );
  }

  @override
  State<CreateHazardSheet> createState() => _CreateHazardSheetState();
}

class _CreateHazardSheetState extends State<CreateHazardSheet> {
  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _descController = TextEditingController();
  HazardCategory _category = HazardCategory.flooding;
  bool _isAnonymous = false;
  bool _isSubmitting = false;
  bool _isLocatingGps = false;
  double? _realLat;
  double? _realLng;
  double? _gpsAccuracyMeters;
  DateTime? _gpsCapturedAt;
  String? _gpsError;

  static const Map<HazardCategory, List<String>> _quickSuggestions = {
    HazardCategory.flooding: [
      'Đường ngập sâu nửa bánh xe',
      'Nước tràn hẻm, xe máy dễ chết máy',
      'Cống tắc gây ngập lớn sau mưa',
    ],
    HazardCategory.darkRoad: [
      'Đoạn đường mất đèn rất tối',
      'Hẻm vắng ít người qua lại',
      'Đèn đường hỏng kéo dài',
    ],
    HazardCategory.landslide: [
      'Sạt lở đất đá tràn xuống đường',
      'Bờ kè có dấu hiệu nứt sụt',
    ],
    HazardCategory.suspiciousPerson: [
      'Có đối tượng khả nghi lảng vảng',
      'Nghi vấn bám đuôi khu vực vắng',
    ],
    HazardCategory.roadHazard: [
      'Hố ga / công trình hở không rào chắn',
      'Cây ngã chắn ngang đường',
    ],
    HazardCategory.accident: [
      'Tai nạn giao thông gây ùn tắc',
      'Sự cố va chạm cần tránh hướng này',
    ],
    HazardCategory.other: [
      'Khu vực nguy cơ cần cẩn trọng',
    ],
  };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _hydrateRealGps();
    });
  }

  Future<void> _hydrateRealGps() async {
    AppProvider? app;
    try {
      app = Provider.of<AppProvider>(context, listen: false);
    } catch (_) {
      app = null;
    }
    final userLoc = app?.user?.lastKnownLocation;
    if (userLoc != null && (userLoc.lat != 0 || userLoc.lng != 0)) {
      if (mounted) {
        setState(() {
          _realLat = userLoc.lat;
          _realLng = userLoc.lng;
          _gpsAccuracyMeters ??= 25.0;
          _gpsCapturedAt ??= userLoc.updatedAt ?? DateTime.now();
        });
      }
    }
    if (WatchSyncManager.kIsTesting) return;

    if (mounted) {
      setState(() {
        _isLocatingGps = true;
        _gpsError = null;
      });
    }
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        if (mounted) {
          setState(() {
            _isLocatingGps = false;
            _gpsError = 'Vui lòng bật GPS để xác thực vị trí báo cáo.';
          });
        }
        return;
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        if (mounted) {
          setState(() {
            _isLocatingGps = false;
            _gpsError = 'Ứng dụng cần quyền GPS thật để gửi báo cáo hiểm họa.';
          });
        }
        return;
      }
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 8),
        ),
      );
      if (mounted && (pos.latitude != 0 || pos.longitude != 0)) {
        setState(() {
          _realLat = pos.latitude;
          _realLng = pos.longitude;
          _gpsAccuracyMeters = pos.accuracy;
          _gpsCapturedAt = DateTime.now();
          _isLocatingGps = false;
          _gpsError = pos.accuracy > 100
              ? 'Sai số GPS hiện tại ±${pos.accuracy.round()}m (> 100m). Vui lòng thử lấy lại GPS.'
              : null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _isLocatingGps = false;
          if (_realLat == null || _realLng == null) {
            _gpsError = 'Không thể lấy tọa độ GPS thật lúc này. Vui lòng thử lại.';
          }
        });
      }
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    _descController.dispose();
    super.dispose();
  }

  String _categoryToApi(HazardCategory cat) {
    switch (cat) {
      case HazardCategory.darkRoad:
        return 'DARK_ROAD';
      case HazardCategory.suspiciousPerson:
        return 'SUSPICIOUS_PERSON';
      case HazardCategory.roadHazard:
        return 'ROAD_HAZARD';
      case HazardCategory.flooding:
        return 'FLOODING';
      case HazardCategory.landslide:
        return 'LANDSLIDE';
      case HazardCategory.accident:
        return 'ACCIDENT';
      case HazardCategory.other:
        return 'ROAD_HAZARD';
    }
  }

  Future<void> _submit() async {
    final title = _titleController.text.trim();
    if (title.isEmpty) {
      TopToast.show(
        context,
        message: 'Vui lòng nhập hoặc chọn nhanh tiêu đề cảnh báo',
        icon: Icons.error_outline_rounded,
      );
      return;
    }

    // Lớp 1 (Client Guard): tuyệt đối không fallback tọa độ giả Q1; bắt buộc GPS thật & accuracy <= 100m
    if (_realLat == null || _realLng == null || (_realLat == 0 && _realLng == 0)) {
      TopToast.show(
        context,
        message: 'Chưa có tọa độ GPS thật. Hãy bấm lấy lại vị trí trước khi gửi.',
        icon: Icons.gps_off_rounded,
      );
      return;
    }
    final acc = _gpsAccuracyMeters ?? 25.0;
    if (acc > 100) {
      TopToast.show(
        context,
        message: 'Sai số GPS hiện tại (±${acc.round()}m) vượt 100m. Vui lòng ra nơi thoáng và lấy lại GPS.',
        icon: Icons.gps_not_fixed_rounded,
      );
      return;
    }
    final capturedAt = _gpsCapturedAt ?? DateTime.now();
    if (!WatchSyncManager.kIsTesting &&
        DateTime.now().difference(capturedAt).inSeconds > 120) {
      TopToast.show(
        context,
        message: 'Tọa độ GPS đã cũ quá 2 phút. Đang cập nhật lại GPS...',
        icon: Icons.refresh_rounded,
      );
      await _hydrateRealGps();
      return;
    }

    setState(() => _isSubmitting = true);
    final lat = _realLat!;
    final lng = _realLng!;
    final addrLabel = 'Vị trí GPS (${lat.toStringAsFixed(4)}, ${lng.toStringAsFixed(4)})';

    try {
      final app = context.read<AppProvider>();
      final userId = app.user?.id;

      final res = await ApiService.instance.createCommunityHazard(
        title: title,
        description: _descController.text.trim(),
        category: _categoryToApi(_category),
        lat: lat,
        lng: lng,
        reporterLocation: {
          'lat': lat,
          'lng': lng,
          'accuracyMeters': acc,
          'capturedAt': capturedAt.toIso8601String(),
        },
        address: addrLabel,
        isAnonymous: _isAnonymous,
        userId: userId,
      );

      final report = HazardReportModel.fromJson(res);
      widget.onCreated?.call(report);

      if (!mounted) return;
      Navigator.pop(context);
      TopToast.show(
        context,
        message: report.isDeduplicated
            ? 'Đã gộp xác nhận vào cảnh báo cùng khu vực (x${report.confirmCount})!'
            : 'Đã gửi cảnh báo nguy cơ lên Radar cộng đồng!',
        icon: report.isDeduplicated ? Icons.merge_type_rounded : Icons.campaign_rounded,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      final msg = e is ApiHttpException
          ? e.message
          : 'Không thể gửi báo cáo lúc này. Vui lòng kiểm tra kết nối và thử lại.';
      TopToast.show(context, message: msg, icon: Icons.error_outline_rounded);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final surfaceBg = isDark ? AppDarkColors.surface : AppColors.surface;
    final inputBg = isDark ? AppDarkColors.cardSoft : AppColors.background;
    final borderColor = isDark ? AppDarkColors.border : AppColors.border;
    final textPrimary = isDark ? AppDarkColors.textPrimary : AppColors.textPrimary;
    final textSecondary = isDark ? AppDarkColors.textSecondary : AppColors.textSecondary;
    final suggestions = _quickSuggestions[_category] ?? const <String>[];

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.9),
      child: Container(
        key: const Key('create_hazard_sheet'),
        padding: EdgeInsets.fromLTRB(18, 12, 18, 20 + bottomInset + MediaQuery.of(context).padding.bottom),
        decoration: BoxDecoration(
          color: surfaceBg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: isDark ? Colors.white24 : const Color(0xFFCBD5E1),
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // Header
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      color: AppColors.destructive.withValues(alpha: isDark ? 0.22 : 0.12),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.add_alert_rounded, color: AppColors.destructive, size: 20),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Báo cáo Nguy cơ Lân cận',
                          style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: textPrimary),
                        ),
                        Text(
                          'Cảnh báo điểm ngập, đường tối hoặc nguy hiểm quanh bạn',
                          style: TextStyle(fontSize: 11.5, color: textSecondary),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: Icon(Icons.close_rounded, color: textSecondary, size: 20),
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
              const SizedBox(height: 10),

              // GPS status pill
              Container(
                key: const Key('create_hazard_gps_pill'),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: (_gpsError != null
                          ? AppColors.destructive
                          : (isDark ? AppDarkColors.primary : AppColors.primary))
                      .withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      _gpsError != null ? Icons.gps_off_rounded : Icons.my_location_rounded,
                      size: 14,
                      color: _gpsError != null
                          ? AppColors.destructive
                          : (isDark ? AppDarkColors.primaryGlow : AppColors.primary),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        _gpsError != null
                            ? _gpsError!
                            : _realLat != null
                                ? 'Đã khóa GPS thật: ${_realLat!.toStringAsFixed(4)}, ${_realLng!.toStringAsFixed(4)}${_gpsAccuracyMeters != null ? ' (±${_gpsAccuracyMeters!.round()}m)' : ''}'
                                : (_isLocatingGps
                                    ? 'Đang lấy tọa độ GPS chính xác...'
                                    : 'Chưa khóa được GPS thật'),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: _gpsError != null
                              ? AppColors.destructive
                              : (isDark ? AppDarkColors.primaryGlow : AppColors.primary),
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (!_isLocatingGps && !WatchSyncManager.kIsTesting) ...[
                      const SizedBox(width: 6),
                      InkWell(
                        onTap: _hydrateRealGps,
                        child: Icon(
                          Icons.refresh_rounded,
                          size: 16,
                          color: isDark ? AppDarkColors.primaryGlow : AppColors.primary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // Lưới chip chọn loại nguy cơ 1 chạm
              Text(
                'Chọn loại nguy cơ:',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: textPrimary),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: HazardCategory.values.map((cat) {
                  final dummy = HazardReportModel(
                    id: '',
                    authorName: '',
                    title: '',
                    category: cat,
                    lat: 0,
                    lng: 0,
                    createdAt: DateTime.now(),
                  );
                  final selected = _category == cat;
                  return InkWell(
                    key: Key('hazard_cat_chip_${cat.name}'),
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => setState(() => _category = cat),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                      decoration: BoxDecoration(
                        color: selected
                            ? dummy.categoryColor.withValues(alpha: isDark ? 0.28 : 0.15)
                            : inputBg,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: selected ? dummy.categoryColor : borderColor,
                          width: selected ? 1.4 : 1,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(dummy.categoryIcon, size: 15, color: dummy.categoryColor),
                          const SizedBox(width: 6),
                          Text(
                            dummy.categoryLabel,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                              color: selected ? (isDark ? Colors.white : dummy.categoryColor) : textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 14),

              // Tiêu đề + gợi ý nhanh 1 chạm
              Text(
                'Tiêu đề cảnh báo:',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: textPrimary),
              ),
              const SizedBox(height: 6),
              if (suggestions.isNotEmpty) ...[
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: suggestions.asMap().entries.map((entry) {
                    final s = entry.value;
                    return InkWell(
                      key: Key('hazard_quick_suggestion_${entry.key}'),
                      borderRadius: BorderRadius.circular(99),
                      onTap: () => setState(() => _titleController.text = s),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: inputBg,
                          borderRadius: BorderRadius.circular(99),
                          border: Border.all(color: borderColor),
                        ),
                        child: Text(
                          s,
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: textSecondary),
                        ),
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 8),
              ],
              TextField(
                key: const Key('create_hazard_title_field'),
                controller: _titleController,
                style: TextStyle(color: textPrimary, fontSize: 13.5),
                decoration: InputDecoration(
                  hintText: 'Nhập hoặc chạm gợi ý phía trên...',
                  hintStyle: TextStyle(color: textSecondary, fontSize: 13),
                  filled: true,
                  fillColor: inputBg,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: borderColor)),
                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: borderColor)),
                ),
              ),
              const SizedBox(height: 12),

              Text(
                'Mô tả thêm (tùy chọn):',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: textPrimary),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _descController,
                maxLines: 2,
                style: TextStyle(color: textPrimary, fontSize: 13.5),
                decoration: InputDecoration(
                  hintText: 'Độ sâu ngập, hướng nên tránh, lưu ý thêm...',
                  hintStyle: TextStyle(color: textSecondary, fontSize: 13),
                  filled: true,
                  fillColor: inputBg,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: borderColor)),
                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: borderColor)),
                ),
              ),
              const SizedBox(height: 8),

              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                controlAffinity: ListTileControlAffinity.leading,
                activeColor: AppColors.primary,
                value: _isAnonymous,
                onChanged: (v) => setState(() => _isAnonymous = v ?? false),
                title: Text(
                  'Đăng ẩn danh (Bảo vệ thông tin cá nhân)',
                  style: TextStyle(fontSize: 12.5, color: textSecondary),
                ),
              ),
              const SizedBox(height: 10),

              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton.icon(
                  key: const Key('create_hazard_submit_btn'),
                  onPressed: _isSubmitting ? null : _submit,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.destructive,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  icon: _isSubmitting
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.campaign_rounded, size: 19),
                  label: Text(
                    _isSubmitting ? 'Đang gửi...' : 'PHÁT CẢNH BÁO NGAY',
                    style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
