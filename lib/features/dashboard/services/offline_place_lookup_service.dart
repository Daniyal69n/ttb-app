import 'dart:convert';
import 'dart:math' as math;

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/employee_location.dart';
import '../models/offline_place.dart';

abstract interface class PlaceLookupService {
  Future<PlaceLookupResult> lookup(EmployeeLocation location);
}

class OfflinePlaceDataException implements Exception {
  const OfflinePlaceDataException(this.message);

  final String message;

  @override
  String toString() => message;
}

class OfflinePlaceIndex {
  OfflinePlaceIndex(Iterable<OfflinePlace> places) {
    for (final place in places) {
      _grid
          .putIfAbsent(_keyFor(place.latitude, place.longitude), () => [])
          .add(place);
    }
  }

  static const _cellSizeDegrees = 0.05;
  static const _poiRadiusMeters = 500.0;
  static const _areaRadiusMeters = 5000.0;
  static const _cityRadiusMeters = 35000.0;

  final Map<String, List<OfflinePlace>> _grid = {};

  PlaceLookupResult lookup({
    required double latitude,
    required double longitude,
  }) {
    final poi = _nearest(
      latitude: latitude,
      longitude: longitude,
      kind: OfflinePlaceKind.poi,
      radiusMeters: _poiRadiusMeters,
    );
    final areaPlace = _nearest(
      latitude: latitude,
      longitude: longitude,
      kind: OfflinePlaceKind.area,
      radiusMeters: _areaRadiusMeters,
    );
    final area = poi?.area ?? areaPlace?.name;
    final city =
        poi?.city ??
        areaPlace?.city ??
        _mostCommonNearbyPoiCity(
          latitude: latitude,
          longitude: longitude,
          radiusMeters: _areaRadiusMeters,
        ) ??
        _nearest(
          latitude: latitude,
          longitude: longitude,
          kind: OfflinePlaceKind.city,
          radiusMeters: _cityRadiusMeters,
        )?.name;

    return PlaceLookupResult(
      venueName: poi?.name,
      areaName: area,
      cityName: city,
    );
  }

  OfflinePlace? _nearest({
    required double latitude,
    required double longitude,
    required OfflinePlaceKind kind,
    required double radiusMeters,
  }) {
    final latitudeRange = radiusMeters / 110574;
    final longitudeScale = 111320 * math.cos(latitude * math.pi / 180).abs();
    final longitudeRange = longitudeScale < 1
        ? 180
        : radiusMeters / longitudeScale;
    final minLatCell = ((latitude - latitudeRange) / _cellSizeDegrees).floor();
    final maxLatCell = ((latitude + latitudeRange) / _cellSizeDegrees).floor();
    final minLonCell = ((longitude - longitudeRange) / _cellSizeDegrees)
        .floor();
    final maxLonCell = ((longitude + longitudeRange) / _cellSizeDegrees)
        .floor();

    OfflinePlace? nearest;
    var nearestDistance = radiusMeters;
    for (var latCell = minLatCell; latCell <= maxLatCell; latCell++) {
      for (var lonCell = minLonCell; lonCell <= maxLonCell; lonCell++) {
        for (final place
            in _grid['$latCell:$lonCell'] ?? const <OfflinePlace>[]) {
          if (place.kind != kind) continue;
          final distance = _distanceMeters(
            latitude,
            longitude,
            place.latitude,
            place.longitude,
          );
          if (distance < nearestDistance) {
            nearest = place;
            nearestDistance = distance;
          }
        }
      }
    }
    return nearest;
  }

  String? _mostCommonNearbyPoiCity({
    required double latitude,
    required double longitude,
    required double radiusMeters,
  }) {
    final latitudeRange = radiusMeters / 110574;
    final longitudeScale = 111320 * math.cos(latitude * math.pi / 180).abs();
    final longitudeRange = longitudeScale < 1
        ? 180
        : radiusMeters / longitudeScale;
    final minLatCell = ((latitude - latitudeRange) / _cellSizeDegrees).floor();
    final maxLatCell = ((latitude + latitudeRange) / _cellSizeDegrees).floor();
    final minLonCell = ((longitude - longitudeRange) / _cellSizeDegrees)
        .floor();
    final maxLonCell = ((longitude + longitudeRange) / _cellSizeDegrees)
        .floor();
    final cityCounts = <String, int>{};
    final nearestCityDistances = <String, double>{};

    for (var latCell = minLatCell; latCell <= maxLatCell; latCell++) {
      for (var lonCell = minLonCell; lonCell <= maxLonCell; lonCell++) {
        for (final place
            in _grid['$latCell:$lonCell'] ?? const <OfflinePlace>[]) {
          final city = place.city;
          if (place.kind != OfflinePlaceKind.poi || city == null) continue;

          final distance = _distanceMeters(
            latitude,
            longitude,
            place.latitude,
            place.longitude,
          );
          if (distance > radiusMeters) continue;

          cityCounts.update(city, (count) => count + 1, ifAbsent: () => 1);
          final nearestDistance = nearestCityDistances[city];
          if (nearestDistance == null || distance < nearestDistance) {
            nearestCityDistances[city] = distance;
          }
        }
      }
    }

    if (cityCounts.isEmpty) return null;
    final rankedCities = cityCounts.keys.toList()
      ..sort((first, second) {
        final countComparison = cityCounts[second]!.compareTo(
          cityCounts[first]!,
        );
        if (countComparison != 0) return countComparison;
        return nearestCityDistances[first]!.compareTo(
          nearestCityDistances[second]!,
        );
      });
    return rankedCities.first;
  }

  String _keyFor(double latitude, double longitude) {
    final latCell = (latitude / _cellSizeDegrees).floor();
    final lonCell = (longitude / _cellSizeDegrees).floor();
    return '$latCell:$lonCell';
  }

  double _distanceMeters(
    double latitude1,
    double longitude1,
    double latitude2,
    double longitude2,
  ) {
    const earthRadiusMeters = 6371000.0;
    final latitudeDelta = _toRadians(latitude2 - latitude1);
    final longitudeDelta = _toRadians(longitude2 - longitude1);
    final haversine =
        math.pow(math.sin(latitudeDelta / 2), 2) +
        math.cos(_toRadians(latitude1)) *
            math.cos(_toRadians(latitude2)) *
            math.pow(math.sin(longitudeDelta / 2), 2);
    return earthRadiusMeters * 2 * math.asin(math.sqrt(haversine));
  }

  double _toRadians(double degrees) => degrees * math.pi / 180;
}

class OfflinePlaceLookupService implements PlaceLookupService {
  const OfflinePlaceLookupService();

  static const _assetPath = 'assets/data/pakistan_places.json.gz';
  static Future<OfflinePlaceIndex>? _index;

  @override
  Future<PlaceLookupResult> lookup(EmployeeLocation location) async {
    final index = await (_index ??= _loadIndex());
    return index.lookup(
      latitude: location.latitude,
      longitude: location.longitude,
    );
  }

  static Future<OfflinePlaceIndex> _loadIndex() async {
    late final ByteData data;
    try {
      data = await rootBundle.load(_assetPath);
    } on FlutterError {
      throw const OfflinePlaceDataException(
        'Offline location data is unavailable.',
      );
    }

    try {
      final bytes = data.buffer.asUint8List(
        data.offsetInBytes,
        data.lengthInBytes,
      );
      final decoded = jsonDecode(utf8.decode(GZipDecoder().decodeBytes(bytes)));
      if (decoded is! List<dynamic>) {
        throw const FormatException('Expected a place list.');
      }

      final places = <OfflinePlace>[];
      for (final item in decoded) {
        if (item is! Map) {
          throw const FormatException('Invalid offline place record.');
        }
        places.add(OfflinePlace.fromJson(Map<String, dynamic>.from(item)));
      }
      if (places.isEmpty) {
        throw const FormatException('Offline place list is empty.');
      }
      return OfflinePlaceIndex(places);
    } on FormatException {
      throw const OfflinePlaceDataException(
        'Offline location data could not be read.',
      );
    }
  }
}
