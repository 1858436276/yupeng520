import 'dart:async';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:lucide_icons/lucide_icons.dart';

class SpeedDialFab extends StatefulWidget {
  final VoidCallback onSearch;
  final VoidCallback onUpload;
  final VoidCallback onCreateFolder;
  final VoidCallback onCreateFile;
  final VoidCallback onRemoteDownload;
  final VoidCallback onToggleViewType;
  final bool isListView;

  const SpeedDialFab({
    super.key,
    required this.onSearch,
    required this.onUpload,
    required this.onCreateFolder,
    required this.onCreateFile,
    required this.onRemoteDownload,
    required this.onToggleViewType,
    required this.isListView,
  });

  @override
  State<SpeedDialFab> createState() => SpeedDialFabState();
}

class SpeedDialFabState extends State<SpeedDialFab> {
  bool _isFabVisible = true;
  bool _isFabExpanded = false;
  Timer? _fabShowTimer;

  @override
  void dispose() {
    _fabShowTimer?.cancel();
    super.dispose();
  }

  void hide() {
    _fabShowTimer?.cancel();
    if (_isFabVisible) {
      setState(() {
        _isFabVisible = false;
        _isFabExpanded = false;
      });
    }
  }

  void scheduleShow() {
    _fabShowTimer?.cancel();
    _fabShowTimer = Timer(const Duration(seconds: 1), () {
      if (mounted && !_isFabVisible) {
        setState(() => _isFabVisible = true);
      }
    });
  }

  bool onScrollNotification(ScrollNotification notification) {
    if (notification is ScrollStartNotification ||
        notification is ScrollUpdateNotification) {
      hide();
    } else if (notification is ScrollEndNotification) {
      scheduleShow();
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return AnimatedSlide(
      offset: _isFabVisible ? Offset.zero : const Offset(0, 2),
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeInOut,
      child: AnimatedOpacity(
        opacity: _isFabVisible ? 1.0 : 0.0,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeInOut,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            _buildSubItem(
              index: 0,
              icon: LucideIcons.search,
              label: '搜索',
              isDark: isDark,
              colorScheme: colorScheme,
              onTap: widget.onSearch,
            ),
            _buildSubItem(
              index: 1,
              icon: LucideIcons.upload,
              label: '上传',
              isDark: isDark,
              colorScheme: colorScheme,
              onTap: widget.onUpload,
            ),
            _buildSubItem(
              index: 2,
              icon: LucideIcons.folderPlus,
              label: '新建文件夹',
              isDark: isDark,
              colorScheme: colorScheme,
              onTap: widget.onCreateFolder,
            ),
            _buildSubItem(
              index: 3,
              icon: Icons.note_add_outlined,
              label: '新建文件',
              isDark: isDark,
              colorScheme: colorScheme,
              onTap: widget.onCreateFile,
            ),
            _buildSubItem(
              index: 4,
              icon: LucideIcons.download,
              label: '离线下载',
              isDark: isDark,
              colorScheme: colorScheme,
              onTap: widget.onRemoteDownload,
            ),
            _buildSubItem(
              index: 5,
              icon: widget.isListView ? LucideIcons.layoutGrid : LucideIcons.list,
              label: widget.isListView ? '网格视图' : '列表视图',
              isDark: isDark,
              colorScheme: colorScheme,
              onTap: widget.onToggleViewType,
            ),
            // 修改点：去掉主按钮底部的额外 padding，让展开项更贴近主按钮
            AnimatedScale(
              scale: _isFabExpanded ? 1.0 : 1.05,
              duration: const Duration(milliseconds: 250),
              curve: Curves.easeOutCubic,
              child: _buildFabButton(
                isDark: isDark,
                colorScheme: colorScheme,
                onTap: () => setState(() => _isFabExpanded = !_isFabExpanded),
                child: AnimatedRotation(
                  turns: _isFabExpanded ? 0.125 : 0,
                  duration: const Duration(milliseconds: 250),
                  curve: Curves.easeOutCubic,
                  child: Icon(
                    LucideIcons.plus,
                    color: colorScheme.primary,
                    size: 24,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSubItem({
    required int index,
    required IconData icon,
    required String label,
    required bool isDark,
    required ColorScheme colorScheme,
    required VoidCallback onTap,
  }) {
    final staggerDelay = Duration(milliseconds: 50 * index);

    return AnimatedSlide(
      // 修改点：减小位移系数，配合紧凑间距
      offset: _isFabExpanded ? Offset.zero : const Offset(0, 0.9),
      duration: const Duration(milliseconds: 250) + staggerDelay,
      curve: Curves.easeOutCubic,
      child: AnimatedOpacity(
        opacity: _isFabExpanded ? 1.0 : 0.0,
        duration: const Duration(milliseconds: 200) + staggerDelay,
        curve: Curves.easeOut,
        child: AnimatedScale(
          scale: _isFabExpanded ? 1.0 : 0.4,
          duration: const Duration(milliseconds: 250) + staggerDelay,
          curve: Curves.easeOutCubic,
          child: Padding(
            // 修改点：减小子项间距，让展开菜单整体下移贴近+号
            padding: const EdgeInsets.only(bottom: 8, right: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: colorScheme.surface,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: colorScheme.outlineVariant.withValues(alpha: 0.4),
                      width: 1,
                    ),
                  ),
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: colorScheme.onSurface,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                _buildFabButton(
                  isDark: isDark,
                  colorScheme: colorScheme,
                  onTap: () {
                    setState(() => _isFabExpanded = false);
                    onTap();
                  },
                  child: Icon(icon, size: 20, color: colorScheme.primary),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFabButton({
    required bool isDark,
    required ColorScheme colorScheme,
    required VoidCallback onTap,
    required Widget child,
  }) {
    const size = 48.0;
    const radius = 24.0;

    // 修改点：移除毛玻璃效果，改为浅灰纯色背景 + 阴影的风格
    return Container(
      width: size,
      height: size,
      margin: const EdgeInsets.all(4), // 预留阴影空间
      decoration: BoxDecoration(
        color: isDark ? Colors.grey.shade700 : Colors.grey.shade200,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.3),
          width: 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.3 : 0.15),
            blurRadius: 8,
            spreadRadius: 1,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(radius),
          onTap: onTap,
          child: Center(child: child),
        ),
      ),
    );
  }
}
