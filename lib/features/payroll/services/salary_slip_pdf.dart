import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/payroll_data.dart';

class SalarySlipPdf {
  const SalarySlipPdf();

  Future<Uint8List> build({
    required PayrollRecord record,
    required int month,
    required int year,
  }) async {
    final document = pw.Document();
    final otherDeductions =
        record.adjustmentTotal < 0 ? -record.adjustmentTotal : 0.0;
    final extraPay = record.adjustmentTotal > 0 ? record.adjustmentTotal : 0.0;
    final gross = record.monthlySalary + extraPay;
    final totalDeduction =
        record.deduction + otherDeductions + record.salaryAdvanceRecovery;

    document.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(42, 36, 42, 32),
        build: (context) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            _header(),
            pw.SizedBox(height: 18),
            pw.Container(height: 1.2, color: PdfColors.black),
            pw.SizedBox(height: 6),
            pw.Center(
              child: pw.Text(
                'S A L A R Y    S L I P',
                style: pw.TextStyle(
                  fontSize: 13,
                  fontWeight: pw.FontWeight.bold,
                  letterSpacing: 1.2,
                ),
              ),
            ),
            pw.SizedBox(height: 6),
            pw.Container(height: 1.2, color: PdfColors.black),
            pw.SizedBox(height: 16),
            pw.Center(
              child: pw.Text(
                'Employee #. ${record.employeeId}',
                style: const pw.TextStyle(fontSize: 11),
              ),
            ),
            pw.SizedBox(height: 3),
            pw.Center(
              child: pw.Text(
                record.employeeName.toUpperCase(),
                style: pw.TextStyle(
                  fontSize: 11,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
            ),
            if (_departmentLine(record).isNotEmpty) ...[
              pw.SizedBox(height: 3),
              pw.Center(
                child: pw.Text(
                  _departmentLine(record),
                  style: const pw.TextStyle(fontSize: 10),
                ),
              ),
            ],
            pw.SizedBox(height: 3),
            pw.Center(
              child: pw.Text(
                'SALARY MONTH: ${_monthName(month).toUpperCase()} $year',
                style: pw.TextStyle(
                  fontSize: 11,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
            ),
            pw.SizedBox(height: 16),
            pw.Container(height: 1, color: PdfColors.black),
            pw.SizedBox(height: 6),
            pw.Row(
              children: [
                pw.Expanded(
                  child: pw.Text(
                    'PAYMENT',
                    style: pw.TextStyle(
                      fontSize: 11,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                ),
                pw.Expanded(
                  child: pw.Text(
                    'DEDUCTIONS',
                    style: pw.TextStyle(
                      fontSize: 11,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            pw.SizedBox(height: 6),
            pw.Container(height: 1, color: PdfColors.black),
            pw.SizedBox(height: 10),
            pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Expanded(
                  child: pw.Column(
                    children: [
                      _amountRow('BASIC PAY', record.monthlySalary),
                      _amountRow('HOUSE RENT ALLOWANCE', 0),
                      _amountRow('CONVEYANCE ALLOWANCE', 0),
                      _amountRow('MEDICAL ALLOWANCE', 0),
                      _amountRow('ADJUSTMENTS', record.adjustmentTotal),
                    ],
                  ),
                ),
                pw.SizedBox(width: 28),
                pw.Expanded(
                  child: pw.Column(
                    children: [
                      _amountRow('LWP DEDUCTION', record.deduction),
                      _amountRow('OTHER DEDUCTIONS', otherDeductions),
                      _amountRow('SALARY ADVANCE RECOVERY', record.salaryAdvanceRecovery),
                    ],
                  ),
                ),
              ],
            ),
            pw.SizedBox(height: 8),
            pw.Container(height: 1, color: PdfColors.black),
            pw.SizedBox(height: 8),
            pw.Row(
              children: [
                pw.Expanded(
                  child: _amountRow('GROSS SALARY', gross, bold: true),
                ),
                pw.SizedBox(width: 28),
                pw.Expanded(
                  child: _amountRow(
                    'TOTAL DEDUCTION',
                    totalDeduction,
                    bold: true,
                  ),
                ),
              ],
            ),
            pw.SizedBox(height: 8),
            pw.Container(height: 1, color: PdfColors.black),
            pw.SizedBox(height: 8),
            pw.Row(
              children: [
                pw.Expanded(
                  child: _amountRow('NET SALARY', record.netPayable, bold: true),
                ),
                pw.SizedBox(width: 28),
                pw.Expanded(child: pw.SizedBox()),
              ],
            ),
            pw.SizedBox(height: 8),
            pw.Container(height: 1.2, color: PdfColors.black),
            pw.SizedBox(height: 14),
            pw.Text(
              'Mode of Payment: Cash / Cheque / Online',
              style: const pw.TextStyle(fontSize: 10),
            ),
            pw.Spacer(),
            pw.Center(
              child: pw.Column(
                children: [
                  pw.Text(
                    'Finance Manager',
                    style: const pw.TextStyle(fontSize: 10),
                  ),
                  pw.Text(
                    'For T&T Brothers',
                    style: const pw.TextStyle(fontSize: 10),
                  ),
                ],
              ),
            ),
            pw.SizedBox(height: 16),
            pw.Center(
              child: pw.Text(
                'This document is electronically generated. Manual signature is not required.',
                style: pw.TextStyle(
                  fontSize: 9,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
      ),
    );
    return document.save();
  }

  pw.Widget _header() => pw.Row(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            'ttb',
            style: pw.TextStyle(
              fontSize: 26,
              fontWeight: pw.FontWeight.bold,
              color: PdfColor.fromInt(0xFF7A4EA3),
            ),
          ),
          pw.Text(
            'T&T Brothers',
            style: pw.TextStyle(
              fontSize: 11,
              fontWeight: pw.FontWeight.bold,
              color: PdfColor.fromInt(0xFF7A4EA3),
            ),
          ),
        ],
      ),
      pw.Spacer(),
      pw.SizedBox(
        width: 250,
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.end,
          children: [
            _headerLine('Wahid House Near Clifton Depot,'),
            _headerLine('Main G.T Road Taru Jabba,'),
            _headerLine('Peshawar, Pakistan'),
            _headerLine('Ph: +92-91-2394476, Fax: +92-91-2393476'),
            _headerLine('E-mail: info@ttb.org.pk'),
            _headerLine('URL: http://www.ttb.org.pk'),
            _headerLine('Branches: Peshawar | Islamabad | Lahore'),
          ],
        ),
      ),
    ],
  );

  pw.Widget _headerLine(String text) => pw.Text(
    text,
    style: const pw.TextStyle(fontSize: 8),
  );

  pw.Widget _amountRow(String label, double amount, {bool bold = false}) {
    final style = pw.TextStyle(
      fontSize: 10,
      fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
    );
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 2),
      child: pw.Row(
        children: [
          pw.Expanded(child: pw.Text(label, style: style)),
          pw.Text(_money(amount), style: style),
        ],
      ),
    );
  }

  String _departmentLine(PayrollRecord record) {
    final department = record.department.trim();
    final title = record.jobTitle.trim();
    if (department.isEmpty && title.isEmpty) return '';
    if (department.isEmpty) return title;
    if (title.isEmpty) return department;
    return '$department, $title';
  }

  String _money(double amount) {
    final negative = amount < 0;
    final fixed = amount.abs().toStringAsFixed(2);
    final parts = fixed.split('.');
    final whole = parts[0];
    final grouped = StringBuffer();
    for (var i = 0; i < whole.length; i++) {
      final remaining = whole.length - i;
      grouped.write(whole[i]);
      if (remaining > 1 && remaining % 3 == 1) grouped.write(',');
    }
    return '${negative ? '-' : ''}$grouped.${parts[1]}';
  }

  String _monthName(int month) => const [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ][month - 1];
}
