import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../../core/network/api_client.dart';

Future<void> downloadCompanyRecords(BuildContext context) async {
  try {
    final bytes = await ApiClient.instance.getBytes('/exports/records');
    final saved = await FilePicker.saveFile(
      dialogTitle: 'Save company records',
      fileName: 'ttb-opsdesk-records.xls',
      bytes: Uint8List.fromList(bytes),
    );
    if (saved != null && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Company records saved. Open the file in Excel.')),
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
