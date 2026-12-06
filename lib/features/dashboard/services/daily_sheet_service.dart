import 'dart:typed_data';

import '../models/daily_sheet.dart';

abstract interface class DailySheetService {
  Stream<List<DailySheet>> watchPublishedForEmployee({
    required String employeeId,
  });

  Future<Uint8List> loadPublishedPdf(DailySheet sheet);

  Future<Uri> downloadPublishedSheet({
    required DailySheet sheet,
    required String fileName,
  });

  Future<void> openDownloadedSheet(Uri uri);

  Future<void> shareDownloadedSheet(Uri uri);
}

abstract final class DailySheetPdfTemplate {
  static const assetPath = 'assets/documents/1st Dec Tentative.pdf';
}

class UnconfiguredDailySheetService implements DailySheetService {
  const UnconfiguredDailySheetService();

  @override
  Stream<List<DailySheet>> watchPublishedForEmployee({
    required String employeeId,
  }) => Stream.error(
    const DailySheetFileException(
      'Shared published-sheet storage is not connected.',
    ),
  );

  @override
  Future<Uri> downloadPublishedSheet({
    required DailySheet sheet,
    required String fileName,
  }) => Future.error(
    const DailySheetFileException(
      'Shared PDF storage is not connected; no file was downloaded.',
    ),
  );

  @override
  Future<Uint8List> loadPublishedPdf(DailySheet sheet) => Future.error(
    const DailySheetFileException(
      'Shared PDF storage is not connected; no file can be previewed.',
    ),
  );

  @override
  Future<void> openDownloadedSheet(Uri uri) => Future.error(
    const DailySheetFileException('No published PDF is available to open.'),
  );

  @override
  Future<void> shareDownloadedSheet(Uri uri) => Future.error(
    const DailySheetFileException('No published PDF is available to share.'),
  );
}

class DailySheetFileException implements Exception {
  const DailySheetFileException(this.message);

  final String message;

  @override
  String toString() => message;
}
