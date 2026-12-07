import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:printing/printing.dart';

import '../../../core/network/api_client.dart';
import '../models/daily_sheet.dart';
import '../models/tentative_sheet.dart';
import 'daily_sheet_service.dart';
import 'tentative_sheet_service.dart';

class ApiTentativeSheetService implements TentativeSheetService {
  const ApiTentativeSheetService();

  @override
  Stream<List<TentativeSheetDocument>> watchForAdmin() =>
      Stream.fromFuture(_fetchDocuments());

  @override
  Stream<List<DailySheet>> watchPublishedForEmployee({
    required String employeeId,
  }) => Stream.fromFuture(_fetchDocuments()).map(
    (documents) => documents
        .where((document) => document.status == TentativeSheetStatus.published)
        .map(_dailySheet)
        .toList(growable: false),
  );

  Future<List<TentativeSheetDocument>> _fetchDocuments() async {
    final response = await ApiClient.instance.get('/sheets');
    final data = response['data'];
    if (data is! List) {
      throw const TentativeSheetServiceUnavailableException(
        'The tentative sheet response was invalid.',
      );
    }
    return data.map((item) {
      if (item is! Map) {
        throw const TentativeSheetServiceUnavailableException(
          'The tentative sheet response was invalid.',
        );
      }
      try {
        return _document(Map<String, dynamic>.from(item));
      } on FormatException {
        throw const TentativeSheetServiceUnavailableException(
          'The tentative sheet response was invalid.',
        );
      }
    }).toList(growable: false);
  }

  @override
  Future<TentativeSheetDocument> saveDraft({
    required TentativeSheetDocument document,
    required Uint8List pdfBytes,
  }) async {
    final isNew = document.id.startsWith('sheet-');
    final body = _requestBody(document);
    final response = isNew
        ? await ApiClient.instance.post(
            '/sheets',
            body,
            authenticated: true,
          )
        : await ApiClient.instance.put(
            '/sheets/${document.id}',
            body,
            authenticated: true,
          );
    var saved = _document(_responseData(response));
    final pdfResponse = await ApiClient.instance.postMultipart(
      '/sheets/${saved.id}/pdf',
      fields: const {},
      fileField: 'pdf',
      fileName: '${saved.id}.pdf',
      contentType: 'application/pdf',
      bytes: pdfBytes,
      authenticated: true,
    );
    saved = _document(_responseData(pdfResponse));
    return saved;
  }

  @override
  Future<TentativeSheetDocument> publish({
    required TentativeSheetDocument document,
    required Uint8List pdfBytes,
  }) async {
    final saved = await saveDraft(document: document, pdfBytes: pdfBytes);
    final response = await ApiClient.instance.post(
      '/sheets/${saved.id}/publish',
      const {},
      authenticated: true,
    );
    return _document(_responseData(response));
  }

  @override
  Future<void> archive({required String sheetId}) async {
    await ApiClient.instance.post(
      '/sheets/$sheetId/archive',
      const {},
      authenticated: true,
    );
  }

  @override
  Future<Uint8List> loadPublishedPdf(DailySheet sheet) async =>
      _loadBytes(sheet.pdfReference);

  @override
  Future<Uri> downloadPublishedSheet({
    required DailySheet sheet,
    required String fileName,
  }) async {
    final bytes = await _loadBytes(sheet.pdfReference);
    final path = await FilePicker.saveFile(
      dialogTitle: 'Save published tentative sheet',
      fileName: fileName,
      bytes: bytes,
    );
    if (path == null) {
      throw const DailySheetFileException('Download was cancelled.');
    }
    return path;
  }

  @override
  Future<void> openDownloadedSheet(Uri uri) async {
    final bytes = await File(uri.toFilePath()).readAsBytes();
    await Printing.layoutPdf(onLayout: (_) async => bytes);
  }

  @override
  Future<void> shareDownloadedSheet(Uri uri) async {
    final bytes = await File(uri.toFilePath()).readAsBytes();
    await Printing.sharePdf(bytes: bytes, filename: uri.pathSegments.last);
  }

  Future<Uint8List> _loadBytes(String value) async {
    final uri = Uri.tryParse(value);
    if (uri == null || uri.scheme != 'https') {
      throw const DailySheetFileException('The published PDF link is invalid.');
    }
    final client = HttpClient();
    try {
      final response = await client.getUrl(uri).then((request) => request.close());
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw DailySheetFileException(
          'The PDF server returned ${response.statusCode}.',
        );
      }
      final builder = await response.fold<BytesBuilder>(
        BytesBuilder(),
        (builder, chunk) => builder..add(chunk),
      );
      return builder.takeBytes();
    } on SocketException {
      throw const DailySheetFileException(
        'Unable to reach the published PDF server.',
      );
    } finally {
      client.close(force: true);
    }
  }

  Map<String, dynamic> _requestBody(TentativeSheetDocument document) => {
    'dateFor': _dateKey(document.date),
    'cbre': document.cbre,
    'content': {
      'title': document.title,
      'preparedByName': document.preparedBy,
      'columns': [
        for (final column in document.columns)
          {
            'id': column.id,
            'title': column.title,
            'isRequired': column.isRequired,
          },
      ],
      'sections': [
        for (final section in document.sections)
          {
            'id': section.id,
            'title': section.title,
            'rows': [
              for (final row in section.rows)
                {'id': row.id, 'values': row.values},
            ],
          },
      ],
    },
  };

  TentativeSheetDocument _document(Map<String, dynamic> json) {
    final contentValue = json['content'];
    final content = contentValue is Map
        ? Map<String, dynamic>.from(contentValue)
        : const <String, dynamic>{};
    final preparedValue = json['preparedBy'];
    final prepared = preparedValue is Map
        ? Map<String, dynamic>.from(preparedValue)
        : const <String, dynamic>{};
    final date = DateTime.tryParse('${json['dateFor']}');
    if (json['_id'] is! String || date == null) {
      throw const FormatException('The tentative sheet was invalid.');
    }
    final columnsValue = content['columns'];
    final sectionsValue = content['sections'];
    final columns = columnsValue is List
        ? columnsValue.map(_column).toList(growable: false)
        : defaultTentativeSheetColumns();
    final sections = sectionsValue is List
        ? sectionsValue.map(_section).toList(growable: false)
        : defaultTentativeSheetSections();
    final createdAt = DateTime.tryParse('${json['createdAt']}');
    final updatedAt = DateTime.tryParse('${json['updatedAt']}');
    final publishedAt = json['publishedAt'] == null
        ? null
        : DateTime.tryParse('${json['publishedAt']}');
    final pdfValue = json['pdf'];
    final pdf = pdfValue is Map
        ? Map<String, dynamic>.from(pdfValue)
        : const <String, dynamic>{};
    final status = switch (json['status']) {
      'Published' => TentativeSheetStatus.published,
      'Archived' => TentativeSheetStatus.archived,
      _ => TentativeSheetStatus.draft,
    };
    return TentativeSheetDocument(
      id: json['_id'] as String,
      date: DateTime(date.year, date.month, date.day),
      title: content['title'] as String? ?? 'Tentative Daily Movement Report',
      cbre: json['cbre'] as String? ?? '',
      preparedBy:
          content['preparedByName'] as String? ??
          prepared['fullName'] as String? ??
          '',
      columns: columns,
      sections: sections,
      status: status,
      createdAt: createdAt?.toLocal(),
      updatedAt: updatedAt?.toLocal(),
      publishedAt: publishedAt?.toLocal(),
      createdByAdminId: prepared['_id']?.toString(),
      revision: json['revision'] is num
          ? (json['revision'] as num).toInt()
          : 1,
      pdfUrl: pdf['secureUrl'] as String?,
    );
  }

  TentativeSheetColumn _column(Object? value) {
    if (value is! Map ||
        value['id'] is! String ||
        value['title'] is! String) {
      throw const FormatException('A tentative sheet column was invalid.');
    }
    return TentativeSheetColumn(
      id: value['id'] as String,
      title: value['title'] as String,
      isRequired: value['isRequired'] == true,
    );
  }

  TentativeSheetSection _section(Object? value) {
    if (value is! Map ||
        value['id'] is! String ||
        value['title'] is! String ||
        value['rows'] is! List) {
      throw const FormatException('A tentative sheet section was invalid.');
    }
    return TentativeSheetSection(
      id: value['id'] as String,
      title: value['title'] as String,
      rows: (value['rows'] as List).map(_row).toList(growable: false),
    );
  }

  TentativeSheetRow _row(Object? value) {
    if (value is! Map || value['id'] is! String || value['values'] is! Map) {
      throw const FormatException('A tentative sheet row was invalid.');
    }
    final values = Map<String, dynamic>.from(value['values'] as Map);
    return TentativeSheetRow(
      id: value['id'] as String,
      values: values.map((key, value) => MapEntry(key, value?.toString() ?? '')),
    );
  }

  DailySheet _dailySheet(TentativeSheetDocument document) {
    final pdfUrl = document.pdfUrl;
    if (pdfUrl == null || pdfUrl.isEmpty) {
      throw const FormatException('Published sheet has no PDF file.');
    }
    return DailySheet(
      id: document.id,
      date: document.date,
      title: document.title,
      pdfReference: pdfUrl,
      status: DailySheetPublicationStatus.published,
      publishedAt: document.publishedAt,
      createdByAdmin: document.preparedBy,
    );
  }

  Map<String, dynamic> _responseData(Map<String, dynamic> response) {
    final data = response['data'];
    if (data is! Map) {
      throw const ApiException('The tentative sheet response was invalid.');
    }
    return Map<String, dynamic>.from(data);
  }

  String _dateKey(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';
}
