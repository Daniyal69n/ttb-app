import 'dart:typed_data';

import '../models/daily_sheet.dart';
import '../models/tentative_sheet.dart';
import 'daily_sheet_service.dart';

abstract interface class TentativeSheetService implements DailySheetService {
  Stream<List<TentativeSheetDocument>> watchForAdmin();

  @override
  Stream<List<DailySheet>> watchPublishedForEmployee({
    required String employeeId,
  });

  Future<TentativeSheetDocument> saveDraft({
    required TentativeSheetDocument document,
    required Uint8List pdfBytes,
  });

  Future<TentativeSheetDocument> publish({
    required TentativeSheetDocument document,
    required Uint8List pdfBytes,
  });

  Future<void> archive({required String sheetId});
}

class TentativeSheetServiceUnavailableException
    extends DailySheetFileException {
  const TentativeSheetServiceUnavailableException([
    super.message =
        'Tentative sheet storage is not connected. Connect the shared '
        'backend before saving or publishing.',
  ]);
}

class UnconfiguredTentativeSheetService implements TentativeSheetService {
  const UnconfiguredTentativeSheetService();

  @override
  Stream<List<TentativeSheetDocument>> watchForAdmin() =>
      Stream.error(const TentativeSheetServiceUnavailableException());

  @override
  Stream<List<DailySheet>> watchPublishedForEmployee({
    required String employeeId,
  }) => Stream.error(const TentativeSheetServiceUnavailableException());

  @override
  Future<TentativeSheetDocument> saveDraft({
    required TentativeSheetDocument document,
    required Uint8List pdfBytes,
  }) => Future.error(const TentativeSheetServiceUnavailableException());

  @override
  Future<TentativeSheetDocument> publish({
    required TentativeSheetDocument document,
    required Uint8List pdfBytes,
  }) => Future.error(const TentativeSheetServiceUnavailableException());

  @override
  Future<void> archive({required String sheetId}) =>
      Future.error(const TentativeSheetServiceUnavailableException());

  @override
  Future<Uri> downloadPublishedSheet({
    required DailySheet sheet,
    required String fileName,
  }) => Future.error(const TentativeSheetServiceUnavailableException());

  @override
  Future<Uint8List> loadPublishedPdf(DailySheet sheet) =>
      Future.error(const TentativeSheetServiceUnavailableException());

  @override
  Future<void> openDownloadedSheet(Uri uri) =>
      Future.error(const TentativeSheetServiceUnavailableException());

  @override
  Future<void> shareDownloadedSheet(Uri uri) =>
      Future.error(const TentativeSheetServiceUnavailableException());
}
