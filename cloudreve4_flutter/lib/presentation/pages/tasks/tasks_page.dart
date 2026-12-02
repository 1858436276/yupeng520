import 'package:cloudreve4_flutter/presentation/providers/download_manager_provider.dart';
import 'package:cloudreve4_flutter/presentation/providers/upload_manager_provider.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'widgets/upload_tasks_tab.dart';
import 'widgets/download_tasks_tab.dart';

class TasksPage extends StatelessWidget {
  const TasksPage({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        backgroundColor: theme.colorScheme.surface,
        appBar: AppBar(
          title: const Text('任务', style: TextStyle(fontWeight: FontWeight.w600)),
          backgroundColor: Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0,
          // 移除默认的 bottom TabBar，将其放到 body 中重新布局
        ),
        body: Column(
          children: [
            // 胶囊式 TabBar 容器
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Container(
                height: 44,
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(22),
                ),
                child: const _TasksTabBar(),
              ),
            ),
            const Expanded(
              child: TabBarView(
                children: [
                  UploadTasksTab(),
                  DownloadTasksTab(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TasksTabBar extends StatelessWidget implements PreferredSizeWidget {
  const _TasksTabBar();

  @override
  Size get preferredSize => const Size.fromHeight(44);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Consumer2<UploadManagerProvider, DownloadManagerProvider>(
      builder: (context, uploadManager, downloadManager, _) {
        final uploadActiveCount = uploadManager.activeCount;
        final downloadActiveCount = downloadManager.activeTaskCount;

        return TabBar(
          // 去除底部分割线
          dividerColor: Colors.transparent,
          // 选中指示器做成胶囊状
          indicatorSize: TabBarIndicatorSize.tab,
          indicator: BoxDecoration(
            color: colorScheme.surface, // 纯色块（或可用 primary.withValues(alpha: 0.1)）
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: colorScheme.outlineVariant.withValues(alpha: 0.4),
              width: 1,
            ),
          ),
          // 调整内容边距，让胶囊指示器有一点内缩效果
          labelPadding: const EdgeInsets.symmetric(horizontal: 8),
          splashBorderRadius: BorderRadius.circular(22),
          
          labelColor: colorScheme.primary,
          unselectedLabelColor: colorScheme.onSurfaceVariant,
          
          labelStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
          unselectedLabelStyle: const TextStyle(fontWeight: FontWeight.w500, fontSize: 14),
          
          tabs: [
            _buildTabItem(
              context: context,
              icon: LucideIcons.upload,
              label: '上传',
              count: uploadActiveCount,
              isSelected: DefaultTabController.of(context).index == 0,
            ),
            _buildTabItem(
              context: context,
              icon: LucideIcons.download,
              label: '下载',
              count: downloadActiveCount,
              isSelected: DefaultTabController.of(context).index == 1,
            ),
          ],
        );
      },
    );
  }

  Widget _buildTabItem({
    required BuildContext context,
    required IconData icon,
    required String label,
    required int count,
    required bool isSelected,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    // 当被选中时，角标使用主题色实底 + 白色文字；未选中时使用浅灰底 + 灰色文字
    final badgeBgColor = isSelected 
        ? colorScheme.primary 
        : colorScheme.surfaceContainerHighest;
    final badgeTextColor = isSelected 
        ? colorScheme.onPrimary 
        : colorScheme.onSurfaceVariant;

    return Tab(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 16),
          const SizedBox(width: 6),
          Text(label),
          if (count > 0) ...[
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
              decoration: BoxDecoration(
                color: badgeBgColor,
                borderRadius: BorderRadius.circular(12),
              ),
              constraints: const BoxConstraints(minWidth: 18),
              child: Text(
                count > 99 ? '99+' : '$count',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                  color: badgeTextColor,
                  height: 1.1,
                ),
                textAlign: TextAlign.center,
              ),
            ),
          ],
        ],
      ),
    );
  }
}