import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../widgets/toast_helper.dart';

/// 关于页面（独立界面）
class AboutPage extends StatefulWidget {
  const AboutPage({super.key});

  @override
  State<AboutPage> createState() => _AboutPageState();
}

class _AboutPageState extends State<AboutPage> {
  String _appVersion = '加载中...';

  @override
  void initState() {
    super.initState();
    _loadAppVersion();
  }

  Future<void> _loadAppVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (mounted) {
        setState(() => _appVersion = info.version);
      }
    } catch (_) {
      if (mounted) setState(() => _appVersion = '未知');
    }
  }

  Future<void> _launchUrl(String url) async {
    final uri = Uri.parse(url);
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      if (mounted) {
        ToastHelper.error('无法打开链接');
      }
    }
  }

  void _copyToClipboard(String text, String label) {
    Clipboard.setData(ClipboardData(text: text));
    ToastHelper.success('$label 已复制到剪贴板');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    
    // 统一的卡片形状
    final cardShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: BorderSide(
        color: colorScheme.outlineVariant.withValues(alpha: 0.4),
        width: 1,
      ),
    );

    return Scaffold(
      backgroundColor: colorScheme.surface,
      appBar: AppBar(
        title: const Text('关于', style: TextStyle(fontWeight: FontWeight.w600)),
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      body: SingleChildScrollView(
        padding: EdgeInsets.only(
          top: 24,
          bottom: MediaQuery.paddingOf(context).bottom + 32,
          left: 16,
          right: 16,
        ),
        child: Column(
          children: [
            // 1. App Logo 与 基础信息
            Container(
              width: 88,
              height: 88,
              decoration: BoxDecoration(
                color: colorScheme.primaryContainer.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(22),
              ),
              child: Icon(
                LucideIcons.cloud,
                size: 44,
                color: colorScheme.primary,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              '小白云盘',
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w800,
                color: colorScheme.onSurface,
              ),
            ),
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.6),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                'V4.0 ($_appVersion)',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(height: 32),

            // 2. 产品简介
            Card(
              elevation: 0,
              margin: EdgeInsets.zero,
              color: colorScheme.surface,
              shape: cardShape,
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(LucideIcons.info, size: 18, color: colorScheme.primary),
                        const SizedBox(width: 8),
                        Text(
                          '产品简介',
                          style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      '小白云盘是一款基于 Cloudreve V4 构建的高级 Flutter 第三方客户端。我们致力于为你提供极致的云端存储、文件同步和离线下载体验，拥有流畅的动画与精美的现代化 UI 设计。',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.hintColor,
                        height: 1.6,
                      ),
                    ),
                    const SizedBox(height: 20),
                    // 核心特性标签
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _buildTag(theme, LucideIcons.zap, '极致流畅'),
                        _buildTag(theme, LucideIcons.palette, '精美 UI'),
                        _buildTag(theme, LucideIcons.refreshCw, '多端同步'),
                        _buildTag(theme, LucideIcons.download, '离线下载'),
                        _buildTag(theme, LucideIcons.shieldCheck, '安全可靠'),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),

            // 3. 开发者信息
            Card(
              elevation: 0,
              margin: EdgeInsets.zero,
              color: colorScheme.surface,
              shape: cardShape,
              child: Column(
                children: [
                  ListTile(
                    leading: Icon(LucideIcons.user, color: colorScheme.primary),
                    title: const Text('开发者', style: TextStyle(fontWeight: FontWeight.w500)),
                    subtitle: Text(
                      '余鹏',
                      style: TextStyle(color: theme.hintColor),
                    ),
                  ),
                  Divider(height: 1, indent: 56, color: colorScheme.outlineVariant.withValues(alpha: 0.3)),
                  ListTile(
                    leading: Icon(LucideIcons.mail, color: colorScheme.primary),
                    title: const Text('联系邮箱', style: TextStyle(fontWeight: FontWeight.w500)),
                    subtitle: Text(
                      'qyudeng@aliyun.com',
                      style: TextStyle(color: theme.hintColor),
                    ),
                    trailing: Icon(Icons.copy, size: 18, color: theme.hintColor),
                    onTap: () => _copyToClipboard('qyudeng@aliyun.com', '邮箱'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // 4. 相关链接
            Card(
              elevation: 0,
              margin: EdgeInsets.zero,
              color: colorScheme.surface,
              shape: cardShape,
              child: Column(
                children: [
                  ListTile(
                    leading: Icon(LucideIcons.github, color: colorScheme.primary),
                    title: const Text('开源仓库', style: TextStyle(fontWeight: FontWeight.w500)),
                    subtitle: Text('GitHub Repository', style: TextStyle(color: theme.hintColor)),
                    trailing: const Icon(Icons.chevron_right, color: Colors.grey),
                    onTap: () => _launchUrl('https://github.com/yupeng520/cloudreve4_flutter'),
                  ),
                  Divider(height: 1, indent: 56, color: colorScheme.outlineVariant.withValues(alpha: 0.3)),
                  ListTile(
                    leading: Icon(LucideIcons.fileText, color: colorScheme.primary),
                    title: const Text('用户协议', style: TextStyle(fontWeight: FontWeight.w500)),
                    trailing: const Icon(Icons.chevron_right, color: Colors.grey),
                    onTap: () => _launchUrl('https://your-domain.com/terms'),
                  ),
                  Divider(height: 1, indent: 56, color: colorScheme.outlineVariant.withValues(alpha: 0.3)),
                  ListTile(
                    leading: Icon(LucideIcons.shield, color: colorScheme.primary),
                    title: const Text('隐私政策', style: TextStyle(fontWeight: FontWeight.w500)),
                    trailing: const Icon(Icons.chevron_right, color: Colors.grey),
                    onTap: () => _launchUrl('https://your-domain.com/privacy'),
                  ),
                ],
              ),
            ),
            
            const SizedBox(height: 48),

            // 5. 底部版权与致谢
            Text(
              'Copyright © 2026 小白云盘\nPowered by Cloudreve V4 & Flutter\nAll Rights Reserved.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.hintColor.withValues(alpha: 0.6),
                height: 1.5,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // 封装特性标签
  Widget _buildTag(ThemeData theme, IconData icon, String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: theme.colorScheme.primary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: theme.colorScheme.primary.withValues(alpha: 0.15)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: theme.colorScheme.primary),
          const SizedBox(width: 6),
          Text(
            label,
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.colorScheme.primary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}