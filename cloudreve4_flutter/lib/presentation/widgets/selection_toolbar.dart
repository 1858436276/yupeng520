import 'package:flutter/material.dart';
import 'package:lucide_icons/lucide_icons.dart';

/// 文件选择底部操作栏。
///
/// 现在手机文件选择态直接复用和底部导航栏一致的布局高度与目的项排版，
/// 让“下载 / 分享 / 删除 / 重命名 / 更多”在图标、文字、横向间距上对齐。
class SelectionToolbar extends StatelessWidget {
  final int selectionCount;
  final int totalCount;
  final VoidCallback? onCancel;
  final VoidCallback? onSelectAll;
  final VoidCallback? onMore;
  final VoidCallback? onDownload;
  final VoidCallback? onMove;
  final VoidCallback? onCopy;
  final VoidCallback onDelete;

  /// 兼容旧调用参数。当前实现统一使用 MKW 手机选择栏样式。
  final bool useOldAndroidActions;
  final VoidCallback? onShare;
  final VoidCallback? onRename;

  const SelectionToolbar({
    super.key,
    required this.selectionCount,
    this.totalCount = 0,
    this.onCancel,
    this.onSelectAll,
    this.onMore,
    this.onDownload,
    this.onMove,
    this.onCopy,
    required this.onDelete,
    this.useOldAndroidActions = true,
    this.onShare,
    this.onRename,
  });

  static const Color _barBg = Color(0xFF15151F);
  static const Color _themeGreen = Color(0xFFA8C65A);
  static const Color _dangerRed = Color(0xFFFF6B6B);

  @override
  Widget build(BuildContext context) {
    return _buildMkwMobileSelectionBar(context);
  }

  double _bottomSystemPadding(BuildContext context) {
    final media = MediaQuery.of(context);
    final viewPadding = media.viewPadding.bottom;
    if (viewPadding > 0) return viewPadding;

    final padding = media.padding.bottom;
    if (padding > 0) return padding;

    // 手势导航模式下部分设备 viewPadding 为 0，但 systemGestureInsets
    // 仍会给出底部手势区域。给内容留一个小间距，避免贴住 Home 手势条。
    return media.systemGestureInsets.bottom > 0 ? 8.0 : 0.0;
  }

  Widget _buildMkwMobileSelectionBar(BuildContext context) {
    final bottomSafePadding = _bottomSystemPadding(context);

    final actions = <_MkwSelectionAction>[
      _MkwSelectionAction(
        icon: LucideIcons.download,
        label: '下载',
        onTap: onDownload,
      ),
      _MkwSelectionAction(
        icon: LucideIcons.share2,
        label: '分享',
        onTap: onShare,
      ),
      _MkwSelectionAction(
        icon: LucideIcons.trash2,
        label: '删除',
        color: _dangerRed,
        onTap: onDelete,
      ),
      _MkwSelectionAction(
        icon: LucideIcons.edit3,
        label: '重命名',
        onTap: onRename,
      ),
      _MkwSelectionAction(
        icon: LucideIcons.moreHorizontal,
        label: '更多',
        onTap: onMore,
      ),
    ];

    return Container(
      decoration: BoxDecoration(
        color: _barBg,
        border: Border(
          top: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.45),
            blurRadius: 18,
            spreadRadius: -2,
            offset: const Offset(0, -6),
          ),
        ],
      ),
      padding: EdgeInsets.only(bottom: bottomSafePadding),
      child: SizedBox(
        height: 68,
        child: Row(
          children: actions.map((action) {
            final enabled = action.enabled;
            final color = enabled
                ? (action.color ?? Colors.white.withValues(alpha: 0.88))
                : Colors.white.withValues(alpha: 0.28);

            return Expanded(
              child: InkWell(
                onTap: action.onTap,
                splashColor: _themeGreen.withValues(alpha: 0.14),
                highlightColor: Colors.white.withValues(alpha: 0.04),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(action.icon, color: color, size: 22),
                    const SizedBox(height: 5),
                    Text(
                      action.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.1,
                        fontWeight: FontWeight.w500,
                        color: color,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }).toList(growable: false),
        ),
      ),
    );
  }
}

class _MkwSelectionAction {
  final IconData icon;
  final String label;
  final Color? color;
  final VoidCallback? onTap;

  const _MkwSelectionAction({
    required this.icon,
    required this.label,
    this.color,
    this.onTap,
  });

  bool get enabled => onTap != null;
}