import 'dart:async';

import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';

import '../models/employee_location.dart';
import 'location_service.dart';

class GeolocatorLocationService implements LocationService {
  const GeolocatorLocationService();

  @override
  Future<LocationPermissionState> checkPermission() async {
    try {
      return _mapPermission(await Geolocator.checkPermission());
    } on PlatformException {
      throw const LocationAccessException(
        reason: LocationFailureReason.unavailable,
        message: 'Could not check location permission. Please try again.',
      );
    }
  }

  @override
  Future<LocationPermissionState> requestPermission() async {
    try {
      return _mapPermission(await Geolocator.requestPermission());
    } on PlatformException {
      throw const LocationAccessException(
        reason: LocationFailureReason.unavailable,
        message: 'Could not request location permission. Please try again.',
      );
    }
  }

  @override
  Future<bool> isLocationServiceEnabled() async {
    try {
      return Geolocator.isLocationServiceEnabled();
    } on PlatformException {
      throw const LocationAccessException(
        reason: LocationFailureReason.unavailable,
        message: 'Could not check GPS status. Please try again.',
      );
    }
  }

  @override
  Future<EmployeeLocation> getCurrentLocation() async {
    try {
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 20),
        ),
      );
      return _fromPosition(position);
    } on LocationServiceDisabledException {
      throw const LocationAccessException(
        reason: LocationFailureReason.serviceDisabled,
        message: 'GPS is disabled. Enable location services and try again.',
      );
    } on PermissionDeniedException {
      throw const LocationAccessException(
        reason: LocationFailureReason.permissionDenied,
        message: 'Location permission is required to continue.',
      );
    } on TimeoutException {
      throw const LocationAccessException(
        reason: LocationFailureReason.unavailable,
        message:
            'Could not detect your location. Check your GPS signal and retry.',
      );
    } on PlatformException {
      throw const LocationAccessException(
        reason: LocationFailureReason.unavailable,
        message: 'Could not detect your location. Please try again.',
      );
    }
  }

  @override
  Stream<EmployeeLocation> watchLocation() {
    return Geolocator.getPositionStream(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 20,
      ),
    ).map(_fromPosition);
  }

  EmployeeLocation _fromPosition(Position position) {
    return EmployeeLocation(
      latitude: position.latitude,
      longitude: position.longitude,
      accuracyMeters: position.accuracy,
      capturedAt: position.timestamp,
    );
  }

  @override
  Future<bool> openAppSettings() async {
    try {
      return await Geolocator.openAppSettings();
    } on PlatformException {
      throw const LocationAccessException(
        reason: LocationFailureReason.unavailable,
        message: 'Could not open Android Settings. Please open it manually.',
      );
    }
  }

  @override
  Future<bool> openLocationSettings() async {
    try {
      return await Geolocator.openLocationSettings();
    } on PlatformException {
      throw const LocationAccessException(
        reason: LocationFailureReason.unavailable,
        message: 'Could not open location settings. Please open them manually.',
      );
    }
  }

  LocationPermissionState _mapPermission(LocationPermission permission) {
    return switch (permission) {
      LocationPermission.denied => LocationPermissionState.denied,
      LocationPermission.deniedForever =>
        LocationPermissionState.permanentlyDenied,
      LocationPermission.whileInUse ||
      LocationPermission.always => LocationPermissionState.granted,
      LocationPermission.unableToDetermine => LocationPermissionState.denied,
    };
  }
}
