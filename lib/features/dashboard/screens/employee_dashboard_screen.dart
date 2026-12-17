import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/routes/app_routes.dart';
import '../../auth/models/auth_session.dart';
import '../../auth/services/api_auth_service.dart';
import '../models/employee_dashboard_data.dart';
import '../models/employee_location.dart';
import '../models/offline_place.dart';
import '../services/daily_sheet_service.dart';
import '../services/api_employee_profile_service.dart';
import '../services/employee_profile_service.dart';
import '../services/api_attendance_service.dart';
import '../services/employee_dashboard_data_service.dart';
import '../services/geolocator_location_service.dart';
import '../services/leave_management_service.dart';
import '../services/location_service.dart';
import '../services/offline_place_lookup_service.dart';
import '../widgets/employee_home_tab.dart';
import '../widgets/notification_popup_host.dart';
import '../widgets/open_session_location_keeper.dart';
import 'daily_sheet_screen.dart';
import 'employee_profile_tab.dart';
import 'gm_admin_dashboard_screen.dart';
import 'leave_management_screen.dart';
import 'my_attendance_screen.dart';
import 'store_keeper_screen.dart';
import 'admin_tentative_sheet_screen.dart';
import '../services/api_tentative_sheet_service.dart';
import '../services/tentative_sheet_service.dart';

enum _LocationDialogAction {
  retry,
  openAppSettings,
  openLocationSettings,
  returnToLogin,
}

class EmployeeDashboardScreen extends StatefulWidget {
  const EmployeeDashboardScreen({
    super.key,
    required this.session,
    this.locationService = const GeolocatorLocationService(),
    this.placeLookupService = const OfflinePlaceLookupService(),
    this.dashboardDataService =
        const UnconfiguredEmployeeDashboardDataService(),
    this.attendanceService = const ApiAttendanceService(),
    this.attendanceCalendarPolicy = const AttendanceCalendarPolicy(),
    this.dailySheetService = const UnconfiguredDailySheetService(),
    this.leaveManagementService = const UnconfiguredLeaveManagementService(),
    this.profileService = const ApiEmployeeProfileService(),
  });

  final AuthSession session;
  final LocationService locationService;
  final PlaceLookupService placeLookupService;
  final EmployeeDashboardDataService dashboardDataService;
  final ApiAttendanceService attendanceService;
  final AttendanceCalendarPolicy attendanceCalendarPolicy;
  final DailySheetService dailySheetService;
  final LeaveManagementService leaveManagementService;
  final EmployeeProfileService profileService;

  @override
  State<EmployeeDashboardScreen> createState() =>
      _EmployeeDashboardScreenState();
}

class _EmployeeDashboardScreenState extends State<EmployeeDashboardScreen>
    with WidgetsBindingObserver {
  EmployeeLocation? _location;
  PlaceLookupResult? _placeLookupResult;
  String? _placeLookupError;
  bool _isLookingUpPlace = false;
  bool _isLoadingLocation = false;
  bool _awaitingSettingsResume = false;
  bool _liveUpdatesStarted = false;
  StreamSubscription<EmployeeLocation>? _locationSubscription;
  int _selectedTab = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _beginLocationAccess();
    });
  }

  @override
  void dispose() {
    _locationSubscription?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    if (_awaitingSettingsResume) {
      _awaitingSettingsResume = false;
      _loadLocation();
      return;
    }
    if (_location != null) {
      _refreshLocation();
    }
  }

  Future<void> _beginLocationAccess() async {
    LocationPermissionState permission;
    try {
      permission = await widget.locationService.checkPermission();
    } catch (_) {
      if (!mounted) return;
      await _requestLocationDisclosure();
      return;
    }
    if (!mounted) return;
    if (permission == LocationPermissionState.granted) {
      await _loadLocation();
      return;
    }
    await _requestLocationDisclosure();
  }

  Future<void> _requestLocationDisclosure() async {
    final allowed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Location Access'),
        content: const Text(
          'TTB OpsDesk needs your current GPS location to verify your '
          'attendance and location.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Reject'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Allow Location'),
          ),
        ],
      ),
    );

    if (!mounted) return;
    if (allowed != true) {
      _returnToLogin();
      return;
    }
    await _loadLocation();
  }

  Future<void> _loadLocation() async {
    if (!mounted) return;
    setState(() => _isLoadingLocation = true);

    try {
      var permission = await widget.locationService.checkPermission();
      if (permission == LocationPermissionState.denied) {
        permission = await widget.locationService.requestPermission();
      }

      if (permission == LocationPermissionState.permanentlyDenied) {
        await _showLocationIssue(
          reason: LocationFailureReason.permissionPermanentlyDenied,
          title: 'Location Permission Required',
          message:
              'Location permission is permanently denied. Enable location '
              'permission for TTB OpsDesk in Android Settings to continue.',
        );
        return;
      }

      if (permission == LocationPermissionState.denied) {
        await _showLocationIssue(
          reason: LocationFailureReason.permissionDenied,
          title: 'Location Permission Required',
          message:
              'Location permission is required to access the Employee '
              'Dashboard.',
        );
        return;
      }

      if (!await widget.locationService.isLocationServiceEnabled()) {
        await _showLocationIssue(
          reason: LocationFailureReason.serviceDisabled,
          title: 'GPS Is Disabled',
          message:
              'Please enable your phone’s GPS/location services to verify '
              'your attendance.',
        );
        return;
      }

      final location = await widget.locationService.getCurrentLocation();
      if (!mounted) return;
      setState(() {
        _location = location;
        _placeLookupResult = null;
        _placeLookupError = null;
        _isLookingUpPlace = true;
      });

      await _lookupPlace(location);
      _startLiveUpdates();
    } on LocationAccessException catch (error) {
      if (!mounted) return;
      await _showLocationIssue(
        reason: error.reason,
        title: _titleFor(error.reason),
        message: error.message,
      );
    } finally {
      if (mounted) {
        setState(() => _isLoadingLocation = false);
      }
    }
  }

  Future<void> _refreshLocation() async {
    if (_isLoadingLocation) return;
    setState(() => _isLoadingLocation = true);
    try {
      final location = await widget.locationService.getCurrentLocation();
      if (!mounted) return;
      setState(() {
        _location = location;
        _placeLookupResult = null;
        _placeLookupError = null;
        _isLookingUpPlace = true;
      });
      await _lookupPlace(location);
    } on LocationAccessException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.message)),
      );
    } finally {
      if (mounted) setState(() => _isLoadingLocation = false);
    }
  }

  void _startLiveUpdates() {
    if (_liveUpdatesStarted) return;
    _liveUpdatesStarted = true;
    _locationSubscription = widget.locationService.watchLocation().listen(
      (location) {
        if (!mounted || _isLoadingLocation) return;
        final previous = _location;
        final moved =
            previous == null || _distanceMeters(previous, location) >= 150;
        setState(() {
          _location = location;
          if (moved) {
            _placeLookupResult = null;
            _placeLookupError = null;
            _isLookingUpPlace = true;
          }
        });
        if (moved) {
          _lookupPlace(location);
        }
      },
      onError: (_) {},
    );
  }

  Future<void> _lookupPlace(EmployeeLocation location) async {
    try {
      final place = await widget.placeLookupService.lookup(location);
      if (mounted) setState(() => _placeLookupResult = place);
    } on OfflinePlaceDataException catch (error) {
      if (mounted) setState(() => _placeLookupError = error.message);
    } finally {
      if (mounted) setState(() => _isLookingUpPlace = false);
    }
  }

  double _distanceMeters(EmployeeLocation from, EmployeeLocation to) {
    const earthRadius = 6371000.0;
    final dLat = _radians(to.latitude - from.latitude);
    final dLon = _radians(to.longitude - from.longitude);
    final lat1 = _radians(from.latitude);
    final lat2 = _radians(to.latitude);
    final a =
        math.pow(math.sin(dLat / 2), 2) +
        math.cos(lat1) * math.cos(lat2) * math.pow(math.sin(dLon / 2), 2);
    return earthRadius * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  }

  double _radians(double degrees) => degrees * math.pi / 180;

  String _titleFor(LocationFailureReason reason) {
    return switch (reason) {
      LocationFailureReason.permissionDenied ||
      LocationFailureReason.permissionPermanentlyDenied =>
        'Location Permission Required',
      LocationFailureReason.serviceDisabled => 'GPS Is Disabled',
      LocationFailureReason.unavailable => 'Location Unavailable',
    };
  }

  Future<void> _showLocationIssue({
    required LocationFailureReason reason,
    required String title,
    required String message,
  }) async {
    if (_isLoadingLocation) {
      setState(() => _isLoadingLocation = false);
    }

    final action = await showDialog<_LocationDialogAction>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        final canOpenAppSettings =
            reason == LocationFailureReason.permissionPermanentlyDenied;
        final canOpenLocationSettings =
            reason == LocationFailureReason.serviceDisabled;
        final canRetry =
            reason != LocationFailureReason.permissionPermanentlyDenied;

        return AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(
                dialogContext,
              ).pop(_LocationDialogAction.returnToLogin),
              child: const Text('Return to Login'),
            ),
            if (canOpenAppSettings)
              TextButton(
                onPressed: () => Navigator.of(
                  dialogContext,
                ).pop(_LocationDialogAction.openAppSettings),
                child: const Text('Open Android Settings'),
              ),
            if (canOpenLocationSettings)
              TextButton(
                onPressed: () => Navigator.of(
                  dialogContext,
                ).pop(_LocationDialogAction.openLocationSettings),
                child: const Text('Enable GPS'),
              ),
            if (canRetry)
              FilledButton(
                onPressed: () => Navigator.of(
                  dialogContext,
                ).pop(_LocationDialogAction.retry),
                child: const Text('Try Again'),
              ),
          ],
        );
      },
    );

    if (!mounted || action == null) return;
    switch (action) {
      case _LocationDialogAction.retry:
        await _loadLocation();
      case _LocationDialogAction.returnToLogin:
        _returnToLogin();
      case _LocationDialogAction.openAppSettings:
        await _openSettings(
          widget.locationService.openAppSettings,
          'Could not open Android Settings. Open app settings manually and '
          'allow location permission.',
        );
      case _LocationDialogAction.openLocationSettings:
        await _openSettings(
          widget.locationService.openLocationSettings,
          'Could not open location settings. Enable GPS in Android Settings '
          'and try again.',
        );
    }
  }

  Future<void> _openSettings(
    Future<bool> Function() openSettings,
    String failureMessage,
  ) async {
    try {
      _awaitingSettingsResume = true;
      final opened = await openSettings();
      if (!opened && mounted) {
        _awaitingSettingsResume = false;
        await _showLocationIssue(
          reason: LocationFailureReason.unavailable,
          title: 'Could Not Open Settings',
          message: failureMessage,
        );
      }
    } on LocationAccessException catch (error) {
      _awaitingSettingsResume = false;
      if (mounted) {
        await _showLocationIssue(
          reason: error.reason,
          title: _titleFor(error.reason),
          message: error.message,
        );
      }
    }
  }

  void _returnToLogin() {
    Navigator.of(context).pushReplacementNamed(AppRoutes.login);
  }

  Future<void> _signOut() async {
    await const ApiAuthService().signOut();
    if (!mounted) return;
    Navigator.of(
      context,
    ).pushNamedAndRemoveUntil(AppRoutes.login, (_) => false);
  }

  void _selectTab(int index) {
    if (index == 5) {
      _openRoleTools();
      return;
    }
    setState(() => _selectedTab = index);
  }

  void _openRoleTools() {
    final session = widget.session;
    final Widget screen = switch (session.user.role) {
      UserRole.gmAdministrator => GmAdminDashboardScreen(
        session: session,
        leaveService: widget.leaveManagementService,
      ),
      UserRole.storeKeeper => StoreKeeperScreen(session: session),
      UserRole.administrator => TentativeSheetManagementScreen(
        session: session,
        service: widget.dailySheetService is TentativeSheetService
            ? widget.dailySheetService as TentativeSheetService
            : const ApiTentativeSheetService(),
      ),
      _ => const SizedBox.shrink(),
    };
    if (screen is SizedBox) return;
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
  }

  @override
  Widget build(BuildContext context) {
    final location = _location;
    return OpenSessionLocationKeeper(
      child: NotificationPopupHost(
      child: Scaffold(
      backgroundColor: AppColors.black,
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              AppColors.black,
              Color(0xFF100B15),
              Color(0xFF21102D),
              AppColors.deepPurple,
            ],
          ),
        ),
        child: SafeArea(
          child: location == null
              ? _LocationGateProgress(isLoading: _isLoadingLocation)
              : IndexedStack(
                  index: _selectedTab,
                  children: [
                    EmployeeHomeTab(
                      session: widget.session,
                      location: location,
                      dataService: widget.dashboardDataService,
                      place: _placeLookupResult,
                      placeLookupError: _placeLookupError,
                      isLookingUpPlace: _isLookingUpPlace,
                      onDailyReportTap: () => Navigator.of(context).pushNamed(
                        AppRoutes.dailyWorkReports,
                        arguments: widget.session,
                      ),
                      onExpenseTap: () => Navigator.of(context).pushNamed(
                        AppRoutes.expenseManagement,
                        arguments: widget.session,
                      ),
                      onNotificationTap: () => Navigator.of(context).pushNamed(
                        AppRoutes.notifications,
                        arguments: widget.session,
                      ),
                      onSignOut: _signOut,
                      onUpdateLocation: _refreshLocation,
                      isUpdatingLocation: _isLoadingLocation,
                    ),
                    MyAttendanceScreen(
                      session: widget.session,
                      dataService: widget.dashboardDataService,
                      locationService: widget.locationService,
                      placeLookupService: widget.placeLookupService,
                      attendanceService: widget.attendanceService,
                      leaveManagementService: widget.leaveManagementService,
                      calendarPolicy: widget.attendanceCalendarPolicy,
                    ),
                    DailySheetScreen(
                      session: widget.session,
                      service: widget.dailySheetService,
                    ),
                    LeaveManagementScreen(
                      session: widget.session,
                      service: widget.leaveManagementService,
                    ),
                    EmployeeProfileTab(
                      session: widget.session,
                      service: widget.profileService,
                      onSignOut: _signOut,
                    ),
                  ],
                ),
        ),
      ),
      bottomNavigationBar: location == null
          ? null
          : NavigationBar(
              selectedIndex: _selectedTab,
              onDestinationSelected: _selectTab,
              backgroundColor: AppColors.darkSurface,
              indicatorColor: AppColors.primaryPurple.withValues(alpha: 0.24),
              destinations: [
                const NavigationDestination(
                  icon: Icon(Icons.home_outlined),
                  selectedIcon: Icon(Icons.home_rounded),
                  label: 'Home',
                ),
                const NavigationDestination(
                  icon: Icon(Icons.fact_check_outlined),
                  selectedIcon: Icon(Icons.fact_check_rounded),
                  label: 'Attendance',
                ),
                const NavigationDestination(
                  icon: Icon(Icons.description_outlined),
                  selectedIcon: Icon(Icons.description_rounded),
                  label: 'Daily Sheet',
                ),
                const NavigationDestination(
                  icon: Icon(Icons.beach_access_outlined),
                  selectedIcon: Icon(Icons.beach_access_rounded),
                  label: 'Leave',
                ),
                const NavigationDestination(
                  icon: Icon(Icons.person_outline_rounded),
                  selectedIcon: Icon(Icons.person_rounded),
                  label: 'Profile',
                ),
                if (widget.session.user.role == UserRole.gmAdministrator)
                  const NavigationDestination(
                    icon: Icon(Icons.admin_panel_settings_outlined),
                    selectedIcon: Icon(Icons.admin_panel_settings),
                    label: 'Level 3',
                  ),
                if (widget.session.user.role == UserRole.storeKeeper)
                  const NavigationDestination(
                    icon: Icon(Icons.inventory_2_outlined),
                    selectedIcon: Icon(Icons.inventory_2),
                    label: 'Store',
                  ),
                if (widget.session.user.role == UserRole.administrator)
                  const NavigationDestination(
                    icon: Icon(Icons.table_chart_outlined),
                    selectedIcon: Icon(Icons.table_chart),
                    label: 'Sheets',
                  ),
              ],
            ),
      ),
    ),
    );
  }
}

class _LocationGateProgress extends StatelessWidget {
  const _LocationGateProgress({required this.isLoading});

  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isLoading)
              const CircularProgressIndicator(color: AppColors.primaryPurple)
            else
              const Icon(
                Icons.location_searching_rounded,
                color: AppColors.primaryPurple,
                size: 36,
              ),
            const SizedBox(height: 18),
            Text(
              isLoading
                  ? 'Verifying location access…'
                  : 'Location access is required to continue.',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: AppColors.white,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
