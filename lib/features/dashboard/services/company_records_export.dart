import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';

import '../../../core/network/api_client.dart';

Future<void> downloadCompanyRecords(BuildContext context) async {
  try {
    final bytes = await ApiClient.instance.getBytes('/exports/records');
    final saved = await FilePicker.saveFile(
      dialogTitle: 'Save company records',
      fileName: 'ttb-opsdesk-records.xlsx',
      bytes: Uint8List.fromList(bytes),
    );
    if (saved == null || !context.mounted) return;
    final opened = await OpenFilex.open(saved);
    if (!context.mounted) return;
    if (opened.type != ResultType.done) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Saved as ttb-opsdesk-records.xlsx. Open it with Google Sheets or Excel.',
          ),
        ),
      );
    }
  } on ApiException catch (error) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.message)),
      );
    }
  }
}
