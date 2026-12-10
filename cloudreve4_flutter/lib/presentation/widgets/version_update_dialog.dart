import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// 通用版本更新弹窗（用户自选在线更新 / 外部下载）
class VersionUpdateDialog extends StatefulWidget {
  final String newVersion;
  final String currentVersion;
  final String log;
  final String url;
  final String updateType;
  final bool forceUpdate;

  /// 用户点击「立即更新」，返回所选的更新方式（in_app / external）
  final Future<void> Function(String type) onConfirm;

  /// 用户点击「以后再说」
  final Future<void> Function() onIgnore;

  const VersionUpdateDialog({
    super.key,
    required this.newVersion,
    required this.currentVersion,
    required this.log,
    required this.url,
    required this.updateType,
    required this.forceUpdate,
    required this.onConfirm,
    required this.onIgnore,
  });

  @override
  State<VersionUpdateDialog> createState() => _VersionUpdateDialogState();
}

class _VersionUpdateDialogState extends State<VersionUpdateDialog> {
  late String _selectedType;

  bool get _canInApp => Platform.isAndroid || Platform.isWindows;

  @override
  void initState() {
    super.initState();
    _selectedType =
        (widget.updateType == 'in_app' && _canInApp) ? 'in_app' : 'external';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      backgroundColor: theme.colorScheme.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildHeader(theme),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 4),
                child: _buildBody(theme),
              ),
            ),
            _buildActions(theme),
          ],
        ),
      ),
    );
  }

  // ---------- 渐变头部 ----------
  Widget _buildHeader(ThemeData theme) {
    final cs = theme.colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [cs.primary, cs.primary.withValues(alpha: 0.72)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              color: cs.onPrimary.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(Icons.rocket_launch_outlined,
                color: cs.onPrimary, size: 24),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '发现新版本',
                  style: theme.textTheme.titleLarge?.copyWith(
                    color: cs.onPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'v${widget.newVersion}',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: cs.onPrimary.withValues(alpha: 0.85),
                  ),
                ),
              ],
            ),
          ),
          if (widget.forceUpdate)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: cs.onPrimary.withValues(alpha: 0.2),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                '必须更新',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: cs.onPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
        ],
      ),
    );
  }

  // ---------- 主体内容 ----------
  Widget _buildBody(ThemeData theme) {
    final cs = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 版本对比
        Row(
          children: [
            _versionChip(theme, '当前', widget.currentVersion, muted: true),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Icon(Icons.arrow_forward_rounded,
                  size: 16, color: cs.onSurfaceVariant),
            ),
            _versionChip(theme, '最新', widget.newVersion, muted: false),
          ],
        ),
        const SizedBox(height: 18),

        // 更新内容
        Text(
          '更新内容',
          style: theme.textTheme.labelLarge?.copyWith(
            fontWeight: FontWeight.w700,
            color: cs.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 8),
        Container(
          width: double.infinity,
          constraints: const BoxConstraints(maxHeight: 140),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: cs.surfaceContainerHighest.withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(14),
          ),
          child: SingleChildScrollView(
            child: Text(
              widget.log,
              style: theme.textTheme.bodyMedium?.copyWith(height: 1.6),
            ),
          ),
        ),
        const SizedBox(height: 18),

        // 更新方式选择
        if (_canInApp) ...[
          Text(
            '选择更新方式',
            style: theme.textTheme.labelLarge?.copyWith(
              fontWeight: FontWeight.w700,
              color: cs.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 10),
          _buildMethodCard(
            theme,
            icon: Icons.system_update_alt_rounded,
            title: '在线更新',
            subtitle: '应用内直接下载并安装',
            value: 'in_app',
            recommended: widget.updateType == 'in_app',
          ),
          const SizedBox(height: 10),
          _buildMethodCard(
            theme,
            icon: Icons.open_in_browser_rounded,
            title: '外部下载',
            subtitle: '通过浏览器打开下载链接',
            value: 'external',
            recommended: widget.updateType != 'in_app',
          ),
        ] else
          _buildMethodCard(
            theme,
            icon: Icons.open_in_browser_rounded,
            title: '前往下载',
            subtitle: '通过浏览器打开下载链接',
            value: 'external',
            recommended: true,
          ),
        const SizedBox(height: 6),
      ],
    );
  }

  Widget _versionChip(ThemeData theme, String label, String version,
      {required bool muted}) {
    final cs = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: muted
            ? cs.surfaceContainerHighest.withValues(alpha: 0.6)
            : cs.primary.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label,
              style: theme.textTheme.labelSmall
                  ?.copyWith(color: cs.onSurfaceVariant, fontSize: 10)),
          Text(
            'v$version',
            style: theme.textTheme.bodySmall?.copyWith(
              fontWeight: FontWeight.w700,
              color: muted ? cs.onSurface : cs.primary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMethodCard(
    ThemeData theme, {
    required IconData icon,
    required String title,
    required String subtitle,
    required String value,
    required bool recommended,
  }) {
    final cs = theme.colorScheme;
    final selected = _selectedType == value;
    return InkWell(
      onTap: () => setState(() => _selectedType = value),
      borderRadius: BorderRadius.circular(14),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: selected ? cs.primary.withValues(alpha: 0.08) : cs.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color:
                selected ? cs.primary : cs.outlineVariant.withValues(alpha: 0.6),
            width: selected ? 1.6 : 1,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: selected
                    ? cs.primary.withValues(alpha: 0.14)
                    : cs.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(icon,
                  size: 20,
                  color: selected ? cs.primary : cs.onSurfaceVariant),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        title,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: selected ? cs.primary : cs.onSurface,
                        ),
                      ),
                      if (recommended) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 1),
                          decoration: BoxDecoration(
                            color: cs.primary.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            '推荐',
                            style: theme.textTheme.labelSmall?.copyWith(
                              fontSize: 10,
                              color: cs.primary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: cs.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            Icon(
              selected
                  ? Icons.radio_button_checked
                  : Icons.radio_button_unchecked,
              size: 20,
              color: selected ? cs.primary : cs.outline,
            ),
          ],
        ),
      ),
    );
  }

  // ---------- 底部按钮 ----------
  Widget _buildActions(ThemeData theme) {
    final cs = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
      child: Row(
        children: [
          if (!widget.forceUpdate) ...[
            Expanded(
              child: OutlinedButton(
                onPressed: _handleIgnore,
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14)),
                  foregroundColor: cs.onSurfaceVariant,
                  side: BorderSide(color: cs.outlineVariant),
                ),
                child: const Text('以后再说'),
              ),
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: FilledButton(
              onPressed: _handleConfirm,
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14)),
              ),
              child: const Text('立即更新'),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _handleIgnore() async {
    await widget.onIgnore();
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _handleConfirm() async {
    Navigator.of(context).pop();
    await widget.onConfirm(_selectedType);
  }
}