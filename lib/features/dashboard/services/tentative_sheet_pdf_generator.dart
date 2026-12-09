import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/tentative_sheet.dart';

class TentativeSheetPdfGenerator {
  const TentativeSheetPdfGenerator();

  Future<Uint8List> generate(TentativeSheetDocument sheet) async {
    final pdf = pw.Document();
    final purple = PdfColor.fromInt(0xFF923FC1);
    final magenta = PdfColor.fromInt(0xFFC21872);
    final black = PdfColors.black;
    final widths = <int, pw.TableColumnWidth>{
      for (var index = 0; index < sheet.columns.length; index++)
        index: pw.FlexColumnWidth(_columnWeight(sheet.columns[index].id)),
    };

    pdf.addPage(
      pw.MultiPage(
        pageTheme: pw.PageTheme(
          pageFormat: PdfPageFormat.a4.landscape,
          margin: const pw.EdgeInsets.fromLTRB(28, 22, 28, 24),
          buildBackground: (context) => pw.FullPage(
            ignoreMargins: true,
            child: pw.Container(color: PdfColors.white),
          ),
        ),
        header: (context) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            pw.Container(
              padding: const pw.EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 8,
              ),
              color: magenta,
              child: pw.Text(
                sheet.title,
                textAlign: pw.TextAlign.center,
                style: pw.TextStyle(
                  color: PdfColors.white,
                  fontSize: 17,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
            ),
            pw.Container(
              padding: const pw.EdgeInsets.symmetric(
                horizontal: 8,
                vertical: 7,
              ),
              decoration: pw.BoxDecoration(
                border: pw.Border.all(color: black, width: 0.6),
              ),
              child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text('For: ${_date(sheet.date)}'),
                  pw.Text(sheet.cbre),
                  pw.Text('Prepared by: ${sheet.preparedBy}'),
                ],
              ),
            ),
            pw.Table(
              border: pw.TableBorder.all(color: black, width: 0.6),
              columnWidths: widths,
              children: [
                pw.TableRow(
                  decoration: pw.BoxDecoration(color: purple),
                  children: [
                    for (final column in sheet.columns)
                      pw.Padding(
                        padding: const pw.EdgeInsets.all(6),
                        child: pw.Text(
                          column.title,
                          textAlign: pw.TextAlign.center,
                          style: pw.TextStyle(
                            color: PdfColors.white,
                            fontSize: 9,
                            fontWeight: pw.FontWeight.bold,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ],
        ),
        build: (context) => [
          for (final section in sheet.sections) ...[
            pw.Table(
              columnWidths: const {0: pw.FlexColumnWidth()},
              border: pw.TableBorder(
                top: pw.BorderSide(color: black, width: 0.55),
                left: pw.BorderSide(color: black, width: 0.55),
                right: pw.BorderSide(color: black, width: 0.55),
              ),
              children: [
                pw.TableRow(
                  verticalAlignment: pw.TableCellVerticalAlignment.middle,
                  children: [
                    pw.Container(
                      height: 22,
                      alignment: pw.Alignment.center,
                      color: black,
                      child: pw.Text(
                        section.title,
                        textAlign: pw.TextAlign.center,
                        style: pw.TextStyle(
                          color: PdfColors.white,
                          fontSize: 9,
                          fontWeight: pw.FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
            pw.Table(
              border: pw.TableBorder.all(color: black, width: 0.55),
              columnWidths: widths,
              children: [
                for (final row in section.rows)
                  pw.TableRow(
                    children: [
                      for (final column in sheet.columns)
                        pw.Padding(
                          padding: const pw.EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 5,
                          ),
                          child: pw.Text(
                            row.values[column.id] ?? '',
                            style: const pw.TextStyle(fontSize: 8),
                          ),
                        ),
                    ],
                  ),
              ],
            ),
          ],
        ],
        footer: (context) => pw.Align(
          alignment: pw.Alignment.centerRight,
          child: pw.Text(
            'Page ${context.pageNumber} of ${context.pagesCount}',
            style: const pw.TextStyle(fontSize: 8),
          ),
        ),
      ),
    );
    return pdf.save();
  }

  double _columnWeight(String id) => switch (id) {
    'wo' => 1,
    'site' => 1.5,
    'job' => 2.2,
    'target' => 1.2,
    'worker' => 1.7,
    'client' => 1.5,
    _ => 1.4,
  };

  String _date(DateTime date) =>
      '${date.day.toString().padLeft(2, '0')}-'
      '${_month(date.month)}-${date.year}';

  String _month(int month) => const [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ][month - 1];
}
