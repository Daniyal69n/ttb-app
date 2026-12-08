import '../models/employee_location.dart';

enum LocationPermissionState { denied, permanentlyDenied, granted }

enum LocationFailureReason {
  permissionDenied,
  permissionPermanentlyDenied,
  serviceDisabled,
  unavailable,
}

class LocationAccessException implements Exception {
  const LocationAccessException({required this.reason, required this.message});

  final LocationFailureReason reason;
  final String message;

  @override
  String toString() => message;
}

abstract interface class LocationService {
  Future<LocationPermissionState> checkPermission();

  Future<LocationPermissionState> requestPermission();

  Future<bool> isLocationServiceEnabled();

  Future<EmployeeLocation> getCurrentLocation();

  /// Foreground updates while the app is open. Does not request permission.
  Stream<EmployeeLocation> watchLocation();

  Future<bool> openAppSettings();

  Future<bool> openLocationSettings();
}
