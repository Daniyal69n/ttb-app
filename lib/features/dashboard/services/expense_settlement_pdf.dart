import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/expense_claim.dart';

class ExpenseSettlementPdf {
  const ExpenseSettlementPdf();

  Future<pw.Document> build(ExpenseClaim claim) async {
    final document = pw.Document();
    final stamp = switch (claim.status) {
      ExpenseClaimStatus.rejected => 'REJECTED',
      ExpenseClaimStatus.approved => 'ACCEPTED',
      ExpenseClaimStatus.paid => 'PAID',
      ExpenseClaimStatus.pending => null,
    };
    final stampColor = claim.status == ExpenseClaimStatus.rejected
        ? PdfColors.red800
        : PdfColors.green800;

    document.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(28, 22, 28, 22),
        build: (context) => pw.Stack(
          children: [
            pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: [
                _header(),
                pw.SizedBox(height: 8),
                _title('REQUEST FOR CASH ADVANCE FOR SETTLEMENT'),
                pw.SizedBox(height: 10),
                pw.Row(
                  children: [
                    pw.Expanded(child: _lineField('NAME', claim.employeeName)),
                    pw.SizedBox(width: 16),
                    pw.Expanded(child: _lineField('PROJECT SITE', '')),
                  ],
                ),
                pw.SizedBox(height: 8),
                _sectionLabel('RECEIPTS:'),
                _grid(
                  rows: _moneyRows(
                    filled: claim.advanceApplied > 0
                        ? [
                            _MoneyRow(
                              date: _date(claim.expenseDate),
                              description: 'Cash advance',
                              amount: _money(claim.advanceApplied),
                              remarks: claim.expenseType,
                            ),
                          ]
                        : const [],
                    blankCount: 4,
                  ),
                  totalLabel: 'TOTAL RECEIPTS:',
                  total: _money(claim.advanceApplied),
                ),
                pw.SizedBox(height: 6),
                _sectionLabel('PAYMENTS/EXPENSES:'),
                _grid(
                  rows: _moneyRows(
                    filled: [
                      _MoneyRow(
                        date: _date(claim.expenseDate),
                        description: claim.description?.trim().isNotEmpty == true
                            ? claim.description!.trim()
                            : claim.category,
                        amount: _money(claim.amount),
                        remarks: claim.decisionReason?.trim().isNotEmpty == true
                            ? claim.decisionReason!.trim()
                            : claim.category,
                      ),
                    ],
                    blankCount: 8,
                  ),
                  totalLabel: 'TOTAL EXPENSES:',
                  total: _money(claim.amount),
                  balanceLabel: 'BALANCE (PAYABLE/RECEIVABLE):',
                  balance: _balance(claim),
                ),
                pw.SizedBox(height: 8),
                _signatures(claim),
                pw.SizedBox(height: 8),
                pw.Center(
                  child: pw.Text(
                    'Electronically generated. ISO 45001:2018',
                    style: pw.TextStyle(
                      fontSize: 9,
                      fontStyle: pw.FontStyle.italic,
                    ),
                  ),
                ),
              ],
            ),
            if (stamp != null)
              pw.Positioned(
                right: 36,
                bottom: 78,
                child: pw.Transform.rotate(
                  angle: -0.22,
                  child: _stamp(stamp, stampColor),
                ),
              ),
          ],
        ),
      ),
    );
    return document;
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
              fontSize: 22,
              fontWeight: pw.FontWeight.bold,
              color: PdfColor.fromInt(0xFF7A4EA3),
            ),
          ),
          pw.Text(
            'T&T Brothers',
            style: pw.TextStyle(
              fontSize: 9,
              color: PdfColor.fromInt(0xFF7A4EA3),
            ),
          ),
        ],
      ),
      pw.Spacer(),
      pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.end,
        children: [
          pw.Text(
            'GD-CAS-01',
            style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold),
          ),
          pw.Text('Revision # 00', style: const pw.TextStyle(fontSize: 9)),
          pw.Text(
            'ISO 45001:2018',
            style: const pw.TextStyle(fontSize: 8),
          ),
        ],
      ),
    ],
  );

  pw.Widget _title(String text) => pw.Container(
    alignment: pw.Alignment.center,
    padding: const pw.EdgeInsets.symmetric(vertical: 5),
    decoration: pw.BoxDecoration(border: pw.Border.all(width: 0.8)),
    child: pw.Text(
      text,
      style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold),
    ),
  );

  pw.Widget _lineField(String label, String value) => pw.Row(
    crossAxisAlignment: pw.CrossAxisAlignment.end,
    children: [
      pw.Text(
        '$label:',
        style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold),
      ),
      pw.SizedBox(width: 6),
      pw.Expanded(
        child: pw.Container(
          padding: const pw.EdgeInsets.only(bottom: 1),
          decoration: const pw.BoxDecoration(
            border: pw.Border(bottom: pw.BorderSide(width: 0.6)),
          ),
          child: pw.Text(value, style: const pw.TextStyle(fontSize: 9)),
        ),
      ),
    ],
  );

  pw.Widget _sectionLabel(String text) => pw.Container(
    padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 2),
    decoration: const pw.BoxDecoration(
      border: pw.Border(
        left: pw.BorderSide(width: 0.6),
        right: pw.BorderSide(width: 0.6),
        top: pw.BorderSide(width: 0.6),
      ),
    ),
    child: pw.Text(
      text,
      style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold),
    ),
  );

  List<_MoneyRow> _moneyRows({
    required List<_MoneyRow> filled,
    required int blankCount,
  }) => [
    ...filled,
    for (var index = filled.length; index < blankCount; index++)
      const _MoneyRow(date: '', description: '', amount: '', remarks: ''),
  ];

  pw.Widget _grid({
    required List<_MoneyRow> rows,
    required String totalLabel,
    required String total,
    String? balanceLabel,
    String? balance,
  }) {
    pw.Widget cell(String text, {bool bold = false, pw.Alignment? align}) =>
        pw.Container(
          height: 16,
          alignment: align ?? pw.Alignment.centerLeft,
          padding: const pw.EdgeInsets.symmetric(horizontal: 3),
          child: pw.Text(
            text,
            maxLines: 1,
            style: pw.TextStyle(
              fontSize: 8,
              fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
            ),
          ),
        );

    return pw.Table(
      border: pw.TableBorder.all(width: 0.6),
      columnWidths: const {
        0: pw.FlexColumnWidth(1.3),
        1: pw.FlexColumnWidth(3.2),
        2: pw.FlexColumnWidth(1.4),
        3: pw.FlexColumnWidth(1.8),
      },
      children: [
        pw.TableRow(
          children: [
            cell('DATE.', bold: true, align: pw.Alignment.center),
            cell('DESCRIPTION', bold: true, align: pw.Alignment.center),
            cell('AMOUNT', bold: true, align: pw.Alignment.center),
            cell('REMARKS (If any)', bold: true, align: pw.Alignment.center),
          ],
        ),
        for (final row in rows)
          pw.TableRow(
            children: [
              cell(row.date, align: pw.Alignment.center),
              cell(row.description),
              cell(row.amount, align: pw.Alignment.centerRight),
              cell(row.remarks),
            ],
          ),
        pw.TableRow(
          children: [
            cell(''),
            cell(totalLabel, bold: true, align: pw.Alignment.centerRight),
            cell(total, bold: true, align: pw.Alignment.centerRight),
            cell(''),
          ],
        ),
        if (balanceLabel != null && balance != null)
          pw.TableRow(
            children: [
              cell(''),
              cell(balanceLabel, bold: true, align: pw.Alignment.centerRight),
              cell(balance, bold: true, align: pw.Alignment.centerRight),
              cell(''),
            ],
          ),
      ],
    );
  }

  pw.Widget _signatures(ExpenseClaim claim) {
    pw.Widget cell(String text, {bool bold = false}) => pw.Container(
      height: 18,
      alignment: pw.Alignment.centerLeft,
      padding: const pw.EdgeInsets.symmetric(horizontal: 3),
      child: pw.Text(
        text,
        maxLines: 1,
        style: pw.TextStyle(
          fontSize: 7.5,
          fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
        ),
      ),
    );

    final approved =
        claim.status == ExpenseClaimStatus.approved ||
        claim.status == ExpenseClaimStatus.paid;
    return pw.Table(
      border: pw.TableBorder.all(width: 0.6),
      columnWidths: const {
        0: pw.FlexColumnWidth(1.2),
        1: pw.FlexColumnWidth(1.6),
        2: pw.FlexColumnWidth(1.5),
        3: pw.FlexColumnWidth(1.5),
        4: pw.FlexColumnWidth(1.5),
      },
      children: [
        pw.TableRow(
          children: [
            cell(''),
            cell('REQUISITIONER & RECEIVER', bold: true),
            cell('REVIEWED BY', bold: true),
            cell('APPROVED BY', bold: true),
            cell('PAID BY', bold: true),
          ],
        ),
        pw.TableRow(
          children: [
            cell('Name', bold: true),
            cell(claim.employeeName),
            cell(''),
            cell(approved ? claim.approverName ?? '' : ''),
            cell(
              claim.status == ExpenseClaimStatus.paid
                  ? claim.paidByName ?? ''
                  : '',
            ),
          ],
        ),
        pw.TableRow(
          children: [
            cell('Position', bold: true),
            cell(claim.employeeRole ?? ''),
            cell(''),
            cell(approved ? claim.approverRole ?? '' : ''),
            cell(
              claim.status == ExpenseClaimStatus.paid
                  ? claim.paidByRole ?? ''
                  : '',
            ),
          ],
        ),
        pw.TableRow(
          children: [
            cell('Date', bold: true),
            cell(_date(claim.submittedAt)),
            cell(''),
            cell(
              approved && claim.decidedAt != null
                  ? _date(claim.decidedAt!)
                  : '',
            ),
            cell(
              claim.status == ExpenseClaimStatus.paid && claim.paidAt != null
                  ? _date(claim.paidAt!)
                  : '',
            ),
          ],
        ),
        pw.TableRow(
          children: [
            cell('Signature/Stamp', bold: true),
            cell('Electronically generated'),
            cell(''),
            cell(approved ? 'Electronically generated' : ''),
            cell(
              claim.status == ExpenseClaimStatus.paid
                  ? 'Electronically generated'
                  : '',
            ),
          ],
        ),
      ],
    );
  }

  pw.Widget _stamp(String label, PdfColor color) => pw.Container(
    width: 108,
    height: 108,
    alignment: pw.Alignment.center,
    decoration: pw.BoxDecoration(
      shape: pw.BoxShape.circle,
      border: pw.Border.all(color: color, width: 3),
    ),
    child: pw.Container(
      width: 90,
      height: 90,
      alignment: pw.Alignment.center,
      decoration: pw.BoxDecoration(
        shape: pw.BoxShape.circle,
        border: pw.Border.all(color: color, width: 1.2),
      ),
      child: pw.Text(
        label,
        textAlign: pw.TextAlign.center,
        style: pw.TextStyle(
          color: color,
          fontSize: label.length > 8 ? 11 : 14,
          fontWeight: pw.FontWeight.bold,
          letterSpacing: 1,
        ),
      ),
    ),
  );

  String _balance(ExpenseClaim claim) {
    final difference = claim.advanceApplied - claim.amount;
    if (difference.abs() < 0.005) return '0.00';
    final kind = difference > 0 ? 'Receivable' : 'Payable';
    return '$kind ${_money(difference.abs())}';
  }

  String _money(double value) => value.toStringAsFixed(2);

  String _date(DateTime value) =>
      '${value.day.toString().padLeft(2, '0')}-'
      '${value.month.toString().padLeft(2, '0')}-${value.year}';
}

class _MoneyRow {
  const _MoneyRow({
    required this.date,
    required this.description,
    required this.amount,
    required this.remarks,
  });

  final String date;
  final String description;
  final String amount;
  final String remarks;
}
