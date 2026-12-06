enum OfflinePlaceKind { poi, area, city }

class OfflinePlace {
  const OfflinePlace({
    required this.kind,
    required this.name,
    required this.latitude,
    required this.longitude,
    this.area,
    this.city,
  });

  final OfflinePlaceKind kind;
  final String name;
  final double latitude;
  final double longitude;
  final String? area;
  final String? city;

  factory OfflinePlace.fromJson(Map<String, dynamic> json) {
    final kindValue = json['kind'];
    final name = json['name'];
    final latitude = json['lat'];
    final longitude = json['lon'];
    if (kindValue is! String ||
        name is! String ||
        name.isEmpty ||
        latitude is! num ||
        longitude is! num) {
      throw const FormatException('Invalid offline place record.');
    }

    final kind = switch (kindValue) {
      'poi' => OfflinePlaceKind.poi,
      'area' => OfflinePlaceKind.area,
      'city' => OfflinePlaceKind.city,
      _ => throw const FormatException('Unknown offline place kind.'),
    };
    final area = json['area'];
    final city = json['city'];
    if ((area != null && area is! String) ||
        (city != null && city is! String)) {
      throw const FormatException('Invalid offline place labels.');
    }

    return OfflinePlace(
      kind: kind,
      name: name,
      latitude: latitude.toDouble(),
      longitude: longitude.toDouble(),
      area: area as String?,
      city: city as String?,
    );
  }
}

class PlaceLookupResult {
  const PlaceLookupResult({this.venueName, this.areaName, this.cityName});

  final String? venueName;
  final String? areaName;
  final String? cityName;

  String get primaryLabel =>
      venueName ?? areaName ?? 'Location name unavailable';
}
