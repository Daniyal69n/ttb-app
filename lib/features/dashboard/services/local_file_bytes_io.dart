import 'dart:io';
import 'dart:typed_data';

Future<Uint8List> readLocalFile(Uri uri) => File(uri.toFilePath()).readAsBytes();

Future<String> copyBytesForOpening(String fileName, List<int> bytes) async {
  final file = File('${Directory.systemTemp.path}/$fileName');
  await file.writeAsBytes(bytes, flush: true);
  return file.path;
}
