import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../widgets/toast_helper.dart';

// ============================================================
// 静态配置（TODO 上线前替换为真实地址 / 编号）
// ============================================================
class _Links {
  static const String repo = 'https://github.com/yupeng520/cloudreve4_flutter';
  static const String official = 'https://ntnt1.yupeng521.top/733';
  static const String email = 'qyudeng@aliyun.com';
}

class _Compliance {
  /// 工信部 App 备案号
  static const String appRecord = '渝ICP备20260808-185号-1A';

  /// 网站 ICP 备案号
  static const String icp = '渝ICP备202608802号';

  /// 软件著作权登记号
  static const String copyrightNo = '2026SR0781592';
}

class _SdkItem {
  final String name;
  final String purpose;
  final String url;
  const _SdkItem(this.name, this.purpose, this.url);
}

const List<_SdkItem> _sdkList = <_SdkItem>[
  _SdkItem(
    'Flutter / Dart Runtime',
    '跨平台运行环境与基础 UI 框架，不采集个人信息',
    'https://flutter.dev',
  ),
  _SdkItem(
    'package_info_plus',
    '读取应用版本号与构建号，用于"关于"页面展示当前版本',
    'https://pub.dev/packages/package_info_plus',
  ),
  _SdkItem(
    'shared_preferences',
    '本地保存轻量配置，不上传',
    'https://pub.dev/packages/shared_preferences',
  ),
  _SdkItem(
    'http',
    '访问您的云盘服务端接口',
    'https://pub.dev/packages/http',
  ),
  _SdkItem(
    'dio',
    '网络请求与文件上传下载，支持取消',
    'https://pub.dev/packages/dio',
  ),
  _SdkItem(
    'url_launcher',
    '打开外部浏览器、应用商店与协议页面',
    'https://pub.dev/packages/url_launcher',
  ),
  _SdkItem(
    'lucide_icons',
    '界面图标资源，无网络请求',
    'https://pub.dev/packages/lucide_icons',
  ),
  // TODO 若接入友盟 / Bugly / 微信 / 支付宝 / 推送等第三方 SDK，
  // 必须在此补充名称、采集信息类型、用途与隐私政策链接，
  // 否则应用商店审核与合规抽检会判定为信息不完整。
];

const String _termsText = '''
一、协议的范围
本协议是您与小白云盘（以下简称"本应用"）之间就使用本应用所订立的协议。您在使用本应用前，请务必仔细阅读并充分理解本协议全部内容。
二、账号与数据
1. 本应用为私有云盘的客户端工具，账号体系与文件数据均由您自行部署或授权的服务端提供。
2. 您应妥善保管账号与密码，因账号泄露导致的损失由您自行承担。
3. 您存储在服务端的文件内容归您所有，本应用不进行任何形式的扫描、分析或商业利用。
三、使用规范
您承诺不利用本应用从事任何违反法律法规的活动，包括但不限于上传、存储、传播违法违规内容。因您的行为导致的全部法律责任由您自行承担。
四、版本更新
本应用可能不定期发布新版本，以修复缺陷、提升安全性或增加功能。您可通过应用商店获取最新版本。
五、免责声明
本应用按"现状"提供，不对服务的绝对连续性、无差错性作出保证。因不可抗力、网络故障、设备故障等导致的数据丢失或服务中断，本应用不承担赔偿责任。
六、协议的变更
本协议内容可能随版本更新而调整，调整后的协议将在应用内公布。若您继续使用本应用，即视为接受变更后的协议。
''';

const String _privacyText = '''
一、我们收集的信息
1. 版本信息：应用包名、当前版本号、构建号，仅在"关于"页面本地读取并展示，不会上传至任何服务器。
2. 本应用不收集您的姓名、手机号、通讯录、位置、相册内容、麦克风与环境音等敏感信息。
二、信息的使用
上述信息仅用于在应用内展示当前版本，不用于广告推送，也不会出售给任何第三方。
三、本地存储
应用会在设备本地保存必要的轻量配置。您可以在系统设置中清除应用数据以删除这些内容。
四、第三方组件
本应用集成的开源组件与第三方 SDK 清单，已在"第三方 SDK 与开源组件"页面中逐项列明，包括名称、用途与官方链接。
五、权限说明
1. 网络访问：访问您的云盘服务端。
2. 存储读写：保存与打开您主动下载的文件。
六、信息安全
传输过程优先采用 HTTPS 加密。
七、您的权利
您可以随时停止使用本应用，并通过卸载应用、清除应用数据的方式终止信息处理。
八、联系我们
如对本隐私政策有疑问，可通过 ${_Links.email} 与我们联系。
''';

// ============================================================
// 页面
// ============================================================

/// 关于页面（独立界面）
class AboutPage extends StatefulWidget {
  const AboutPage({super.key});

  @override
  State<AboutPage> createState() => _AboutPageState();
}

class _AboutPageState extends State<AboutPage> {
  String _appVersion = '';
  int _currentBuild = 0;
  bool _metaLoaded = false;

  @override
  void initState() {
    super.initState();
    _initMeta();
  }

  // ---------------- 版本信息 ----------------
  Future<void> _initMeta() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (!mounted) return;
      setState(() {
        _appVersion = info.version;
        _currentBuild = int.tryParse(info.buildNumber) ?? 0;
        _metaLoaded = true;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _appVersion = '未知';
        _metaLoaded = true;
      });
    }
  }

  String get _versionLabel {
    if (!_metaLoaded) return '加载中…';
    if (_currentBuild > 0) return 'V$_appVersion ($_currentBuild)';
    return 'V$_appVersion';
  }

  // ---------------- 通用工具 ----------------
  Future<void> _launchUrl(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) {
      if (mounted) ToastHelper.error('链接无效');
      return;
    }
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok && mounted) ToastHelper.error('无法打开链接');
    } catch (_) {
      if (mounted) ToastHelper.error('无法打开链接');
    }
  }

  void _copyToClipboard(String text, String label) {
    Clipboard.setData(ClipboardData(text: text));
    ToastHelper.success('$label 已复制到剪贴板');
  }

  // ---------------- 弹层 ----------------
  void _showSdkSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (ctx) {
        final scheme = Theme.of(ctx).colorScheme;
        return SafeArea(
          top: false, // 只处理底部安全区，避免被系统导航栏遮挡
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(ctx).height * 0.85,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
                  child: Row(
                    children: [
                      Icon(LucideIcons.package, size: 18, color: scheme.primary),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          '第三方 SDK 与开源组件',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                  child: Text(
                    '以下为本应用实际集成的组件，均仅用于实现对应功能。',
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.5,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
                    itemCount: _sdkList.length,
                    separatorBuilder: (_, __) => Divider(
                      height: 24,
                      color: scheme.outlineVariant.withValues(alpha: 0.4),
                    ),
                    itemBuilder: (_, index) {
                      final item = _sdkList[index];
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.name,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            item.purpose,
                            style: TextStyle(
                              fontSize: 12,
                              height: 1.5,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 6),
                          InkWell(
                            onTap: () => _launchUrl(item.url),
                            child: Text(
                              item.url,
                              style: TextStyle(
                                fontSize: 12,
                                color: scheme.primary,
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showPolicySheet(String title, String content) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (ctx) {
        final scheme = Theme.of(ctx).colorScheme;
        return SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(ctx).height * 0.9,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
                    child: Text(
                      content,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.8,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  // ---------------- 构建 ----------------
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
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
                _versionLabel,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(height: 24),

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
                        Icon(LucideIcons.info,
                            size: 18, color: colorScheme.primary),
                        const SizedBox(width: 8),
                        Text(
                          '产品简介',
                          style: theme.textTheme.titleSmall
                              ?.copyWith(fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      '小白云盘是一款安全、高效、跨平台的云存储服务，'
                      '支持离线下载、在线解压、端到端加密与多端实时同步。'
                      '无论是学习资料、工作文件还是影音素材，'
                      '都能在手机、电脑、平板之间随手可取，'
                      '让你的数据安心存放、随时调用。',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.hintColor,
                        height: 1.6,
                      ),
                    ),
                    const SizedBox(height: 20),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _buildTag(theme, LucideIcons.shieldCheck, '安全加密'),
                        _buildTag(theme, LucideIcons.refreshCw, '多端同步'),
                        _buildTag(theme, LucideIcons.download, '离线下载'),
                        _buildTag(theme, LucideIcons.archive, '在线解压'),
                        _buildTag(theme, LucideIcons.share2, '灵活分享'),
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
                    leading:
                        Icon(LucideIcons.user, color: colorScheme.primary),
                    title: const Text('开发者',
                        style: TextStyle(fontWeight: FontWeight.w500)),
                    subtitle: Text(
                      '余鹏',
                      style: TextStyle(color: theme.hintColor),
                    ),
                  ),
                  Divider(
                    height: 1,
                    indent: 56,
                    color: colorScheme.outlineVariant.withValues(alpha: 0.3),
                  ),
                  ListTile(
                    leading:
                        Icon(LucideIcons.mail, color: colorScheme.primary),
                    title: const Text('联系邮箱',
                        style: TextStyle(fontWeight: FontWeight.w500)),
                    subtitle: Text(
                      _Links.email,
                      style: TextStyle(color: theme.hintColor),
                    ),
                    trailing: Icon(Icons.copy, size: 18, color: theme.hintColor),
                    onTap: () => _copyToClipboard(_Links.email, '邮箱'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // 4. 合规信息
            Card(
              elevation: 0,
              margin: EdgeInsets.zero,
              color: colorScheme.surface,
              shape: cardShape,
              child: Column(
                children: [
                  ListTile(
                    leading: Icon(LucideIcons.fileBadge,
                        color: colorScheme.primary),
                    title: const Text('应用备案号',
                        style: TextStyle(fontWeight: FontWeight.w500)),
                    subtitle: Text(
                      _Compliance.appRecord,
                      style: TextStyle(color: theme.hintColor),
                    ),
                    trailing: Icon(Icons.copy, size: 18, color: theme.hintColor),
                    onTap: () =>
                        _copyToClipboard(_Compliance.appRecord, '应用备案号'),
                  ),
                  Divider(
                    height: 1,
                    indent: 56,
                    color: colorScheme.outlineVariant.withValues(alpha: 0.3),
                  ),
                  ListTile(
                    leading:
                        Icon(LucideIcons.globe2, color: colorScheme.primary),
                    title: const Text('ICP 备案号',
                        style: TextStyle(fontWeight: FontWeight.w500)),
                    subtitle: Text(
                      _Compliance.icp,
                      style: TextStyle(color: theme.hintColor),
                    ),
                    trailing: Icon(Icons.copy, size: 18, color: theme.hintColor),
                    onTap: () => _copyToClipboard(_Compliance.icp, 'ICP 备案号'),
                  ),
                  Divider(
                    height: 1,
                    indent: 56,
                    color: colorScheme.outlineVariant.withValues(alpha: 0.3),
                  ),
                  ListTile(
                    leading: Icon(LucideIcons.copyright,
                        color: colorScheme.primary),
                    title: const Text('软件著作权',
                        style: TextStyle(fontWeight: FontWeight.w500)),
                    subtitle: Text(
                      _Compliance.copyrightNo,
                      style: TextStyle(color: theme.hintColor),
                    ),
                    trailing: Icon(Icons.copy, size: 18, color: theme.hintColor),
                    onTap: () =>
                        _copyToClipboard(_Compliance.copyrightNo, '软件著作权'),
                  ),
                  Divider(
                    height: 1,
                    indent: 56,
                    color: colorScheme.outlineVariant.withValues(alpha: 0.3),
                  ),
                  ListTile(
                    leading:
                        Icon(LucideIcons.package, color: colorScheme.primary),
                    title: const Text('第三方 SDK 与开源组件',
                        style: TextStyle(fontWeight: FontWeight.w500)),
                    trailing:
                        const Icon(Icons.chevron_right, color: Colors.grey),
                    onTap: _showSdkSheet,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // 5. 相关链接
            Card(
              elevation: 0,
              margin: EdgeInsets.zero,
              color: colorScheme.surface,
              shape: cardShape,
              child: Column(
                children: [
                  ListTile(
                    leading:
                        Icon(LucideIcons.github, color: colorScheme.primary),
                    title: const Text('开源仓库',
                        style: TextStyle(fontWeight: FontWeight.w500)),
                    subtitle: Text(
                      'GitHub Repository',
                      style: TextStyle(color: theme.hintColor),
                    ),
                    trailing:
                        const Icon(Icons.chevron_right, color: Colors.grey),
                    onTap: () => _launchUrl(_Links.repo),
                  ),
                  Divider(
                    height: 1,
                    indent: 56,
                    color: colorScheme.outlineVariant.withValues(alpha: 0.3),
                  ),
                  ListTile(
                    leading: Icon(LucideIcons.globe, color: colorScheme.primary),
                    title: const Text('官方网站',
                        style: TextStyle(fontWeight: FontWeight.w500)),
                    trailing:
                        const Icon(Icons.chevron_right, color: Colors.grey),
                    onTap: () => _launchUrl(_Links.official),
                  ),
                  Divider(
                    height: 1,
                    indent: 56,
                    color: colorScheme.outlineVariant.withValues(alpha: 0.3),
                  ),
                  ListTile(
                    leading:
                        Icon(LucideIcons.fileText, color: colorScheme.primary),
                    title: const Text('用户协议',
                        style: TextStyle(fontWeight: FontWeight.w500)),
                    trailing:
                        const Icon(Icons.chevron_right, color: Colors.grey),
                    onTap: () => _showPolicySheet('用户协议', _termsText),
                  ),
                  Divider(
                    height: 1,
                    indent: 56,
                    color: colorScheme.outlineVariant.withValues(alpha: 0.3),
                  ),
                  ListTile(
                    leading:
                        Icon(LucideIcons.shield, color: colorScheme.primary),
                    title: const Text('隐私政策',
                        style: TextStyle(fontWeight: FontWeight.w500)),
                    trailing:
                        const Icon(Icons.chevron_right, color: Colors.grey),
                    onTap: () => _showPolicySheet('隐私政策', _privacyText),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 48),

            // 6. 底部版权与致谢
            Text(
              'Copyright © ${DateTime.now().year} 小白云盘\n'
              '匠心打磨 · 安全存储\n'
              'All Rights Reserved.',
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
        border: Border.all(
          color: theme.colorScheme.primary.withValues(alpha: 0.15),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: theme.colorScheme.primary),
          const SizedBox(width: 6),
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.primary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
