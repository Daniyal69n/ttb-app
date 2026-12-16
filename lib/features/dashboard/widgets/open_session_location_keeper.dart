import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import '../../../core/network/api_client.dart';
import '../models/employee_location.dart';
import '../services/offline_place_lookup_service.dart';

/// While a person is checked in, keep a current GPS point and send it with
/// the 6:01 PM automatic checkout so attendance history shows where they were.
class OpenSessionLocationKeeper extends StatefulWidget {
  const OpenSessionLocationKeeper({super.key, required this.child});

  final Widget child;

  @override
  State<OpenSessionLocationKeeper> createState() =>
      _OpenSessionLocationKeeperState();
}

class _OpenSessionLocationKeeperState extends State<OpenSessionLocationKeeper>
    with WidgetsBindingObserver {
  static const _places = OfflinePlaceLookupService();

  Timer? _timer;
  StreamSubscription<Position>? _positions;
  DateTime? _lastSentAt;
  Position? _latest;
  bool _checkingOut = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => _tick());
    _tick();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _positions?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _tick();
  }

  Future<void> _tick() async {
    try {
      final open = await _hasOpenSession();
      if (!mounted) return;
      if (!open) {
        await _positions?.cancel();
        _positions = null;
        _latest = null;
        return;
      }
      _ensureTracking();
      final position = _latest ?? await _currentPosition();
      if (position == null || !mounted) return;
      _latest = position;
      final due = _lastSentAt == null ||
          DateTime.now().difference(_lastSentAt!) >= const Duration(minutes: 2);
      if (due) await _sendPresence(position);
      if (_pakistanNow().hour > 18 ||
          (_pakistanNow().hour == 18 && _pakistanNow().minute >= 1)) {
        await _automaticCheckout();
      }
    } on ApiException {
      // The next tick tries again. A closed session is not an error.
    }
  }

  DateTime _pakistanNow() =>
      DateTime.now().toUtc().add(const Duration(hours: 5));

  Future<bool> _hasOpenSession() async {
    final response = await ApiClient.instance.get('/attendance/today');
    final data = response['data'];
    if (data is! List) return false;
    return data.any(
      (item) => item is Map && item['checkOutAt'] == null && item['checkInAt'] != null,
    );
  }

  void _ensureTracking() {
    if (_positions != null || kIsWeb) return;
    final settings = defaultTargetPlatform == TargetPlatform.android
        ? AndroidSettings(
            accuracy: LocationAccuracy.high,
            distanceFilter: 30,
            foregroundNotificationConfig: const ForegroundNotificationConfig(
              notificationTitle: 'TTB OpsDesk attendance',
              notificationText:
                  'Your location stays on until automatic check-out at 6:01 PM.',
              notificationChannelName: 'Attendance location',
              setOngoing: true,
              enableWakeLock: true,
            ),
          )
        : const LocationSettings(
            accuracy: LocationAccuracy.high,
            distanceFilter: 30,
          );
    _positions = Geolocator.getPositionStream(locationSettings: settings).listen(
      (position) {
        _latest = position;
        final due = _lastSentAt == null ||
            DateTime.now().difference(_lastSentAt!) >= const Duration(minutes: 2);
        if (due) _sendPresence(position);
      },
      onError: (_) {},
    );
  }

  Future<Position?> _currentPosition() async {
    try {
      return await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 20),
        ),
      );
    } catch (_) {
      return _latest;
    }
  }

  Future<String?> _placeName(Position position) async {
    try {
      final place = await _places.lookup(
        EmployeeLocation(
          latitude: position.latitude,
          longitude: position.longitude,
          accuracyMeters: position.accuracy,
          capturedAt: position.timestamp,
        ),
      );
      final label = place.primaryLabel.trim();
      return label.isEmpty ? null : label;
    } catch (_) {
      return null;
    }
  }

  Future<void> _sendPresence(Position position) async {
    final address = await _placeName(position);
    if (!mounted) return;
    await ApiClient.instance.post('/attendance/presence', {
      'latitude': position.latitude,
      'longitude': position.longitude,
      'accuracy': position.accuracy,
      if (address != null) 'address': address,
    }, authenticated: true);
    _lastSentAt = DateTime.now();
  }

  Future<void> _automaticCheckout() async {
    if (_checkingOut) return;
    _checkingOut = true;
    try {
      final position = await _currentPosition();
      if (position == null) return;
      final address = await _placeName(position);
      await ApiClient.instance.post('/attendance/check-out', {
        'latitude': position.latitude,
        'longitude': position.longitude,
        'accuracy': position.accuracy,
        if (address != null) 'address': address,
        'automatic': true,
      }, authenticated: true);
      await _positions?.cancel();
      _positions = null;
    } on ApiException {
      // Already closed, or 6:01 has not been reached on the server clock.
    } finally {
      _checkingOut = false;
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
