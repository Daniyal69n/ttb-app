enum DailySheetPublicationStatus { draft, published, archived }

class DailySheet {
  const DailySheet({
    required this.id,
    required this.date,
    required this.title,
    required this.pdfReference,
    required this.status,
    this.publishedAt,
    this.createdByAdmin,
    this.visibleToEmployeeIds = const [],
  });

  final String id;
  final DateTime date;
  final String title;
  final String pdfReference;
  final DailySheetPublicationStatus status;
  final DateTime? publishedAt;
  final String? createdByAdmin;
  final List<String> visibleToEmployeeIds;

  bool isVisibleTo(String employeeId) =>
      visibleToEmployeeIds.isEmpty || visibleToEmployeeIds.contains(employeeId);
}
