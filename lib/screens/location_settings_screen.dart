import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';

import '../navigation/routes.dart';
import '../providers/backend_provider.dart';
import '../providers/theme_provider.dart';
import '../theme/app_colors.dart';
import '../widgets/app_screen.dart';
import '../widgets/place_search_location_toggle.dart';
import '../widgets/pressable_highlight.dart';
import '../widgets/section_title.dart';
import '../widgets/icon_badge.dart';
import '../widgets/custom_card.dart';
import '../widgets/toggle_card.dart';
import '../theme/app_text.dart';
import '../services/location_service.dart';
import '../utils/log_caught.dart';

class LocationSettingsScreen extends StatefulWidget with Screen<Never> {
  const LocationSettingsScreen({super.key});

  @override
  State<LocationSettingsScreen> createState() => _LocationSettingsScreenState();
}

class _LocationSettingsScreenState extends State<LocationSettingsScreen> {
  bool _isLoading = true;
  bool _isLocationServiceEnabled = false;
  PermissionStatus _permissionStatus = PermissionStatus.denied;

  @override
  void initState() {
    super.initState();
    _checkLocationStatus();
  }

  Future<void> _checkLocationStatus() async {
    setState(() => _isLoading = true);

    try {
      final serviceEnabled = await LocationService.isServiceEnabled();
      final permission = await Permission.location.status;

      if (mounted) {
        setState(() {
          _isLocationServiceEnabled = serviceEnabled;
          _permissionStatus = permission;
          _isLoading = false;
        });
      }
    } catch (e, stackTrace) {
      logCaught(e, stackTrace, name: 'Location', context: 'location status');
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _openAppSettings() async {
    await openAppSettings();
    Future.delayed(const Duration(milliseconds: 500), () {
      if (mounted) {
        _checkLocationStatus();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    context.watch<ThemeProvider>();
    return AppScreen.page(
      icon: LucideIcons.mapPin,
      title: 'Location',
      subtitle: _statusLine,
      body: _isLoading ? const SizedBox.shrink() : _buildContent(),
    );
  }

  Widget _buildContent() {
    final accent = AppColors.accentOf(context);
    final backend = context.watch<BackendProvider>();
    final themeProvider = context.watch<ThemeProvider>();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionTitle(text: 'Status Details'),
        const SizedBox(height: 16),
        _buildStatusCard(
          'Location Services',
          _isLocationServiceEnabled ? 'Enabled' : 'Disabled',
          _isLocationServiceEnabled ? LucideIcons.check : LucideIcons.x,
          _isLocationServiceEnabled ? accent : const Color(0xFFFF3B30),
        ),
        const SizedBox(height: 12),
        _buildStatusCard(
          'App Permission',
          _getPermissionStatusText(),
          _getPermissionStatusIcon(),
          _getPermissionStatusColor(),
        ),
        const SizedBox(height: 32),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            PressableHighlight(
              onPressed: _openAppSettings,
              enableHaptics: false,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Open settings',
                    style: TextStyle(fontSize: 16, color: accent),
                  ),
                  const SizedBox(width: 8),
                  Icon(LucideIcons.settings, size: 20, color: accent),
                ],
              ),
            ),
            Container(height: 20, width: 1, color: AppColors.hairline),
            PressableHighlight(
              onPressed: _isLoading ? () {} : _checkLocationStatus,
              enableHaptics: false,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Refresh status',
                    style: TextStyle(fontSize: 16, color: accent),
                  ),
                  const SizedBox(width: 8),
                  Icon(LucideIcons.refreshCw, size: 20, color: accent),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 32),
        const SectionTitle(text: 'Place search'),
        const SizedBox(height: 8),
        Text(
          'How strongly results lean towards you is set under Search and '
          'routing options.',
          style: AppText.bodyFaint,
        ),
        const SizedBox(height: 16),
        const PlaceSearchLocationToggle(),
        const SizedBox(height: 32),
        const SectionTitle(text: 'Timetables'),
        const SizedBox(height: 16),
        ToggleCard(
          icon: LucideIcons.mapPin,
          title: 'Departures near you',
          subtitle: themeProvider.showNearbyDepartures
              ? 'Lists the next departures from stops around you, which '
                    'sends your position when you open Timetables'
              : 'Your location is not sent when you open Timetables',
          value: themeProvider.showNearbyDepartures,
          onChanged: (show) =>
              unawaited(themeProvider.setShowNearbyDepartures(show)),
        ),
        const SizedBox(height: 32),
        const SectionTitle(text: 'Place details'),
        const SizedBox(height: 8),
        Text(
          'Your location is never sent, only which place you tapped.',
          style: AppText.bodyFaint,
        ),
        const SizedBox(height: 16),
        ToggleCard(
          icon: backend.placeDetailsEnabled
              ? LucideIcons.store
              : LucideIcons.eyeOff,
          title: 'Details from OpenStreetMap',
          subtitle: backend.placeDetailsEnabled
              ? 'Address, opening hours and contact for a result you '
                    'tap on the map, looked up on OpenStreetMap'
              : 'Off: a tapped result shows only what the search found',
          value: backend.placeDetailsEnabled,
          onChanged: backend.setPlaceDetailsEnabled,
        ),
      ],
    );
  }

  Widget _buildStatusCard(
    String title,
    String status,
    IconData icon,
    Color color,
  ) {
    return CustomCard.elevated(
      margin: EdgeInsets.zero,
      padding: const EdgeInsets.all(16),
      borderRadius: BorderRadius.circular(12),
      borderColor: AppColors.hairline,
      child: Row(
        children: [
          IconBadge(
            icon: icon,
            size: 48,
            iconSize: 24,
            backgroundColor: color.withValues(alpha: 0.12),
            iconColor: color,
            borderRadius: BorderRadius.circular(12),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: AppColors.black.withValues(alpha: 0.4),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  status,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: color,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  bool _isLocationEnabled() {
    return _isLocationServiceEnabled &&
        (_permissionStatus == PermissionStatus.granted ||
            _permissionStatus == PermissionStatus.limited);
  }

  /// Whether the app can use the rider's location, under the page's title.
  String get _statusLine {
    if (_isLoading) return 'Checking location status…';
    if (_isLocationEnabled()) return 'On, used for navigation';
    return 'Off: turn it on to use all features';
  }

  String _getPermissionStatusText() {
    switch (_permissionStatus) {
      case PermissionStatus.granted:
        return 'Allowed';
      case PermissionStatus.denied:
        return 'Denied';
      case PermissionStatus.restricted:
        return 'Restricted';
      case PermissionStatus.limited:
        return 'Limited';
      case PermissionStatus.permanentlyDenied:
        return 'Permanently Denied';
      default:
        return 'Unknown';
    }
  }

  IconData _getPermissionStatusIcon() {
    switch (_permissionStatus) {
      case PermissionStatus.granted:
      case PermissionStatus.limited:
        return LucideIcons.check;
      default:
        return LucideIcons.x;
    }
  }

  Color _getPermissionStatusColor() {
    switch (_permissionStatus) {
      case PermissionStatus.granted:
      case PermissionStatus.limited:
        return AppColors.accentOf(context);
      default:
        return const Color(0xFFFF3B30);
    }
  }
}
