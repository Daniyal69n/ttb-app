import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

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
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: Colors.black,
        surfaceTintColor: Colors.white,
        title: Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: Colors.black, fontSize: 16),
        ),
      ),
      body: SafeArea(
        child: FutureBuilder<List<Uint8List>>(
          future: _render(),
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return const Center(
                child: Text(
                  'This sheet could not be opened.',
                  style: TextStyle(color: Colors.black),
                ),
              );
            }
            final pages = snapshot.data;
            if (pages == null) {
              return const Center(child: CircularProgressIndicator());
            }
            return LayoutBuilder(
              builder: (context, constraints) {
                return InteractiveViewer(
                  minScale: 1,
                  maxScale: 5,
                  child: SizedBox(
                    width: constraints.maxWidth,
                    height: constraints.maxHeight,
                    child: ColoredBox(
                      color: Colors.white,
                      child: Column(
                        children: [
                          for (final page in pages)
                            Expanded(
                              child: Image.memory(
                                page,
                                fit: BoxFit.contain,
                                width: constraints.maxWidth,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}
