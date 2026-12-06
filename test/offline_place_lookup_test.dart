import 'package:flutter_test/flutter_test.dart';

import 'package:opsdesk/features/dashboard/models/employee_location.dart';
import 'package:opsdesk/features/dashboard/models/offline_place.dart';
import 'package:opsdesk/features/dashboard/services/offline_place_lookup_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('resolves Giga Mall and its mapped area and city offline', () async {
    final result = await const OfflinePlaceLookupService().lookup(
      EmployeeLocation(
        latitude: 33.521105,
        longitude: 73.158282,
        accuracyMeters: 10,
        capturedAt: DateTime(2026, 12, 1),
      ),
    );

    expect(result.venueName, 'Giga Mall');
    expect(result.areaName, 'DHA Phase 2');
    expect(result.cityName, 'Islamabad');
  });

  test('uses nearby mapped city labels for Jinnah Garden', () async {
    final result = await const OfflinePlaceLookupService().lookup(
      EmployeeLocation(
        latitude: 33.582137,
        longitude: 73.173608,
        accuracyMeters: 5,
        capturedAt: DateTime(2026, 12, 1),
      ),
    );

    expect(result.primaryLabel, 'Jinnah Garden');
    expect(result.cityName, 'Islamabad');
  });

  test('prefers nearby address-city consensus over a nearby town label', () {
    final index = OfflinePlaceIndex([
      const OfflinePlace(
        kind: OfflinePlaceKind.area,
        name: 'Jinnah Garden',
        latitude: 33.568001,
        longitude: 73.17486,
      ),
      const OfflinePlace(
        kind: OfflinePlaceKind.city,
        name: 'Bahria Town',
        latitude: 33.550217,
        longitude: 73.123942,
      ),
      const OfflinePlace(
        kind: OfflinePlaceKind.poi,
        name: 'Mapped address one',
        latitude: 33.585543,
        longitude: 73.159088,
        city: 'Islamabad',
      ),
      const OfflinePlace(
        kind: OfflinePlaceKind.poi,
        name: 'Mapped address two',
        latitude: 33.5991,
        longitude: 73.154559,
        city: 'Islamabad',
      ),
      const OfflinePlace(
        kind: OfflinePlaceKind.poi,
        name: 'Mapped address three',
        latitude: 33.571419,
        longitude: 73.145456,
        city: 'Islamabad',
      ),
      const OfflinePlace(
        kind: OfflinePlaceKind.poi,
        name: 'Contradictory mapped address',
        latitude: 33.581055,
        longitude: 73.142604,
        city: 'Rawalpindi',
      ),
    ]);

    final result = index.lookup(latitude: 33.582137, longitude: 73.173608);

    expect(result.primaryLabel, 'Jinnah Garden');
    expect(result.cityName, 'Islamabad');
  });

  test('selects the nearest mapped POI within 500 metres', () {
    final index = OfflinePlaceIndex([
      const OfflinePlace(
        kind: OfflinePlaceKind.poi,
        name: 'Farther Mall',
        latitude: 33.6854,
        longitude: 73.0479,
      ),
      const OfflinePlace(
        kind: OfflinePlaceKind.poi,
        name: 'Nearest Mall',
        latitude: 33.6848,
        longitude: 73.0479,
        area: 'DHA Phase II',
        city: 'Islamabad',
      ),
    ]);

    final result = index.lookup(latitude: 33.6844, longitude: 73.0479);

    expect(result.venueName, 'Nearest Mall');
    expect(result.areaName, 'DHA Phase II');
    expect(result.cityName, 'Islamabad');
  });

  test('uses the nearest area when no POI is within range', () {
    final index = OfflinePlaceIndex([
      const OfflinePlace(
        kind: OfflinePlaceKind.poi,
        name: 'Distant Restaurant',
        latitude: 33.6944,
        longitude: 73.0479,
      ),
      const OfflinePlace(
        kind: OfflinePlaceKind.area,
        name: 'Blue Area',
        latitude: 33.6854,
        longitude: 73.0479,
      ),
      const OfflinePlace(
        kind: OfflinePlaceKind.city,
        name: 'Islamabad',
        latitude: 33.6844,
        longitude: 73.0479,
      ),
    ]);

    final result = index.lookup(latitude: 33.6844, longitude: 73.0479);

    expect(result.venueName, isNull);
    expect(result.primaryLabel, 'Blue Area');
    expect(result.cityName, 'Islamabad');
  });

  test('does not invent a location when there are no nearby mapped places', () {
    final index = OfflinePlaceIndex([
      const OfflinePlace(
        kind: OfflinePlaceKind.poi,
        name: 'Distant Mall',
        latitude: 34,
        longitude: 74,
      ),
    ]);

    final result = index.lookup(latitude: 33.6844, longitude: 73.0479);

    expect(result.primaryLabel, 'Location name unavailable');
    expect(result.areaName, isNull);
    expect(result.cityName, isNull);
  });
}
