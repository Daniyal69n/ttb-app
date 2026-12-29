import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/network/api_client.dart';
import '../services/api_store_service.dart';

class MyIssuedItemsScreen extends StatefulWidget {
  const MyIssuedItemsScreen({super.key, this.storeService = const ApiStoreService()});

  final ApiStoreService storeService;

  @override
  State<MyIssuedItemsScreen> createState() => _MyIssuedItemsScreenState();
}

class _MyIssuedItemsScreenState extends State<MyIssuedItemsScreen> {
  List<StoreItemIssue> _issues = const [];
  bool _loading = true;
  String? _error;
  int _visibleCount = 5;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final issues = await widget.storeService.fetchMyIssues();
      if (!mounted) return;
      setState(() {
        _issues = issues;
        _loading = false;
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.message;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.black,
      appBar: AppBar(
        title: const Text('My issued items'),
        backgroundColor: AppColors.darkSurface,
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16),
                children: [
                  const Text(
                    'Items issued to you',
                    style: TextStyle(
                      color: AppColors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Returnable, permanent, and consumable items issued to your account.',
                    style: TextStyle(
                      color: AppColors.white.withValues(alpha: 0.68),
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (_error != null)
                    Text(_error!, style: const TextStyle(color: Color(0xFFFF8D8D))),
                  if (_issues.isEmpty && _error == null)
                    const Text(
                      'No items have been issued to you.',
                      style: TextStyle(color: AppColors.white),
                    )
                  else ...[
                    for (final issue in _issues.take(_visibleCount))
                      Card(
                        color: AppColors.darkSurface,
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                issue.itemName,
                                style: const TextStyle(
                                  color: AppColors.white,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                '${issue.disposition}  •  Quantity ${issue.quantity}  •  ${issue.outcomeLabel}',
                                style: const TextStyle(color: AppColors.white),
                              ),
                              if (issue.disposition != 'Permanent')
                                Text(
                                  issue.outstanding > 0
                                      ? 'Still with you: ${issue.outstanding}'
                                      : issue.outcomeLabel,
                                  style: const TextStyle(color: AppColors.white),
                                )
                              else
                                const Text(
                                  'Issued to you',
                                  style: TextStyle(color: AppColors.white),
                                ),
                              if (issue.countSummary.isNotEmpty)
                                Text(
                                  issue.countSummary,
                                  style: const TextStyle(color: AppColors.white),
                                ),
                              if (issue.issuedAt != null)
                                Text(
                                  'Issued ${formatStoreDateTime(issue.issuedAt)}',
                                  style: TextStyle(
                                    color: AppColors.white.withValues(alpha: 0.7),
                                  ),
                                ),
                              if (issue.purpose.isNotEmpty)
                                Text(
                                  issue.purpose,
                                  style: TextStyle(
                                    color: AppColors.white.withValues(alpha: 0.7),
                                  ),
                                ),
                              for (final row in issue.history)
                                Text(
                                  '${row.title}: ${row.quantity}'
                                  '${row.notes.isEmpty ? '' : ' · ${row.notes}'}'
                                  '${row.at == null ? '' : ' · ${formatStoreDateTime(row.at)}'}',
                                  style: TextStyle(
                                    color: AppColors.white.withValues(alpha: 0.7),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    if (_issues.length > _visibleCount)
                      TextButton(
                        onPressed: () =>
                            setState(() => _visibleCount = _issues.length),
                        child: const Text('Show more'),
                      ),
                  ],
                ],
              ),
            ),
    );
  }
}
