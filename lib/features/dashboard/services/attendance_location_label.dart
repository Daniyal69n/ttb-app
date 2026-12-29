import '../models/employee_location.dart';
import '../models/offline_place.dart';
import 'offline_place_lookup_service.dart';

String? readableAttendancePlace(String? address) {
  if (address == null) return null;
  var text = address.trim();
  if (text.isEmpty) return null;
  text = text
      .replaceAll(
        RegExp(r'Last known location\s*·\s*', caseSensitive: false),
        '',
      )
      .replaceAll(
        RegExp(r'\s*·?\s*Automatic checkout at 6:01 PM', caseSensitive: false),
        '',
      )
      .replaceAll(RegExp(r'^\s*·\s*|\s*·\s*$'), '')
      .trim();
  if (text.isEmpty ||
      text.toLowerCase() == 'location name unavailable' ||
      text.toLowerCase() == 'location unavailable') {
    return null;
  }
  return text;
}

Future<String?> resolveAttendancePlace({
  String? address,
  EmployeeLocation? location,
  PlaceLookupService places = const OfflinePlaceLookupService(),
}) async {
  final cleaned = readableAttendancePlace(address);
  if (cleaned != null) return cleaned;
  if (location == null) return null;
  try {
    final place = await places.lookup(location);
    final label = place.primaryLabel.trim();
    if (label.isNotEmpty && label != 'Location name unavailable') {
      return label;
    }
    final area = place.areaName?.trim();
    if (area != null && area.isNotEmpty) return area;
    final city = place.cityName?.trim();
    if (city != null && city.isNotEmpty) return city;
  } catch (_) {
    // Coordinates still show where the person checked out.
  }
  return '${location.latitude.toStringAsFixed(5)}, '
      '${location.longitude.toStringAsFixed(5)}';
}

PlaceLookupResult? placeFromAttendanceAddress(String? address) {
  final cleaned = readableAttendancePlace(address);
  if (cleaned == null) return null;
  return PlaceLookupResult(venueName: cleaned);
}
