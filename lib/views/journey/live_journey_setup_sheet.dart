import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/app_theme.dart';
import '../../core/providers/app_provider.dart';
import '../../core/widgets/top_toast.dart';
import '../../services/api_service.dart';
import 'active_journey_page.dart';

class LiveJourneySetupSheet extends StatefulWidget {
  const LiveJourneySetupSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const LiveJourneySetupSheet(),
    );
  }

  @override
  State<LiveJourneySetupSheet> createState() => _LiveJourneySetupSheetState();
}

class _LiveJourneySetupSheetState extends State<LiveJourneySetupSheet> {
  final TextEditingController _destController = TextEditingController(text: 'Về nhà an toàn');
  final TextEditingController _plateController = TextEditingController();
  final TextEditingController _providerController = TextEditingController();
  final TextEditingController _companionController = TextEditingController();
  int _selectedDuration = 30; // 30 phút mặc định
  bool _isStarting = false;
  bool _saveAsFavorite = false;
  double? _selectedDestLat;
  double? _selectedDestLng;
  List<Map<String, dynamic>> _favoriteRoutes = [
    {'label': 'Nhà trọ (20p)', 'destinationLabel': 'Phòng trọ / Nhà riêng', 'durationMinutes': 20, 'defaultProvider': 'GrabCar'},
    {'label': 'Ký túc xá (15p)', 'destinationLabel': 'Ký túc xá Đại học', 'durationMinutes': 15, 'defaultProvider': 'BeBike'},
  ];

  @override
  void initState() {
    super.initState();
    _loadFavoriteRoutes();
  }

  Future<void> _loadFavoriteRoutes() async {
    final userId = context.read<AppProvider>().user?.id;
    if (userId == null || userId.isEmpty) return;
    try {
      final list = await ApiService.instance.getFavoriteRoutes(userId);
      if (mounted && list.isNotEmpty) {
        setState(() => _favoriteRoutes = list);
      }
    } catch (_) {}
  }

  final List<int> _durations = [15, 30, 45, 60];

  final List<String> _quickDestinations = [
    'Về nhà an toàn',
    'Đi làm ca đêm',
    'Đi bộ qua đoạn vắng',
    'Đi taxi / Grab đêm',
    'Đến cơ quan / KTX',
  ];

  @override
  void dispose() {
    _destController.dispose();
    _plateController.dispose();
    _providerController.dispose();
    _companionController.dispose();
    super.dispose();
  }

  Future<void> _startJourney() async {
    final dest = _destController.text.trim();
    if (dest.isEmpty) {
      TopToast.show(context, message: 'Vui lòng nhập điểm đến', icon: Icons.error_outline_rounded);
      return;
    }

    setState(() => _isStarting = true);
    try {
      final provider = context.read<AppProvider>();
      final plate = _plateController.text.trim();
      final rideProvider = _providerController.text.trim();
      final companion = _companionController.text.trim();
      final hasRideInfo = plate.isNotEmpty || rideProvider.isNotEmpty || companion.isNotEmpty;
      final journey = await provider.startLiveJourney(
        destination: dest,
        durationMinutes: _selectedDuration,
        destinationLat: _selectedDestLat,
        destinationLng: _selectedDestLng,
        travelMode: hasRideInfo ? 'CAR_TAXI' : 'WALKING',
        rideInfo: hasRideInfo
            ? {
                'licensePlate': plate,
                'transportProvider': rideProvider,
                'driverOrCompanionName': companion,
              }
            : null,
      );

      if (_saveAsFavorite && provider.user?.id != null) {
        final nextRoutes = [
          {
            'label': '$dest (${_selectedDuration}p)',
            'destinationLabel': dest,
            'durationMinutes': _selectedDuration,
            'travelMode': hasRideInfo ? 'CAR_TAXI' : 'WALKING',
            'defaultProvider': rideProvider,
          },
          ..._favoriteRoutes.where((r) => r['destinationLabel'] != dest),
        ].take(5).toList();
        try {
          await ApiService.instance.saveFavoriteRoutes(
            userId: provider.user!.id,
            routes: nextRoutes,
          );
        } catch (_) {}
      }

      if (!mounted) return;
      Navigator.pop(context); // Close sheet

      if (journey != null) {
        await Navigator.push(
          context,
          MaterialPageRoute<void>(
            builder: (_) => const ActiveJourneyPage(),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      TopToast.show(context, message: 'Lỗi bắt đầu hành trình: $e', icon: Icons.error_outline_rounded);
    } finally {
      if (mounted) setState(() => _isStarting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surfaceBg = isDark ? AppDarkColors.surfaceElevated : AppColors.surface;
    final inputBg = isDark ? AppDarkColors.input : AppColors.background;
    final borderColor = isDark ? AppDarkColors.border : AppColors.border;
    final textPrimary = AppTheme.textPrimary(context);
    final textSecondary = AppTheme.textSecondary(context);
    final primarySoftBg = isDark ? AppDarkColors.primarySoft : AppColors.primarySoft;
    final secondaryBg = isDark ? AppDarkColors.secondary : AppColors.secondary;

    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.9,
        ),
        child: Container(
          padding: EdgeInsets.fromLTRB(20, 16, 20, 24 + bottomInset),
          decoration: BoxDecoration(
            color: surfaceBg,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 44,
                    height: 5,
                    decoration: BoxDecoration(
                      color: borderColor,
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: primarySoftBg,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Icon(Icons.navigation_rounded, color: AppColors.primary, size: 24),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Live Journey Guard',
                            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: textPrimary),
                          ),
                          Text(
                            'Hộ tống di chuyển an toàn thời gian thực',
                            style: TextStyle(fontSize: 13, color: textSecondary),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                if (_favoriteRoutes.isNotEmpty) ...[
                  const Text(
                    'Lối về quen thuộc (Chọn 1 chạm)',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.primary),
                  ),
                  const SizedBox(height: 6),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: List.generate(_favoriteRoutes.length, (idx) {
                        final route = _favoriteRoutes[idx];
                        final label = (route['label'] ?? route['destinationLabel'] ?? 'Lối về').toString();
                        final destVal = (route['destinationLabel'] ?? label).toString();
                        final durVal = (route['durationMinutes'] as num?)?.toInt() ?? 20;
                        final provVal = (route['defaultProvider'] ?? '').toString();
                        return Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ActionChip(
                            key: Key('favorite_route_chip_$idx'),
                            avatar: const Icon(Icons.star_rounded, size: 16, color: Colors.amber),
                            label: Text(
                              label,
                              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: textPrimary),
                            ),
                            backgroundColor: primarySoftBg,
                            side: BorderSide(color: AppColors.primary.withValues(alpha: 0.3)),
                            onPressed: () {
                              setState(() {
                                _destController.text = destVal;
                                _selectedDuration = _durations.contains(durVal) ? durVal : 30;
                                if (provVal.isNotEmpty) _providerController.text = provVal;
                                _selectedDestLat = (route['destinationLat'] as num?)?.toDouble();
                                _selectedDestLng = (route['destinationLng'] as num?)?.toDouble();
                              });
                            },
                          ),
                        );
                      }),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                Text(
                  'Điểm đến của bạn',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: textPrimary),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _destController,
                  style: TextStyle(color: textPrimary),
                  decoration: InputDecoration(
                    hintText: 'Nhập điểm đến...',
                    prefixIcon: const Icon(Icons.location_on_rounded, color: AppColors.primary, size: 20),
                    filled: true,
                    fillColor: inputBg,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(color: borderColor),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(color: borderColor),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: _quickDestinations.map((dest) {
                      final isSelected = _destController.text == dest;
                      return Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ActionChip(
                          label: Text(
                            dest,
                            style: TextStyle(fontSize: 12, color: isSelected ? Colors.white : textSecondary),
                          ),
                          backgroundColor: isSelected ? AppColors.primary : secondaryBg,
                          side: BorderSide.none,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                          onPressed: () => setState(() => _destController.text = dest),
                        ),
                      );
                    }).toList(),
                  ),
                ),
                CheckboxListTile(
                  key: const Key('save_favorite_route_checkbox'),
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text(
                    'Lưu thành Lối về quen thuộc để bật 1 chạm lần sau',
                    style: TextStyle(fontSize: 12.5, color: textSecondary),
                  ),
                  value: _saveAsFavorite,
                  onChanged: (v) => setState(() => _saveAsFavorite = v ?? false),
                ),
                const SizedBox(height: 8),
                Text(
                  'Thông tin Xe / Chuyến đi đêm (Tùy chọn — hiện trên /journey/:token)',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: textPrimary),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: const Key('journey_license_plate_field'),
                        controller: _plateController,
                        style: TextStyle(color: textPrimary),
                        decoration: InputDecoration(
                          hintText: 'Biển số (VD: 51K-882.19)',
                          filled: true,
                          fillColor: inputBg,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: borderColor),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: borderColor),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _providerController,
                        style: TextStyle(color: textPrimary),
                        decoration: InputDecoration(
                          hintText: 'Hãng xe (Grab / Be / Taxi)',
                          filled: true,
                          fillColor: inputBg,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: borderColor),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: borderColor),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _companionController,
                  style: TextStyle(color: textPrimary),
                  decoration: InputDecoration(
                    hintText: 'Tên tài xế hoặc người hẹn gặp (tùy chọn)',
                    filled: true,
                    fillColor: inputBg,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: borderColor),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: borderColor),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'Thời gian di chuyển dự kiến',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: textPrimary),
                ),
                const SizedBox(height: 10),
                Row(
                  children: _durations.map((d) {
                    final isSelected = _selectedDuration == d;
                    return Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 3),
                        child: GestureDetector(
                          onTap: () => setState(() => _selectedDuration = d),
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: isSelected ? AppColors.primary : inputBg,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: isSelected ? AppColors.primary : borderColor,
                              ),
                            ),
                            child: Text(
                              '$d p',
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: isSelected ? Colors.white : textPrimary,
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: primarySoftBg,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: AppColors.primary.withValues(alpha: 0.2)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.security_update_warning_rounded, color: AppColors.primary, size: 22),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Nếu sau $_selectedDuration phút không nhấn "Đã về nhà an toàn", hệ thống sẽ tự động phát tín hiệu định vị khẩn cấp cho người thân.',
                          style: TextStyle(fontSize: 12, height: 1.35, color: textPrimary, fontWeight: FontWeight.w500),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: ElevatedButton.icon(
                    onPressed: _isStarting ? null : _startJourney,
                    icon: _isStarting
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Icon(Icons.shield_rounded, color: Colors.white),
                    label: Text(
                      _isStarting ? 'Đang khởi động...' : 'BẮT ĐẦU BẢO VỆ HÀNH TRÌNH',
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Colors.white),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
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
}
