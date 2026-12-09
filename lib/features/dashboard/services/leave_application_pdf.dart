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
    document.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(36),
        build: (context) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            pw.Container(
              color: PdfColor.fromInt(0xFF923FC1),
              padding: const pw.EdgeInsets.all(12),
              child: pw.Text(
                'TTB OpsDesk Leave Application',
                style: pw.TextStyle(
                  color: PdfColors.white,
                  fontSize: 18,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
            ),
            pw.SizedBox(height: 16),
            _line('Employee', application.employeeName ?? 'Employee'),
            _line('Leave type', application.type.name.toUpperCase()),
            _line('From', date(application.fromDate)),
            _line('To', date(application.toDate)),
            _line('Days', application.days.toString()),
            _line('Status', application.status.name),
            _line('Submitted', date(application.submittedAt)),
            pw.SizedBox(height: 12),
            pw.Text('Reason', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
            pw.SizedBox(height: 4),
            pw.Text(application.reason),
            pw.Spacer(),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                _sign('Employee'),
                _sign('GM / Admin / Director'),
              ],
            ),
          ],
        ),
      ),
    );
    return document;
  }

  pw.Widget _line(String label, String value) => pw.Padding(
    padding: const pw.EdgeInsets.only(bottom: 6),
    child: pw.Row(
      children: [
        pw.SizedBox(width: 110, child: pw.Text(label)),
        pw.Expanded(child: pw.Text(value)),
      ],
    ),
  );

  pw.Widget _sign(String label) => pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      pw.Container(width: 180, height: 1, color: PdfColors.black),
      pw.SizedBox(height: 4),
      pw.Text(label),
    ],
  );
}
