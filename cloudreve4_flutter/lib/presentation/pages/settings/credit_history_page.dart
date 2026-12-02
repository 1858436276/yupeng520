import 'package:flutter/material.dart';
import '../../../data/models/user_setting_model.dart';
import '../../../services/user_setting_service.dart';
import '../../widgets/toast_helper.dart';
import '../../widgets/desktop_constrained.dart';

/// 积分变动历史页
class CreditHistoryPage extends StatefulWidget {
  final int currentCredit;

  const CreditHistoryPage({super.key, required this.currentCredit});

  @override
  State<CreditHistoryPage> createState() => _CreditHistoryPageState();
}

class _CreditHistoryPageState extends State<CreditHistoryPage> {
  final List<CreditChange> _changes = [];
  String? _nextToken;
  bool _isLoading = true;
  bool _isLoadingMore = false;
  bool get _hasMore => _nextToken != null && _nextToken!.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _loadChanges();
  }

  Future<void> _loadChanges() async {
    try {
      final result = await UserSettingService.instance.getCreditChanges(
        nextPageToken: _nextToken,
      );
      if (mounted) {
        setState(() {
          _changes.addAll(result.changes);
          _nextToken = result.nextToken;
          _isLoading = false;
          _isLoadingMore = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _isLoadingMore = false;
        });
        ToastHelper.failure('加载积分记录失败: $e');
      }
    }
  }

  Future<void> _loadMore() async {
    if (_isLoadingMore || !_hasMore) return;
    setState(() => _isLoadingMore = true);
    await _loadChanges();
  }

  Future<void> _refresh() async {
    setState(() {
      _changes.clear();
      _nextToken = null;
      _isLoading = true;
    });
    await _loadChanges();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      backgroundColor: colorScheme.surface,
      appBar: AppBar(
        title: const Text('积分记录', style: TextStyle(fontWeight: FontWeight.w600)),
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      body: DesktopConstrained(
        child: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : RefreshIndicator(
                onRefresh: _refresh,
                color: colorScheme.primary,
                child: CustomScrollView(
                  slivers: [
                    // 顶部当前积分卡片
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                        child: Card(
                          elevation: 0,
                          color: colorScheme.surface,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(20),
                            side: BorderSide(color: colorScheme.outlineVariant.withValues(alpha: 0.4)),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 24),
                            child: Column(
                              children: [
                                Text(
                                  '${widget.currentCredit}',
                                  style: theme.textTheme.displaySmall?.copyWith(
                                    fontWeight: FontWeight.bold,
                                    color: colorScheme.primary,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '当前积分',
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    
                    if (_changes.isEmpty)
                      SliverFillRemaining(
                        hasScrollBody: false,
                        child: Center(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Container(
                                padding: const EdgeInsets.all(20),
                                decoration: BoxDecoration(
                                  color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(Icons.receipt_long_outlined, size: 48, color: colorScheme.outline),
                              ),
                              const SizedBox(height: 16),
                              Text('暂无积分记录', style: TextStyle(color: theme.hintColor)),
                            ],
                          ),
                        ),
                      )
                    else ...[
                      // 积分变动列表
                      SliverPadding(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                        sliver: SliverList(
                          delegate: SliverChildBuilderDelegate(
                            (context, index) {
                              if (index == _changes.length) {
                                return _hasMore
                                    ? Padding(
                                        padding: const EdgeInsets.symmetric(vertical: 16),
                                        child: Center(
                                          child: _isLoadingMore
                                              ? const CircularProgressIndicator()
                                              : OutlinedButton(
                                                  onPressed: _loadMore,
                                                  style: OutlinedButton.styleFrom(
                                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                                                  ),
                                                  child: const Text('加载更多'),
                                                ),
                                        ),
                                      )
                                    : const SizedBox.shrink();
                              }

                              final change = _changes[index];
                              final isPositive = change.diff > 0;

                              return Card(
                                elevation: 0,
                                margin: const EdgeInsets.only(bottom: 8),
                                color: colorScheme.surface,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16),
                                  side: BorderSide(color: colorScheme.outlineVariant.withValues(alpha: 0.4)),
                                ),
                                child: ListTile(
                                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                                  leading: Container(
                                    padding: const EdgeInsets.all(8),
                                    decoration: BoxDecoration(
                                      color: (isPositive ? Colors.green : colorScheme.error).withValues(alpha: 0.1),
                                      shape: BoxShape.circle,
                                    ),
                                    child: Icon(
                                      isPositive ? Icons.add : Icons.remove,
                                      color: isPositive ? Colors.green : colorScheme.error,
                                      size: 20,
                                    ),
                                  ),
                                  title: Text(change.reasonLabel, style: const TextStyle(fontWeight: FontWeight.w500)),
                                  subtitle: Text(
                                    _formatDateTime(change.changedAt),
                                    style: TextStyle(color: theme.hintColor, fontSize: 12),
                                  ),
                                  trailing: Text(
                                    '${isPositive ? "+" : ""}${change.diff}',
                                    style: TextStyle(
                                      color: isPositive ? Colors.green : colorScheme.error,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 16,
                                    ),
                                  ),
                                ),
                              );
                            },
                            childCount: _changes.length + 1,
                          ),
                        ),
                      ),
                    ],
                    // 底部避让安全区
                    SliverToBoxAdapter(
                      child: SizedBox(height: MediaQuery.paddingOf(context).bottom + 24),
                    ),
                  ],
                ),
              ),
      ),
    );
  }

  String _formatDateTime(DateTime dt) {
    return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}'
        ' ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }
}