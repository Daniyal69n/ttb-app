import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';

import '../../../core/network/api_client.dart';
import 'local_file_bytes.dart';

const _xlsxType = 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';

Future<void> downloadCompanyRecords(BuildContext context) async {
  try {
    final bytes = await ApiClient.instance.getBytes('/exports/records');
    final saved = await FilePicker.saveFile(
      dialogTitle: 'Save company records',
      fileName: 'ttb-opsdesk-records.xlsx',
      mimeType: _xlsxType,
      bytes: Uint8List.fromList(bytes),
    );
    if (saved == null || !context.mounted) return;
    final path = saved.isScheme('file')
        ? saved.toFilePath()
        : kIsWeb
        ? null
        : await copyBytesForOpening('ttb-opsdesk-records.xlsx', bytes);
    if (path == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Saved as ttb-opsdesk-records.xlsx. Open it with Google Sheets or Excel.',
          ),
        ),
      );
      return;
    }
    final opened = await OpenFilex.open(path, type: _xlsxType);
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
