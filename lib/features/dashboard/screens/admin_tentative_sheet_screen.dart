import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/widgets/profile_avatar.dart';
import '../../../core/network/api_client.dart';
import '../../../core/utils/dispose_after_frame.dart';
import '../../../core/routes/app_routes.dart';
import '../../auth/models/auth_session.dart';
import '../models/tentative_sheet.dart';
import '../services/tentative_sheet_pdf_generator.dart';
import '../widgets/zoomable_pdf_page.dart';
import '../services/tentative_sheet_service.dart';
import '../widgets/notification_popup_host.dart';
import '../widgets/extra_duties_card.dart';
import '../widgets/open_session_location_keeper.dart';

class AdminDashboardScreen extends StatelessWidget {
  const AdminDashboardScreen({
    super.key,
    required this.session,
    this.sheetService = const UnconfiguredTentativeSheetService(),
  });

  final AuthSession session;
  final TentativeSheetService sheetService;

  @override
  Widget build(BuildContext context) => OpenSessionLocationKeeper(
    child: NotificationPopupHost(
      child: Scaffold(
        backgroundColor: AppColors.black,
        appBar: AppBar(
          title: const Text('Admin Dashboard'),
          backgroundColor: AppColors.darkSurface,
          actions: [
            NotificationBellButton(
              onPressed: () => Navigator.of(
                context,
              ).pushNamed(AppRoutes.notifications, arguments: session),
            ),
            IconButton(
              tooltip: 'My attendance',
              onPressed: () => Navigator.of(
                context,
              ).pushNamed(AppRoutes.staffAttendance, arguments: session),
              icon: const Icon(Icons.fingerprint_rounded),
            ),
            IconButton(
              tooltip: 'Sign out',
              onPressed: () => Navigator.of(
                context,
              ).pushNamedAndRemoveUntil('/login', (_) => false),
              icon: const Icon(Icons.logout_rounded),
            ),
          ],
        ),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(18),
            children: [
              Row(
                children: [
                  ProfileAvatar(photoUrl: session.user.profile.photoUrl),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      'Welcome, ${session.user.displayName ?? 'Administrator'}',
                      style: const TextStyle(
                        color: AppColors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'Manage and publish company movement sheets.',
                style: TextStyle(
                  color: AppColors.white.withValues(alpha: 0.62),
                ),
              ),
              const SizedBox(height: 20),
              ExtraDutiesCard(session: session),
              Card(
                color: AppColors.darkSurface,
                child: ListTile(
                  leading: const CircleAvatar(
                    backgroundColor: Color(0x33923FC1),
                    child: Icon(
                      Icons.fingerprint_rounded,
                      color: AppColors.primaryPurple,
                    ),
                  ),
                  title: const Text('My Attendance'),
                  subtitle: const Text(
                    'GPS check-in/out, monthly calendar, and history',
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => Navigator.of(
                    context,
                  ).pushNamed(AppRoutes.staffAttendance, arguments: session),
                ),
              ),
              const SizedBox(height: 12),
              Card(
                color: AppColors.darkSurface,
                child: ListTile(
                  leading: const CircleAvatar(
                    backgroundColor: Color(0x33923FC1),
                    child: Icon(
                      Icons.beach_access_outlined,
                      color: AppColors.primaryPurple,
                    ),
                  ),
                  title: const Text('My Leave'),
                  subtitle: const Text('Apply for leave and review decisions'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => Navigator.of(
                    context,
                  ).pushNamed(AppRoutes.leaveManagement, arguments: session),
                ),
              ),
              const SizedBox(height: 12),
              Card(
                color: AppColors.darkSurface,
                child: ListTile(
                  leading: const CircleAvatar(
                    backgroundColor: Color(0x33923FC1),
                    child: Icon(
                      Icons.table_view_rounded,
                      color: AppColors.primaryPurple,
                    ),
                  ),
                  title: const Text('Tentative Sheet Management'),
                  subtitle: const Text(
                    'Create, preview, and manage movement sheets',
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => TentativeSheetManagementScreen(
                        session: session,
                        service: sheetService,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Card(
                color: AppColors.darkSurface,
                child: ListTile(
                  leading: const CircleAvatar(
                    backgroundColor: Color(0x33923FC1),
                    child: Icon(
                      Icons.assignment_outlined,
                      color: AppColors.primaryPurple,
                    ),
                  ),
                  title: const Text('Daily Work Reports'),
                  subtitle: const Text('Submit and track your field work'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => Navigator.of(
                    context,
                  ).pushNamed(AppRoutes.dailyWorkReports, arguments: session),
                ),
              ),
              if (sheetService is UnconfiguredTentativeSheetService) ...[
                const SizedBox(height: 12),
                const _BackendNotice(),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}

class TentativeSheetManagementScreen extends StatelessWidget {
  const TentativeSheetManagementScreen({
    super.key,
    required this.session,
    required this.service,
  });

  final AuthSession session;
  final TentativeSheetService service;

  Future<void> _openSheet(
    BuildContext context,
    TentativeSheetDocument sheet,
  ) async {
    if (sheet.status == TentativeSheetStatus.draft) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => TentativeSheetEditorScreen(
            session: session,
            service: service,
            initialDocument: sheet,
          ),
        ),
      );
      return;
    }
    await openZoomablePdf(
      context,
      title: sheet.title,
      bytes: const TentativeSheetPdfGenerator().generate(sheet),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (session.user.role != UserRole.administrator &&
        session.user.role != UserRole.ceoSuperAdmin &&
        !session.user.authorities.contains('tentativeSheet')) {
      return const Scaffold(
        body: Center(child: Text('Tentative sheet access is required.')),
      );
    }
    return Scaffold(
      backgroundColor: AppColors.black,
      appBar: AppBar(
        title: const Text('Tentative Sheet Management'),
        backgroundColor: AppColors.darkSurface,
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: AppColors.primaryPurple,
        foregroundColor: AppColors.white,
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) =>
                TentativeSheetEditorScreen(session: session, service: service),
          ),
        ),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Create New'),
      ),
      body: StreamBuilder<List<TentativeSheetDocument>>(
        stream: service.watchForAdmin(),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return ListView(
              padding: const EdgeInsets.all(18),
              children: [
                _BackendNotice(message: snapshot.error.toString()),
                const SizedBox(height: 18),
                const _SheetsSection(
                  title: 'Draft Sheets',
                  sheets: [],
                  status: TentativeSheetStatus.draft,
                  onOpen: null,
                ),
                const _SheetsSection(
                  title: 'Published Sheets',
                  sheets: [],
                  status: TentativeSheetStatus.published,
                  onOpen: null,
                ),
              ],
            );
          }
          if (snapshot.connectionState == ConnectionState.waiting &&
              !snapshot.hasData) {
            return const Center(
              child: CircularProgressIndicator(color: AppColors.primaryPurple),
            );
          }
          final sheets = snapshot.data ?? const <TentativeSheetDocument>[];
          return ListView(
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 92),
            children: [
              _SheetsSection(
                title: 'Draft Sheets',
                sheets: sheets,
                status: TentativeSheetStatus.draft,
                onOpen: (sheet) => _openSheet(context, sheet),
              ),
              const SizedBox(height: 18),
              _SheetsSection(
                title: 'Published Sheets',
                sheets: sheets,
                status: TentativeSheetStatus.published,
                onOpen: (sheet) => _openSheet(context, sheet),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _SheetsSection extends StatelessWidget {
  const _SheetsSection({
    required this.title,
    required this.sheets,
    required this.status,
    required this.onOpen,
  });

  final String title;
  final List<TentativeSheetDocument> sheets;
  final TentativeSheetStatus status;
  final ValueChanged<TentativeSheetDocument>? onOpen;

  @override
  Widget build(BuildContext context) {
    final filtered = sheets.where((sheet) => sheet.status == status).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            color: AppColors.white,
            fontSize: 17,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 9),
        if (filtered.isEmpty)
          Text(
            'No ${status.name} sheets available.',
            style: TextStyle(color: AppColors.white.withValues(alpha: 0.58)),
          )
        else
          for (final sheet in filtered)
            Card(
              color: AppColors.darkSurface,
              child: ListTile(
                title: Text(sheet.title),
                subtitle: Text(
                  '${_sheetDate(sheet.date)} · Prepared by ${sheet.preparedBy} · '
                  'Revision ${sheet.revision}',
                ),
                trailing: Text(status.name.toUpperCase()),
                onTap: onOpen == null ? null : () => onOpen!(sheet),
              ),
            ),
      ],
    );
  }
}

class TentativeSheetEditorScreen extends StatefulWidget {
  const TentativeSheetEditorScreen({
    super.key,
    required this.session,
    required this.service,
    this.initialDocument,
  });

  final AuthSession session;
  final TentativeSheetService service;
  final TentativeSheetDocument? initialDocument;

  @override
  State<TentativeSheetEditorScreen> createState() =>
      _TentativeSheetEditorScreenState();
}

class _TentativeSheetEditorScreenState
    extends State<TentativeSheetEditorScreen> {
  late final TentativeSheetDocument _base;
  late final TextEditingController _title;
  late final TextEditingController _cbre;
  late final TextEditingController _preparedBy;
  late DateTime _date;
  late List<TentativeSheetColumn> _columns;
  late List<_EditableSection> _sections;
  bool _busy = false;
  bool _isDirty = false;
  bool _allowPop = false;
  bool _closePromptOpen = false;
  String? _error;
  final _generator = const TentativeSheetPdfGenerator();

  @override
  void initState() {
    super.initState();
    _base =
        widget.initialDocument ??
        createTentativeSheetDraft(adminId: widget.session.user.id);
    _title = TextEditingController(text: _base.title);
    _cbre = TextEditingController(text: _base.cbre);
    _preparedBy = TextEditingController(
      text: _base.preparedBy.isEmpty
          ? widget.session.user.displayName ?? ''
          : _base.preparedBy,
    );
    _date = _base.date;
    _columns = [..._base.columns];
    _sections = [
      for (final section in _base.sections)
        _EditableSection(
          id: section.id,
          title: section.title,
          isSaved: widget.initialDocument != null,
          rows: [
            for (final row in section.rows)
              _EditableRow(
                id: row.id,
                columns: _columns,
                values: row.values,
                isSaved: true,
              ),
          ],
        ),
    ];
  }

  @override
  void dispose() {
    _title.dispose();
    _cbre.dispose();
    _preparedBy.dispose();
    for (final section in _sections) {
      section.dispose();
    }
    super.dispose();
  }

  void _markDirty() {
    _isDirty = true;
    _error = null;
    setState(() {});
  }

  Future<void> _requestClose() async {
    if (_closePromptOpen || _busy) return;
    _closePromptOpen = true;
    var discard = !_isDirty;
    if (_isDirty) {
      discard =
          await showDialog<bool>(
            context: context,
            builder: (dialogContext) => AlertDialog(
              title: const Text('Discard Changes?'),
              content: const Text(
                'You have unsaved changes. Discard them and leave this editor?',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(false),
                  child: const Text('Continue Editing'),
                ),
                FilledButton(
                  onPressed: () => Navigator.of(dialogContext).pop(true),
                  child: const Text('Discard Changes'),
                ),
              ],
            ),
          ) ??
          false;
    }
    _closePromptOpen = false;
    if (!discard || !mounted) return;
    setState(() => _allowPop = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _allowPop) Navigator.of(context).pop();
    });
  }

  void _disposeAfterFrame(VoidCallback dispose) {
    WidgetsBinding.instance.addPostFrameCallback((_) => dispose());
  }

  bool _rowIsValid(_EditableRow row) {
    final requiredColumns = _columns.where((column) => column.isRequired);
    return requiredColumns.every(
      (column) => row.values[column.id]?.text.trim().isNotEmpty ?? false,
    );
  }

  void _saveRow(_EditableSection section, _EditableRow row) {
    if (row.isSaved && !row.isEditing) return;
    if (!_rowIsValid(row)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Complete all original report fields before saving.'),
        ),
      );
      return;
    }
    setState(() {
      row
        ..isSaved = true
        ..isEditing = false;
      section.isSaved = false;
      _isDirty = true;
    });
  }

  void _saveSection(_EditableSection section) {
    final invalid = section.rows.indexWhere((row) => !_rowIsValid(row));
    if (invalid != -1) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Complete all required fields in Row ${invalid + 1} before saving this section.',
          ),
        ),
      );
      return;
    }
    setState(() {
      for (final row in section.rows) {
        row
          ..isSaved = true
          ..isEditing = false;
      }
      section.isSaved = true;
      _isDirty = true;
    });
  }

  void _rowChanged(_EditableSection section, _EditableRow row) {
    setState(() {
      row
        ..isSaved = false
        ..isEditing = true;
      section.isSaved = false;
      _isDirty = true;
      _error = null;
    });
  }

  TentativeSheetDocument _document() => TentativeSheetDocument(
    id: _base.id,
    date: _date,
    title: _title.text.trim(),
    cbre: _cbre.text.trim(),
    preparedBy: _preparedBy.text.trim(),
    columns: List.unmodifiable(_columns),
    sections: [
      for (final section in _sections)
        TentativeSheetSection(
          id: section.id,
          title: section.title.text.trim(),
          rows: [
            for (final row in section.rows)
              TentativeSheetRow(
                id: row.id,
                values: {
                  for (final column in _columns)
                    column.id: row.values[column.id]?.text.trim() ?? '',
                },
              ),
          ],
        ),
    ],
    status: _base.status,
    createdAt: _base.createdAt,
    updatedAt: DateTime.now(),
    publishedAt: _base.publishedAt,
    createdByAdminId: _base.createdByAdminId,
    revision: _base.revision,
    pdfUrl: _base.pdfUrl,
  );

  Future<void> _preview() async {
    final document = _document();
    await openZoomablePdf(
      context,
      title: document.title,
      bytes: _generator.generate(document),
    );
  }

  Future<void> _save({required bool publish}) async {
    if (_title.text.trim().isEmpty ||
        _cbre.text.trim().isEmpty ||
        _preparedBy.text.trim().isEmpty) {
      setState(
        () => _error = 'Enter a report title, CBRE value, and Prepared By.',
      );
      return;
    }
    final invalid = [
      for (final section in _sections)
        for (var index = 0; index < section.rows.length; index++)
          if (!_rowIsValid(section.rows[index]))
            '${section.title.text}: Row ${index + 1}',
    ];
    if (invalid.isNotEmpty) {
      setState(() {
        _error =
            'Complete all required row fields before saving: ${invalid.first}.';
      });
      return;
    }
    if (publish) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Publish this sheet?'),
          content: const Text(
            'Publishing makes this revision visible to employees through the '
            'shared sheet service.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Review'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Confirm Publish'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final document = _document();
      final bytes = await _generator.generate(document);
      final saved = publish
          ? await widget.service.publish(document: document, pdfBytes: bytes)
          : await widget.service.saveDraft(document: document, pdfBytes: bytes);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            publish
                ? 'Published ${saved.title}.'
                : 'Draft saved: ${saved.title}.',
          ),
        ),
      );
      _isDirty = false;
      setState(() => _allowPop = true);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _allowPop) Navigator.of(context).pop();
      });
    } on TentativeSheetServiceUnavailableException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _selectDate() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final picked = await showDatePicker(
      context: context,
      initialDate: today,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
      currentDate: today,
    );
    if (picked != null && mounted) {
      setState(() {
        _date = picked;
        _isDirty = true;
      });
    }
  }

  Future<void> _addColumn() async {
    final title = await _textDialog('Add custom column');
    if (!mounted || title == null || title.trim().isEmpty) return;
    final column = TentativeSheetColumn(
      id: 'custom-${DateTime.now().microsecondsSinceEpoch}',
      title: title.trim(),
    );
    setState(() {
      _columns.add(column);
      for (final section in _sections) {
        for (final row in section.rows) {
          row.values[column.id] = TextEditingController();
        }
      }
      _isDirty = true;
    });
  }

  Future<void> _manageColumn(TentativeSheetColumn column) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: AppColors.darkSurface,
      builder: (context) => SafeArea(
        child: Wrap(
          children: [
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: Text('Rename ${column.title}'),
              onTap: () => Navigator.pop(context, 'rename'),
            ),
            ListTile(
              leading: const Icon(
                Icons.delete_outline,
                color: Colors.redAccent,
              ),
              title: const Text('Delete column'),
              onTap: () => Navigator.pop(context, 'delete'),
            ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    if (action == 'rename') {
      final title = await _textDialog('Rename column', initial: column.title);
      if (mounted && title != null && title.trim().isNotEmpty) {
        setState(() {
          _columns = _columns
              .map(
                (item) => item.id == column.id
                    ? item.copyWith(title: title.trim())
                    : item,
              )
              .toList();
          _isDirty = true;
        });
      }
    } else if (action == 'delete') {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Delete column?'),
          content: Text(
            column.isRequired
                ? 'This is one of the original report columns. Confirm to '
                      'remove it intentionally.'
                : 'Values in "${column.title}" will be removed.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Keep'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Delete'),
            ),
          ],
        ),
      );
      if (confirmed == true && mounted) {
        setState(() {
          _columns.removeWhere((item) => item.id == column.id);
          for (final section in _sections) {
            for (final row in section.rows) {
              final controller = row.values.remove(column.id);
              if (controller != null) {
                _disposeAfterFrame(controller.dispose);
              }
            }
          }
          _isDirty = true;
        });
      }
    }
  }

  Future<String?> _textDialog(String title, {String initial = ''}) async {
    final controller = TextEditingController(text: initial);
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: TextField(controller: controller, autofocus: true),
        actions: [
          TextButton(
            onPressed: () => closeDialog(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => closeDialog(context, controller.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    _disposeAfterFrame(controller.dispose);
    return result;
  }

  void _addSection() {
    final id = 'section-${DateTime.now().microsecondsSinceEpoch}';
    setState(() {
      _sections.add(_EditableSection(id: id, title: 'New Section'));
      _isDirty = true;
    });
  }

  Future<void> _renameSection(_EditableSection section) async {
    final title = await _textDialog(
      'Rename section',
      initial: section.title.text,
    );
    if (mounted && title != null && title.trim().isNotEmpty) {
      section.title.text = title.trim();
      setState(() {
        section.isSaved = false;
        _isDirty = true;
      });
    }
  }

  Future<void> _deleteSection(_EditableSection section) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete section?'),
        content: Text('Delete "${section.title.text}" and its rows?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      setState(() {
        _sections.remove(section);
        _isDirty = true;
      });
      _disposeAfterFrame(section.dispose);
    }
  }

  Future<void> _deleteRow(_EditableSection section, _EditableRow row) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete row?'),
        content: const Text('This row will be removed from the current sheet.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Keep'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      section.rows.remove(row);
      section.isSaved = false;
      _isDirty = true;
    });
    _disposeAfterFrame(row.dispose);
  }

  void _moveRow(
    _EditableSection from,
    _EditableRow row,
    String targetSectionId,
  ) {
    if (from.id == targetSectionId) return;
    final target = _sections.firstWhere(
      (section) => section.id == targetSectionId,
    );
    setState(() {
      from.rows.remove(row);
      target.rows.add(row);
      from.isSaved = false;
      target.isSaved = false;
      _isDirty = true;
    });
  }

  @override
  Widget build(BuildContext context) => PopScope<Object?>(
    canPop: _allowPop,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _requestClose();
    },
    child: Scaffold(
      backgroundColor: AppColors.black,
      appBar: AppBar(
        title: const Text('Tentative Daily Movement Report'),
        backgroundColor: AppColors.darkSurface,
        actions: [
          IconButton(
            tooltip: 'Cancel',
            onPressed: _requestClose,
            icon: const Icon(Icons.close_rounded),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          _field(_title, 'Report Title'),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _selectDate,
            icon: const Icon(Icons.calendar_month_rounded),
            label: Text('Report Date · ${_sheetDate(_date)}'),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(child: _field(_cbre, 'CBRE / Header value')),
              const SizedBox(width: 10),
              Expanded(child: _field(_preparedBy, 'Prepared By')),
            ],
          ),
          const SizedBox(height: 16),
          const Text(
            'Report columns · tap to rename or delete',
            style: TextStyle(
              color: AppColors.white,
              fontWeight: FontWeight.w700,
            ),
          ),
          Wrap(
            spacing: 6,
            children: [
              for (final column in _columns)
                ActionChip(
                  label: Text(column.title),
                  onPressed: () => _manageColumn(column),
                ),
              ActionChip(
                avatar: const Icon(Icons.add, size: 17),
                label: const Text('Add Column'),
                onPressed: _addColumn,
              ),
            ],
          ),
          const SizedBox(height: 12),
          for (final section in _sections)
            _SectionEditorCard(
              section: section,
              columns: _columns,
              sections: _sections,
              onChanged: (row) => _rowChanged(section, row),
              onSaveRow: (row) => _saveRow(section, row),
              onSaveSection: () => _saveSection(section),
              onAddRow: () => setState(() {
                section.rows.add(_EditableRow(columns: _columns));
                section.isSaved = false;
                _isDirty = true;
              }),
              onRename: () => _renameSection(section),
              onDelete: () => _deleteSection(section),
              onDeleteRow: (row) => _deleteRow(section, row),
              onDuplicateRow: (index) => setState(() {
                section.rows.insert(
                  index + 1,
                  section.rows[index].duplicate(_columns),
                );
                section.isSaved = false;
                _isDirty = true;
              }),
              onReorderRow: (oldIndex, newIndex) => setState(() {
                final row = section.rows.removeAt(oldIndex);
                section.rows.insert(newIndex, row);
                section.isSaved = false;
                _isDirty = true;
              }),
              onMoveRow: (row, target) => _moveRow(section, row, target),
            ),
          OutlinedButton.icon(
            onPressed: _addSection,
            icon: const Icon(Icons.add_rounded),
            label: const Text('Add Section'),
          ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(_error!, style: const TextStyle(color: Color(0xFFFF8D8D))),
          ],
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: _busy ? null : _preview,
            icon: const Icon(Icons.picture_as_pdf_outlined),
            label: const Text('Preview PDF'),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: _busy ? null : () => _save(publish: false),
                  child: const Text('Save Draft'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  onPressed: _busy ? null : () => _save(publish: true),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.primaryPurple,
                  ),
                  child: _busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Publish Sheet'),
                ),
              ),
            ],
          ),
          if (widget.service is UnconfiguredTentativeSheetService) ...[
            const SizedBox(height: 10),
            const _BackendNotice(),
          ],
        ],
      ),
    ),
  );

  Widget _field(TextEditingController controller, String label) => TextField(
    controller: controller,
    decoration: InputDecoration(
      labelText: label,
      filled: true,
      fillColor: AppColors.darkSurface,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
    ),
    onChanged: (_) => _markDirty(),
  );
}

class _SectionEditorCard extends StatelessWidget {
  const _SectionEditorCard({
    required this.section,
    required this.columns,
    required this.sections,
    required this.onChanged,
    required this.onSaveRow,
    required this.onSaveSection,
    required this.onAddRow,
    required this.onRename,
    required this.onDelete,
    required this.onDeleteRow,
    required this.onDuplicateRow,
    required this.onReorderRow,
    required this.onMoveRow,
  });

  final _EditableSection section;
  final List<TentativeSheetColumn> columns;
  final List<_EditableSection> sections;
  final ValueChanged<_EditableRow> onChanged;
  final ValueChanged<_EditableRow> onSaveRow;
  final VoidCallback onSaveSection;
  final VoidCallback onAddRow;
  final VoidCallback onRename;
  final VoidCallback onDelete;
  final ValueChanged<_EditableRow> onDeleteRow;
  final void Function(int index) onDuplicateRow;
  final void Function(int oldIndex, int newIndex) onReorderRow;
  final void Function(_EditableRow row, String targetSectionId) onMoveRow;

  @override
  Widget build(BuildContext context) => Card(
    color: AppColors.darkSurface,
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  section.title.text,
                  style: const TextStyle(
                    color: AppColors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Rename section',
                onPressed: onRename,
                icon: const Icon(Icons.edit_outlined, size: 18),
              ),
              IconButton(
                tooltip: 'Delete section',
                onPressed: onDelete,
                icon: const Icon(Icons.delete_outline, size: 18),
              ),
            ],
          ),
          for (var index = 0; index < section.rows.length; index++)
            _RowEditor(
              key: ValueKey(section.rows[index].id),
              index: index,
              row: section.rows[index],
              columns: columns,
              sections: sections,
              currentSectionId: section.id,
              onChanged: () => onChanged(section.rows[index]),
              onSave: () => onSaveRow(section.rows[index]),
              onDelete: () => onDeleteRow(section.rows[index]),
              onDuplicate: () => onDuplicateRow(index),
              onMoveUp: index == 0
                  ? null
                  : () => onReorderRow(index, index - 1),
              onMoveDown: index + 1 >= section.rows.length
                  ? null
                  : () => onReorderRow(index, index + 1),
              onMoveSection: (target) => onMoveRow(section.rows[index], target),
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                TextButton.icon(
                  onPressed: onAddRow,
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Add Row'),
                ),
                OutlinedButton.icon(
                  onPressed: onSaveSection,
                  icon: Icon(
                    section.isSaved
                        ? Icons.check_circle_outline_rounded
                        : Icons.save_outlined,
                  ),
                  label: Text(
                    section.isSaved ? 'Section Saved' : 'Save Section',
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class _RowEditor extends StatelessWidget {
  const _RowEditor({
    super.key,
    required this.index,
    required this.row,
    required this.columns,
    required this.sections,
    required this.currentSectionId,
    required this.onChanged,
    required this.onSave,
    required this.onDelete,
    required this.onDuplicate,
    required this.onMoveUp,
    required this.onMoveDown,
    required this.onMoveSection,
  });

  final int index;
  final _EditableRow row;
  final List<TentativeSheetColumn> columns;
  final List<_EditableSection> sections;
  final String currentSectionId;
  final VoidCallback onChanged;
  final VoidCallback onSave;
  final VoidCallback onDelete;
  final VoidCallback onDuplicate;
  final VoidCallback? onMoveUp;
  final VoidCallback? onMoveDown;
  final ValueChanged<String> onMoveSection;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 10),
    padding: const EdgeInsets.all(8),
    decoration: BoxDecoration(
      color: AppColors.black.withValues(alpha: 0.35),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Column(
      children: [
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Text(
                'Row ${index + 1}',
                style: const TextStyle(color: AppColors.white, fontSize: 12),
              ),
            ),
            TextButton.icon(
              onPressed: row.isSaved && !row.isEditing
                  ? () {
                      row.isEditing = true;
                      onChanged();
                    }
                  : onSave,
              icon: Icon(
                row.isSaved && !row.isEditing
                    ? Icons.edit_outlined
                    : Icons.check_circle_outline_rounded,
                color: row.isSaved && !row.isEditing
                    ? AppColors.white
                    : const Color(0xFF72D58A),
                size: 18,
              ),
              label: Text(
                row.isSaved && !row.isEditing ? 'Edit' : 'Save',
                style: const TextStyle(fontSize: 12),
              ),
            ),
            if (row.isSaved && !row.isEditing)
              const Text(
                'Saved',
                style: TextStyle(color: Color(0xFF72D58A), fontSize: 11),
              ),
            IconButton(
              tooltip: 'Move row up',
              onPressed: onMoveUp,
              icon: const Icon(Icons.arrow_upward, size: 16),
            ),
            IconButton(
              tooltip: 'Move row down',
              onPressed: onMoveDown,
              icon: const Icon(Icons.arrow_downward, size: 16),
            ),
            IconButton(
              tooltip: 'Duplicate row',
              onPressed: onDuplicate,
              icon: const Icon(Icons.copy_outlined, size: 16),
            ),
            IconButton(
              tooltip: 'Delete row',
              onPressed: onDelete,
              icon: const Icon(Icons.delete_outline, size: 16),
            ),
          ],
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final column in columns)
                SizedBox(
                  width: 145,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: TextField(
                      controller: row.values[column.id],
                      readOnly: row.isSaved && !row.isEditing,
                      decoration: InputDecoration(
                        labelText: column.title,
                        isDense: true,
                        border: const OutlineInputBorder(),
                      ),
                      onChanged: (_) => onChanged(),
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (sections.length > 1)
          DropdownButtonFormField<String>(
            initialValue: currentSectionId,
            decoration: const InputDecoration(
              labelText: 'Move row to section',
              isDense: true,
            ),
            items: [
              for (final section in sections)
                DropdownMenuItem(
                  value: section.id,
                  child: Text(section.title.text),
                ),
            ],
            onChanged: (target) {
              if (target != null) onMoveSection(target);
            },
          ),
      ],
    ),
  );
}

class _EditableSection {
  _EditableSection({
    required this.id,
    required String title,
    List<_EditableRow>? rows,
    this.isSaved = false,
  }) : title = TextEditingController(text: title),
       rows = rows ?? [];

  final String id;
  final TextEditingController title;
  final List<_EditableRow> rows;
  bool isSaved;

  void dispose() {
    title.dispose();
    for (final row in rows) {
      row.dispose();
    }
  }
}

class _EditableRow {
  _EditableRow({
    String? id,
    required List<TentativeSheetColumn> columns,
    Map<String, String> values = const {},
    this.isSaved = false,
  }) : id = id ?? 'row-${DateTime.now().microsecondsSinceEpoch}',
       isEditing = !isSaved,
       values = {
         for (final column in columns)
           column.id: TextEditingController(text: values[column.id] ?? ''),
       };

  final String id;
  final Map<String, TextEditingController> values;
  bool isSaved;
  bool isEditing;

  _EditableRow duplicate(List<TentativeSheetColumn> columns) => _EditableRow(
    columns: columns,
    values: {for (final entry in values.entries) entry.key: entry.value.text},
  );

  void dispose() {
    for (final controller in values.values) {
      controller.dispose();
    }
  }
}

class _BackendNotice extends StatelessWidget {
  const _BackendNotice({
    this.message =
        'Shared sheet storage is not configured. Preview is available, but '
        'drafts cannot be saved and sheets cannot be published to employees.',
  });

  final String message;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: const Color(0x22FFB454),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: const Color(0x66FFB454)),
    ),
    child: Text(
      message,
      style: const TextStyle(color: Color(0xFFFFD18B), fontSize: 12),
    ),
  );
}

String _sheetDate(DateTime date) =>
    '${date.day.toString().padLeft(2, '0')}-'
    '${const ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][date.month - 1]}-'
    '${date.year}';

String _fileStem(TentativeSheetDocument document) =>
    '${_sheetDate(document.date)}-${document.title.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '-')}';
