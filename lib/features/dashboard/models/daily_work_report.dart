class DailyWorkReport {
  const DailyWorkReport({
    required this.id,
    required this.reportDate,
    required this.siteName,
    required this.siteLocation,
    required this.assignedWork,
    required this.completedWork,
    required this.pendingWork,
    required this.delayReason,
    required this.workingHours,
    required this.materials,
    required this.issues,
    required this.additionalRemarks,
    required this.expenseIds,
    required this.attachments,
    required this.status,
    required this.submittedAt,
    required this.reviewerRole,
    required this.history,
    required this.correctionRequests,
    this.employeeName,
    this.employeeId,
    this.employeeUserId,
    this.employeeRole,
    this.reviewRemarks,
  });

  final String id;
  final DateTime reportDate;
  final String siteName;
  final String siteLocation;
  final String assignedWork;
  final String completedWork;
  final String pendingWork;
  final String delayReason;
  final double workingHours;
  final List<DailyReportMaterial> materials;
  final String issues;
  final String additionalRemarks;
  final List<String> expenseIds;
  final List<DailyReportAttachment> attachments;
  final String status;
  final DateTime submittedAt;
  final String reviewerRole;
  final String? employeeName;
  final String? employeeId;
  final String? employeeUserId;
  final String? employeeRole;
  final String? reviewRemarks;
  final List<Map<String, dynamic>> history;
  final List<DailyReportCorrectionRequest> correctionRequests;

  bool get hasApprovedCorrection =>
      correctionRequests.any((request) => request.status == 'Approved');

  factory DailyWorkReport.fromJson(Map<String, dynamic> json) {
    final userValue = json['user'];
    final user = userValue is Map
        ? Map<String, dynamic>.from(userValue)
        : const <String, dynamic>{};
    final date = DateTime.tryParse('${json['reportDate']}');
    final submittedAt = DateTime.tryParse('${json['submittedAt']}');
    final id = json['_id'];
    final hours = json['workingHours'];
    if (id is! String || date == null || submittedAt == null || hours is! num) {
      throw const FormatException(
        'The daily work report response was invalid.',
      );
    }
    return DailyWorkReport(
      id: id,
      reportDate: DateTime(date.year, date.month, date.day),
      siteName: json['siteName'] as String? ?? '',
      siteLocation: json['siteLocation'] as String? ?? '',
      assignedWork: json['assignedWork'] as String? ?? '',
      completedWork: json['completedWork'] as String? ?? '',
      pendingWork: json['pendingWork'] as String? ?? '',
      delayReason: json['delayReason'] as String? ?? '',
      workingHours: hours.toDouble(),
      materials: _list(
        json['materials'],
      ).map(DailyReportMaterial.fromJson).toList(growable: false),
      issues: json['issues'] as String? ?? '',
      additionalRemarks: json['additionalRemarks'] as String? ?? '',
      expenseIds: _list(json['expenses']).map(_idOf).toList(growable: false),
      attachments: _list(
        json['attachments'],
      ).map(DailyReportAttachment.fromJson).toList(growable: false),
      status: json['status'] as String? ?? 'Pending',
      submittedAt: submittedAt.toLocal(),
      reviewerRole: json['reviewerRole'] as String? ?? '',
      employeeName: user['fullName'] as String?,
      employeeId: user['employeeId'] as String?,
      employeeUserId:
          user['_id']?.toString() ?? (userValue is String ? userValue : null),
      employeeRole:
          user['role'] as String? ?? json['submittedByRole'] as String?,
      reviewRemarks: json['reviewRemarks'] as String?,
      history: _list(json['history'])
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList(growable: false),
      correctionRequests: _list(json['correctionRequests'])
          .whereType<Map>()
          .map(
            (item) => DailyReportCorrectionRequest.fromJson(
              Map<String, dynamic>.from(item),
            ),
          )
          .toList(growable: false),
    );
  }

  static List<dynamic> _list(Object? value) => value is List ? value : const [];

  static String _idOf(Object? value) {
    if (value is Map) return value['_id']?.toString() ?? '';
    return value?.toString() ?? '';
  }
}

class DailyReportMaterial {
  const DailyReportMaterial({required this.name, required this.quantity});

  final String name;
  final String quantity;

  factory DailyReportMaterial.fromJson(Object? value) {
    if (value is! Map ||
        value['name'] is! String ||
        value['quantity'] is! String) {
      throw const FormatException('A daily report material was invalid.');
    }
    return DailyReportMaterial(
      name: value['name'] as String,
      quantity: value['quantity'] as String,
    );
  }
}

class DailyReportAttachment {
  const DailyReportAttachment({
    required this.id,
    required this.fileName,
    required this.url,
    required this.resourceType,
  });

  final String? id;
  final String fileName;
  final String url;
  final String resourceType;

  factory DailyReportAttachment.fromJson(Object? value) {
    if (value is! Map || value['secureUrl'] is! String) {
      throw const FormatException('A daily report attachment was invalid.');
    }
    return DailyReportAttachment(
      id: value['_id']?.toString(),
      fileName: value['originalName'] as String? ?? 'Attachment',
      url: value['secureUrl'] as String,
      resourceType: value['resourceType'] as String? ?? 'image',
    );
  }
}

class DailyReportCorrectionRequest {
  const DailyReportCorrectionRequest({
    required this.id,
    required this.reason,
    required this.requestedChanges,
    required this.status,
    this.reviewerRemarks,
  });

  final String id;
  final String reason;
  final String requestedChanges;
  final String status;
  final String? reviewerRemarks;

  factory DailyReportCorrectionRequest.fromJson(Map<String, dynamic> json) {
    final id = json['requestId'];
    if (id is! String) {
      throw const FormatException('A correction request was invalid.');
    }
    return DailyReportCorrectionRequest(
      id: id,
      reason: json['reason'] as String? ?? '',
      requestedChanges: json['requestedChanges'] as String? ?? '',
      status: json['status'] as String? ?? 'Pending',
      reviewerRemarks: json['reviewerRemarks'] as String?,
    );
  }
}
