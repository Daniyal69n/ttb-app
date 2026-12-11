import 'dart:typed_data';

import 'package:http/http.dart' as http;

Future<Uint8List> readLocalFile(Uri uri) async {
  final response = await http.get(uri);
  if (response.statusCode < 200 || response.statusCode >= 300) {
    throw Exception('Could not read the saved file.');
  }
  return response.bodyBytes;
}

Future<String> copyBytesForOpening(String fileName, List<int> bytes) async {
  throw UnsupportedError(fileName);
}
