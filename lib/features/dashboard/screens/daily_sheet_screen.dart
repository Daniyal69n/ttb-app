import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../auth/models/auth_session.dart';
import '../models/daily_sheet.dart';
import '../services/daily_sheet_service.dart';
import '../widgets/zoomable_pdf_page.dart';

class DailySheetScreen extends StatefulWidget {
  const DailySheetScreen({
    super.key,
    required this.session,
    required this.service,
  });

  final AuthSession session;
  final DailySheetService service;

  @override
  State<DailySheetScreen> createState() => _DailySheetScreenState();
}

class _DailySheetScreenState extends State<DailySheetScreen>
    with WidgetsBindingObserver {
  late Stream<List<DailySheet>> _sheetsStream;
  String? _downloadingSheetId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _sheetsStream = _watchSheets();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _reload();
  }

  void _reload() {
    setState(() => _sheetsStream = _watchSheets());
  }

  @override
  void didUpdateWidget(covariant DailySheetScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.session.user.id != widget.session.user.id ||
        oldWidget.service != widget.service) {
      _sheetsStream = _watchSheets();
    }
  }

  Stream<List<DailySheet>> _watchSheets() => widget.service
      .watchPublishedForEmployee(employeeId: widget.session.user.id);

  Future<void> _download(DailySheet sheet) async {
    if (_downloadingSheetId != null) return;
    setState(() => _downloadingSheetId = sheet.id);
    try {
      final fileName = _downloadFileName(sheet);
      final uri = await widget.service.downloadPublishedSheet(
        sheet: sheet,
        fileName: fileName,
      );
      if (!mounted) return;
      setState(() => _downloadingSheetId = null);
      await _showDownloadedActions(fileName, uri);
    } on DailySheetFileException catch (error) {
      if (mounted) _showMessage('Download failed: ${error.message}');
    } finally {
      if (mounted) setState(() => _downloadingSheetId = null);
    }
  }

  Future<void> _preview(DailySheet sheet) async {
    try {
      final bytes = await widget.service.loadPublishedPdf(sheet);
      if (!mounted) return;
      await openZoomablePdf(
        context,
        title: sheet.title,
        bytes: Future.value(bytes),
      );
    } on DailySheetFileException catch (error) {
      if (mounted) _showMessage('Preview unavailable: ${error.message}');
    }
  }

  Future<void> _showDownloadedActions(String fileName, Uri uri) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('PDF downloaded'),
        content: Text(
          '$fileName\n\nSaved to Downloads/TTB OpsDesk. '
          'You can open or share the file now.',
        ),
        actions: [
          TextButton(
            onPressed: () async {
              Navigator.of(dialogContext).pop();
              await _performFileAction(
                () => widget.service.shareDownloadedSheet(uri),
                'Could not share the PDF',
              );
            },
            child: const Text('Share PDF'),
          ),
          FilledButton(
            onPressed: () async {
              Navigator.of(dialogContext).pop();
              await _performFileAction(
                () => widget.service.openDownloadedSheet(uri),
                'Could not open the PDF',
              );
            },
            child: const Text('Open PDF'),
          ),
        ],
      ),
    );
  }

  Future<void> _performFileAction(
    Future<void> Function() action,
    String failurePrefix,
  ) async {
    try {
      await action();
    } on DailySheetFileException catch (error) {
      if (mounted) _showMessage('$failurePrefix: ${error.message}');
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: () async => _reload(),
      child: SingleChildScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 28),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Daily Sheet',
                style: TextStyle(
                  color: AppColors.white,
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                'Published daily movement sheets',
                style: TextStyle(
                  color: AppColors.white.withValues(alpha: 0.6),
                  fontSize: 13,
                ),
              ),
              const SizedBox(height: 18),
              StreamBuilder<List<DailySheet>>(
                stream: _sheetsStream,
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return _MessageCard(
                      icon: Icons.error_outline_rounded,
                      message:
                          'Published sheets could not be loaded: '
                          '${snapshot.error}',
                    );
                  }
                  if (snapshot.connectionState == ConnectionState.waiting &&
                      !snapshot.hasData) {
                    return const _MessageCard(
                      icon: Icons.hourglass_top_rounded,
                      message: 'Loading published sheets…',
                      showProgress: true,
                    );
                  }
                  final sheets = snapshot.data ?? const <DailySheet>[];
                  if (sheets.isEmpty) {
                    return const _MessageCard(
                      icon: Icons.description_outlined,
                      message: 'There are no published daily sheets yet.',
                    );
                  }
                  return _DailySheetTable(
                    sheets: sheets,
                    downloadingSheetId: _downloadingSheetId,
                    onDownload: _download,
                    onPreview: _preview,
                  );
                },
              ),
            ],
          ),
        ),
      ),
    ),
    );
  }
}

class _DailySheetTable extends StatelessWidget {
  const _DailySheetTable({
    required this.sheets,
    required this.downloadingSheetId,
    required this.onDownload,
    required this.onPreview,
  });

  final List<DailySheet> sheets;
  final String? downloadingSheetId;
  final ValueChanged<DailySheet> onDownload;
  final ValueChanged<DailySheet> onPreview;

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: AppColors.darkSurface.withValues(alpha: 0.97),
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: AppColors.white.withValues(alpha: 0.09)),
    ),
    clipBehavior: Clip.antiAlias,
    child: Column(
      children: [
        Container(
          color: AppColors.deepPurple.withValues(alpha: 0.75),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          child: const Row(
            children: [
              SizedBox(
                width: 88,
                child: Text(
                  'Date',
                  style: TextStyle(
                    color: AppColors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Expanded(
                child: Text(
                  'Sheet Title',
                  style: TextStyle(
                    color: AppColors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              SizedBox(
                width: 58,
                child: Text(
                  'Download',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: AppColors.white,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
        for (var index = 0; index < sheets.length; index++) ...[
          if (index > 0)
            Divider(height: 1, color: AppColors.white.withValues(alpha: 0.08)),
          _DailySheetRow(
            sheet: sheets[index],
            isDownloading: downloadingSheetId == sheets[index].id,
            onDownload: () => onDownload(sheets[index]),
            onPreview: () => onPreview(sheets[index]),
          ),
        ],
      ],
    ),
  );
}

class _DailySheetRow extends StatelessWidget {
  const _DailySheetRow({
    required this.sheet,
    required this.isDownloading,
    required this.onDownload,
    required this.onPreview,
  });

  final DailySheet sheet;
  final bool isDownloading;
  final VoidCallback onDownload;
  final VoidCallback onPreview;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        SizedBox(
          width: 88,
          child: Text(
            _shortDate(sheet.date),
            style: const TextStyle(
              color: AppColors.white,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              InkWell(
                onTap: onPreview,
                child: Text(
                  sheet.title,
                  style: const TextStyle(
                    color: AppColors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    height: 1.3,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              const _PublishedBadge(),
            ],
          ),
        ),
        SizedBox(
          width: 58,
          child: isDownloading
              ? const Center(
                  child: SizedBox(
                    width: 21,
                    height: 21,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppColors.primaryPurple,
                    ),
                  ),
                )
              : IconButton(
                  key: ValueKey('download-${sheet.id}'),
                  tooltip: 'Download PDF',
                  onPressed: onDownload,
                  icon: const Icon(
                    Icons.picture_as_pdf_outlined,
                    color: AppColors.primaryPurple,
                    size: 23,
                  ),
                ),
        ),
      ],
    ),
  );
}

class _PublishedBadge extends StatelessWidget {
  const _PublishedBadge();

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: const Color(0xFF31C982).withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(20),
    ),
    child: const Text(
      'Published',
      style: TextStyle(
        color: Color(0xFF72D9A5),
        fontSize: 9,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}

class _MessageCard extends StatelessWidget {
  const _MessageCard({
    required this.icon,
    required this.message,
    this.showProgress = false,
  });

  final IconData icon;
  final String message;
  final bool showProgress;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      color: AppColors.darkSurface.withValues(alpha: 0.94),
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: AppColors.white.withValues(alpha: 0.08)),
    ),
    child: Column(
      children: [
        if (showProgress)
          const CircularProgressIndicator(
            color: AppColors.primaryPurple,
            strokeWidth: 2.5,
          )
        else
          Icon(icon, size: 28, color: AppColors.primaryPurple),
        const SizedBox(height: 12),
        Text(
          message,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: AppColors.white.withValues(alpha: 0.7),
            fontSize: 13,
            height: 1.4,
          ),
        ),
      ],
    ),
  );
}

String _downloadFileName(DailySheet sheet) {
  final safeTitle = sheet.title
      .replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '-')
      .replaceAll(RegExp(r'-+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
  return '$safeTitle.pdf';
}

String _shortDate(DateTime date) {
  const months = [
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
  ];
  return '${date.day.toString().padLeft(2, '0')}-'
      '${months[date.month - 1]}-${date.year}';
}
