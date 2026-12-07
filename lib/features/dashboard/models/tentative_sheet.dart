enum TentativeSheetStatus { draft, published, archived }

class TentativeSheetColumn {
  const TentativeSheetColumn({
    required this.id,
    required this.title,
    this.isRequired = false,
  });

  final String id;
  final String title;
  final bool isRequired;

  TentativeSheetColumn copyWith({String? title}) => TentativeSheetColumn(
    id: id,
    title: title ?? this.title,
    isRequired: isRequired,
  );
}

class TentativeSheetRow {
  const TentativeSheetRow({required this.id, this.values = const {}});

  final String id;
  final Map<String, String> values;
}

class TentativeSheetSection {
  const TentativeSheetSection({
    required this.id,
    required this.title,
    this.rows = const [],
  });

  final String id;
  final String title;
  final List<TentativeSheetRow> rows;
}

class TentativeSheetDocument {
  const TentativeSheetDocument({
    required this.id,
    required this.date,
    required this.title,
    required this.cbre,
    required this.preparedBy,
    required this.columns,
    required this.sections,
    this.status = TentativeSheetStatus.draft,
    this.createdAt,
    this.updatedAt,
    this.publishedAt,
    this.createdByAdminId,
    this.revision = 1,
    this.pdfUrl,
  });

  final String id;
  final DateTime date;
  final String title;
  final String cbre;
  final String preparedBy;
  final List<TentativeSheetColumn> columns;
  final List<TentativeSheetSection> sections;
  final TentativeSheetStatus status;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final DateTime? publishedAt;
  final String? createdByAdminId;
  final int revision;
  final String? pdfUrl;
}

List<TentativeSheetColumn> defaultTentativeSheetColumns() => const [
  TentativeSheetColumn(id: 'wo', title: 'W/O', isRequired: true),
  TentativeSheetColumn(id: 'site', title: 'Site Name', isRequired: true),
  TentativeSheetColumn(id: 'job', title: 'Job Detail', isRequired: true),
  TentativeSheetColumn(id: 'target', title: 'Target Date', isRequired: true),
  TentativeSheetColumn(id: 'worker', title: 'Worker Name', isRequired: true),
  TentativeSheetColumn(id: 'client', title: 'Client name', isRequired: true),
];

List<TentativeSheetSection> defaultTentativeSheetSections() => [
  for (final section in ['MHT', 'PGL', 'APL', 'Cleaning Work PGL', 'HVAC PGL'])
    TentativeSheetSection(
      id: section.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-'),
      title: section,
    ),
];

TentativeSheetDocument createTentativeSheetDraft({
  required String adminId,
  DateTime? date,
}) {
  final now = DateTime.now();
  final reportDate = date ?? now;
  return TentativeSheetDocument(
    id: 'sheet-${now.microsecondsSinceEpoch}',
    date: DateTime(reportDate.year, reportDate.month, reportDate.day),
    title: 'Tentative Daily Movement Report',
    cbre: 'CBRE',
    preparedBy: '',
    columns: defaultTentativeSheetColumns(),
    sections: defaultTentativeSheetSections(),
    createdAt: now,
    updatedAt: now,
    createdByAdminId: adminId,
  );
}
