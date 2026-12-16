import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/leave_management_data.dart';

class LeaveApplicationPdf {
  const LeaveApplicationPdf();

  Future<pw.Document> build(LeaveApplication application) async {
    final document = pw.Document();
    String date(DateTime value) =>
        '${value.day.toString().padLeft(2, '0')}-'
        '${value.month.toString().padLeft(2, '0')}-${value.year}';
    String clock(int? minute) {
      if (minute == null) return '';
      final hour = minute ~/ 60;
      final rest = minute % 60;
      return '${hour.toString().padLeft(2, '0')}:${rest.toString().padLeft(2, '0')}';
    }

    final hours = application.startMinuteOfDay != null &&
            application.endMinuteOfDay != null
        ? application.endMinuteOfDay! - application.startMinuteOfDay!
        : 0;
    final hourLabel = hours > 0
        ? (hours % 60 == 0
              ? (hours ~/ 60).toString()
              : (hours / 60).toStringAsFixed(1))
        : '';
    final dayLabel = application.type == LeaveType.shortTime
        ? ''
        : application.days.toString();
    final approval = application.approvalRecords.isEmpty
        ? null
        : application.approvalRecords.last;
    final approved =
        approval != null && approval.decision == LeaveDecision.approved
        ? approval
        : null;

    document.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(36, 28, 36, 28),
        build: (context) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      'TTB',
                      style: pw.TextStyle(
                        fontSize: 22,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                    pw.Text(
                      'T&T Brothers',
                      style: const pw.TextStyle(fontSize: 10),
                    ),
                  ],
                ),
                pw.Spacer(),
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    pw.Text(
                      'GD-EL-28',
                      style: pw.TextStyle(
                        fontSize: 12,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                    pw.Text(
                      'ISO 45001:2018',
                      style: const pw.TextStyle(fontSize: 8),
                    ),
                  ],
                ),
              ],
            ),
            pw.SizedBox(height: 14),
            _box('Employee Leave Request Form'),
            pw.SizedBox(height: 16),
            pw.Row(
              children: [
                pw.Expanded(
                  flex: 3,
                  child: _field(
                    'Employee Name',
                    application.employeeName ?? 'Employee',
                  ),
                ),
                pw.SizedBox(width: 16),
                pw.Expanded(
                  flex: 2,
                  child: _field('Date', date(application.submittedAt)),
                ),
              ],
            ),
            pw.SizedBox(height: 10),
            pw.Row(
              children: [
                pw.Expanded(
                  child: _field('Department', application.department ?? ''),
                ),
                pw.SizedBox(width: 16),
                pw.Expanded(
                  child: _field(
                    'Supervisor Name',
                    application.supervisorName ?? '',
                  ),
                ),
              ],
            ),
            pw.SizedBox(height: 14),
            _box('Reason for Leave'),
            pw.SizedBox(height: 8),
            pw.Row(
              children: [
                _check('Sick leave', application.type == LeaveType.sick),
                pw.SizedBox(width: 28),
                _check('Casual Leave', application.type == LeaveType.casual),
              ],
            ),
            pw.SizedBox(height: 8),
            pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                _check(
                  'Other',
                  application.type == LeaveType.extraordinary ||
                      application.type == LeaveType.shortTime,
                ),
                pw.SizedBox(width: 8),
                pw.Expanded(child: pw.Text(application.reason)),
              ],
            ),
            pw.SizedBox(height: 14),
            _box('Leave Requested'),
            pw.SizedBox(height: 8),
            pw.Row(
              children: [
                pw.Expanded(child: _field('From', date(application.fromDate))),
                pw.SizedBox(width: 8),
                pw.Expanded(
                  child: _field('Time', clock(application.startMinuteOfDay)),
                ),
                pw.SizedBox(width: 8),
                pw.Expanded(
                  flex: 2,
                  child: _field('Total Number of Hours Requested', hourLabel),
                ),
              ],
            ),
            pw.SizedBox(height: 8),
            pw.Row(
              children: [
                pw.Expanded(child: _field('To', date(application.toDate))),
                pw.SizedBox(width: 8),
                pw.Expanded(
                  child: _field('Time', clock(application.endMinuteOfDay)),
                ),
                pw.SizedBox(width: 8),
                pw.Expanded(
                  flex: 2,
                  child: _field('Total Number of Days Requested', dayLabel),
                ),
              ],
            ),
            pw.SizedBox(height: 18),
            pw.Row(
              children: [
                pw.Expanded(child: _field('Employee Signature', '')),
                pw.SizedBox(width: 16),
                pw.Expanded(
                  child: _field('Date', date(application.submittedAt)),
                ),
              ],
            ),
            pw.SizedBox(height: 4),
            pw.Text(
              application.status == LeaveStatus.approved
                  ? 'Electronically generated, already online approved.'
                  : 'Electronically generated.',
              style: pw.TextStyle(
                fontSize: 9,
                fontStyle: pw.FontStyle.italic,
              ),
            ),
            pw.SizedBox(height: 16),
            _box('Office Use Only'),
            pw.SizedBox(height: 8),
            _field(
              'Comments',
              application.approvalComment ?? approval?.comment ?? '',
            ),
            pw.SizedBox(height: 10),
            _field('Approved By', approved?.approverName ?? ''),
            pw.SizedBox(height: 10),
            pw.Row(
              children: [
                pw.Expanded(child: _field('Admin Signature', '')),
                pw.SizedBox(width: 16),
                pw.Expanded(
                  child: _field(
                    'Date',
                    approved == null ? '' : date(approved.decidedAt),
                  ),
                ),
              ],
            ),
            pw.SizedBox(height: 14),
            pw.Center(
              child: pw.Text(
                application.status == LeaveStatus.approved
                    ? 'Electronically generated, already online approved. ISO 45001:2018'
                    : 'Electronically generated. ISO 45001:2018',
                style: pw.TextStyle(
                  fontSize: 9,
                  fontStyle: pw.FontStyle.italic,
                ),
              ),
            ),
          ],
        ),
      ),
    );
    return document;
  }

  pw.Widget _box(String title) => pw.Container(
    alignment: pw.Alignment.center,
    padding: const pw.EdgeInsets.symmetric(vertical: 6, horizontal: 8),
    decoration: pw.BoxDecoration(border: pw.Border.all(width: 1.2)),
    child: pw.Text(
      title,
      style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold),
    ),
  );

  pw.Widget _field(String label, String value) => pw.Row(
    crossAxisAlignment: pw.CrossAxisAlignment.end,
    children: [
      pw.Text('$label: ', style: const pw.TextStyle(fontSize: 11)),
      pw.Expanded(
        child: pw.Container(
          padding: const pw.EdgeInsets.only(bottom: 1),
          decoration: const pw.BoxDecoration(
            border: pw.Border(bottom: pw.BorderSide(width: 0.7)),
          ),
          child: pw.Text(value, style: const pw.TextStyle(fontSize: 11)),
        ),
      ),
    ],
  );

  pw.Widget _check(String label, bool checked) => pw.Row(
    mainAxisSize: pw.MainAxisSize.min,
    children: [
      pw.Container(
        width: 12,
        height: 12,
        alignment: pw.Alignment.center,
        decoration: pw.BoxDecoration(border: pw.Border.all(width: 1)),
        child: checked
            ? pw.Text(
                'X',
                style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold),
              )
            : null,
      ),
      pw.SizedBox(width: 6),
      pw.Text(label, style: const pw.TextStyle(fontSize: 11)),
    ],
  );
}
