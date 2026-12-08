import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

import '../../../core/constants/app_colors.dart';

Future<void> openZoomablePdf(
  BuildContext context, {
  required String title,
  required Future<Uint8List> bytes,
}) {
  return Navigator.of(context).push(
    MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => ZoomablePdfPage(title: title, bytes: bytes),
    ),
  );
}

class ZoomablePdfPage extends StatelessWidget {
  const ZoomablePdfPage({
    super.key,
    required this.title,
    required this.bytes,
  });

  final String title;
  final Future<Uint8List> bytes;

  Future<List<Uint8List>> _render() async {
    final data = await bytes;
    final pages = <Uint8List>[];
    await for (final page in Printing.raster(data, dpi: 140)) {
      pages.add(await page.toPng());
    }
    return pages;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF2B2B2B),
      appBar: AppBar(
        backgroundColor: AppColors.darkSurface,
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      body: SafeArea(
        child: FutureBuilder<List<Uint8List>>(
          future: _render(),
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return const Center(
                child: Text(
                  'This sheet could not be opened.',
                  style: TextStyle(color: AppColors.white),
                ),
              );
            }
            final pages = snapshot.data;
            if (pages == null) {
              return const Center(child: CircularProgressIndicator());
            }
            final pageWidth = MediaQuery.sizeOf(context).width - 24;
            return InteractiveViewer(
              minScale: 1,
              maxScale: 5,
              constrained: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 28),
                child: Column(
                  children: [
                    for (final page in pages)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Image.memory(
                          page,
                          width: pageWidth,
                          fit: BoxFit.contain,
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
