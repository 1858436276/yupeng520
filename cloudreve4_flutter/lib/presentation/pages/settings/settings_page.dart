import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:path_provider/path_provider.dart';
import 'package:open_file/open_file.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../data/models/user_model.dart';
import '../../../data/models/user_setting_model.dart';
import '../../../services/user_setting_service.dart';
import '../../providers/auth_provider.dart';
import '../../providers/user_setting_provider.dart';
import '../../widgets/user_avatar.dart';
import '../../widgets/toast_helper.dart';
import '../../widgets/desktop_constrained.dart';
import 'profile_edit_page.dart';
import 'security_settings_page.dart';
import 'file_preferences_page.dart';
import 'app_settings_page.dart';
import 'credit_history_page.dart';
import 'quick_access_settings_page.dart';
import '../../../router/app_router.dart';
import 'package:cloudreve4_flutter/mkw_packager/generated/update_config.dart' as mkw_update;
import 'about_page.dart';
import 'storage_packs_page.dart';

/// 设置主页
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  String _appVersion = '';
  int _currentBuild = 0;
  bool _isCheckingUpdate = false;
  bool _isDownloadingApp = false;

  String? _ignoredVersion;
  static const String _prefKeyIgnoredVersion = 'ignored_app_version';

  // ================= 请替换为您真实的 API 接口 =================
  static const String _apiUrl = 'http://ntnt1.yupeng521.top/733/1.json'; 
  // ==========================================================

  @override
  void initState() {
    super.initState();
    _loadAppVersion();
    _loadIgnoredVersion();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<UserSettingProvider>().loadAll();
    });
  }

  Future<void> _loadAppVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (mounted) {
        setState(() {
          _appVersion = info.version;
          _currentBuild = int.tryParse(info.buildNumber) ?? 0;
        });
      }
    } catch (_) {}
  }

  Future<void> _loadIgnoredVersion() async {
    final prefs = await SharedPreferences.getInstance();
    if (mounted) {
      setState(() {
        _ignoredVersion = prefs.getString(_prefKeyIgnoredVersion);
      });
    }
  }

  Future<void> _refresh() async {
    await context.read<UserSettingProvider>().loadAll();
  }

  // ================= 检测版本更新逻辑 =================
  
  Future<void> _checkUpdate({bool isManual = true}) async {
    if (_isCheckingUpdate) return;
    if (isManual) setState(() => _isCheckingUpdate = true);

    try {
      final response = await Dio().get(
        _apiUrl,
        queryParameters: {'platform': defaultTargetPlatform.name.toLowerCase()},
        options: Options(
          connectTimeout: const Duration(seconds: 10), // 增加超时时间
          receiveTimeout: const Duration(seconds: 10),
          responseType: ResponseType.json,
          headers: {
            // 伪装成浏览器，防止被服务器防火墙（如 Cloudflare）拦截
            'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
            'Accept': 'application/json, text/plain, */*',
          },
        ),
      );

      // 打印原始响应，方便排查
      debugPrint('【更新检测】原始返回: ${response.data}');

      dynamic rawData = response.data;
      Map<String, dynamic> jsonMap;

      // 兼容处理：如果返回的是字符串，手动解析
      if (rawData is String) {
        jsonMap = jsonDecode(rawData) as Map<String, dynamic>;
      } else if (rawData is Map<String, dynamic>) {
        jsonMap = rawData;
      } else {
        throw Exception('未知的响应格式: ${rawData.runtimeType}');
      }

      // 判断业务状态码
      if (jsonMap['code'] != 0) {
        throw Exception('服务端返回异常: ${jsonMap['message'] ?? 'code != 0'}');
      }

      final Map<String, dynamic> data = jsonMap['data'];
      if (data == null) throw Exception('响应中缺少 data 字段');

      // 类型安全提取
      final String latestVersion = data['version']?.toString() ?? _appVersion;
      final int latestBuild = int.tryParse(data['build_number']?.toString() ?? '') ?? _currentBuild;
      final bool forceUpdate = data['force_update'] == true;
      final String updateType = data['update_type']?.toString() ?? 'external';
      final String downloadUrl = data['download_url']?.toString() ?? '';
      final String updateLog = data['changelog']?.toString() ?? '暂无更新说明';

      final hasUpdate = _isNewVersionAvailable(_appVersion, _currentBuild, latestVersion, latestBuild);

      if (hasUpdate) {
        if (!isManual && _ignoredVersion == latestVersion) return;
        
        if (mounted) {
          _showUpdateDialog(
            newVersion: latestVersion,
            log: updateLog,
            url: downloadUrl,
            updateType: updateType,
            forceUpdate: forceUpdate,
          );
        }
      } else {
        if (isManual && mounted) {
          ToastHelper.success('当前已是最新版本 V$_appVersion');
        }
      }
    } catch (e, stackTrace) {
      debugPrint('【更新检测失败】异常信息: $e');
      debugPrint('$stackTrace');
      
      if (isManual && mounted) {
        if (e is DioException) {
          // 网络层错误
          String errorMsg = '网络错误';
          if (e.type == DioExceptionType.connectionTimeout || e.type == DioExceptionType.receiveTimeout) {
            errorMsg = '网络超时，请检查网络连接';
          } else if (e.type == DioExceptionType.badResponse) {
            errorMsg = '服务器拒绝访问 (${e.response?.statusCode})';
          } else if (e.type == DioExceptionType.connectionError) {
            errorMsg = '无法连接服务器，可能被网络防火墙拦截';
          }
          ToastHelper.failure(errorMsg);
        } else {
          // 解析或代码错误
          ToastHelper.failure('检测失败: $e');
        }
      }
    } finally {
      if (isManual && mounted) setState(() => _isCheckingUpdate = false);
    }
  }

  bool _isNewVersionAvailable(String curVer, int curBuild, String srvVer, int srvBuild) {
    if (srvBuild > curBuild) return true;
    if (srvBuild < curBuild) return false;
    
    final v1 = curVer.split('.').map(int.tryParse).whereType<int>().toList();
    final v2 = srvVer.split('.').map(int.tryParse).whereType<int>().toList();
    for (int i = 0; i < 3; i++) {
      final v1Part = i < v1.length ? v1[i] : 0;
      final v2Part = i < v2.length ? v2[i] : 0;
      if (v2Part > v1Part) return true;
      if (v2Part < v1Part) return false;
    }
    return false;
  }

  void _showUpdateDialog({
    required String newVersion,
    required String log,
    required String url,
    required String updateType,
    required bool forceUpdate,
  }) {
    showDialog(
      context: context,
      barrierDismissible: !forceUpdate,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            Icon(Icons.system_update, color: Theme.of(ctx).colorScheme.primary),
            const SizedBox(width: 8),
            const Text('发现新版本'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('最新版本：V$newVersion', style: const TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            Text(log, style: const TextStyle(height: 1.5)),
          ],
        ),
        actions: [
          if (!forceUpdate)
            TextButton(
              onPressed: () async {
                final prefs = await SharedPreferences.getInstance();
                await prefs.setString(_prefKeyIgnoredVersion, newVersion);
                _ignoredVersion = newVersion;
                if (ctx.mounted) Navigator.of(ctx).pop();
              },
              child: const Text('以后再说', style: TextStyle(color: Colors.grey)),
            ),
          FilledButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              _executeUpdate(url, updateType);
            },
            style: FilledButton.styleFrom(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            ),
            child: const Text('立即更新'),
          ),
        ],
      ),
    );
  }

  Future<void> _executeUpdate(String url, String type) async {
    if (type == 'in_app') {
      if (_isDownloadingApp) return;
      
      // 1. 权限申请
      if (Platform.isAndroid) {
        var status = await Permission.requestInstallPackages.status;
        if (status.isDenied) {
          status = await Permission.requestInstallPackages.request();
        }
        if (status.isPermanentlyDenied) {
          ToastHelper.error('请前往设置允许安装未知应用');
          openAppSettings();
          return;
        }
        if (!status.isGranted) {
          ToastHelper.error('未获得安装权限，无法更新');
          return;
        }
      }

      _isDownloadingApp = true;

      // 2. 弹出下载进度
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => PopScope(
          canPop: false,
          child: AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            content: Row(
              children: const [
                CircularProgressIndicator(),
                SizedBox(width: 20),
                Expanded(child: Text('正在下载最新版本，请稍候...')),
              ],
            ),
          ),
        ),
      );

      try {
        Directory? dir = Platform.isAndroid ? await getExternalStorageDirectory() : await getTemporaryDirectory();
        if (dir == null) throw Exception('无法获取存储路径');
        
        String ext = Platform.isAndroid ? '.apk' : (Platform.isWindows ? '.exe' : '.dmg');
        final savePath = '${dir.path}/update_${DateTime.now().millisecondsSinceEpoch}$ext';

        final dio = Dio();
        await dio.download(url, savePath);

        if (mounted) Navigator.of(context).pop(); // 关闭弹窗
        _isDownloadingApp = false;

        // 3. 调起安装
        final result = await OpenFile.open(savePath);
        if (result.type != ResultType.done) {
          ToastHelper.error('无法自动唤起安装程序，文件已保存至: $savePath');
        }
      } catch (e) {
        if (mounted) Navigator.of(context).pop();
        _isDownloadingApp = false;
        ToastHelper.failure('下载失败: $e');
      }
    } else {
      final uri = Uri.tryParse(url);
      if (uri != null) {
        try {
          await launchUrl(uri, mode: LaunchMode.externalApplication);
        } catch (e) {
          ToastHelper.failure('无法打开下载链接');
        }
      }
    }
  }

  // ================= 页面构建 =================

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final auth = context.watch<AuthProvider>();
    final user = auth.user;
    final settingProvider = context.watch<UserSettingProvider>();
    final settings = settingProvider.settings;
    final capacity = settingProvider.capacity;
    final isLoading = settingProvider.isLoading;

    return Scaffold(
      backgroundColor: theme.colorScheme.surface,
      appBar: AppBar(
        title: const Text('设置', style: TextStyle(fontWeight: FontWeight.w600)),
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        actions: [
          if (isLoading)
            const Center(
              child: Padding(
                padding: EdgeInsets.only(right: 16),
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            )
          else
            IconButton(
              icon: const Icon(Icons.refresh),
              onPressed: _refresh,
              tooltip: '刷新',
            ),
          const SizedBox(width: 8),
        ],
      ),
      body: DesktopConstrained(
        child: ListView(
          padding: EdgeInsets.only(
            top: 8,
            bottom: MediaQuery.paddingOf(context).bottom + 24,
          ),
          children: [
            _buildProfileCard(context, user, settings, capacity),
            const SizedBox(height: 8),
            
            _buildSection(
              title: '账户与安全',
              children: [
                _SettingsTile(
                  icon: Icons.person_outline,
                  title: '个人资料',
                  subtitle: '修改昵称、头像',
                  onTap: () => _navigateTo(context, const ProfileEditPage()),
                ),
                _SettingsTile(
                  icon: Icons.security_outlined,
                  title: '安全设置',
                  subtitle: _securitySubtitle(settings),
                  onTap: () => _navigateTo(context, const SecuritySettingsPage()),
                ),
              ],
            ),
            
            _buildSection(
              title: '偏好',
              children: [
                _SettingsTile(
                  icon: Icons.sync_outlined,
                  title: '文件同步',
                  subtitle: '本地与云端文件自动同步',
                  onTap: () => Navigator.of(context).pushNamed(RouteNames.syncSettings),
                ),
                _SettingsTile(
                  icon: Icons.apps_outlined,
                  title: '快捷入口',
                  subtitle: '自定义概览页快捷目录',
                  onTap: () => _navigateTo(context, const QuickAccessSettingsPage()),
                ),
                if (mkw_update.mkwShowUpdateEntry)
                  _SettingsTile(
                    icon: Icons.folder_outlined,
                    title: '文件偏好',
                    subtitle: '版本保留、视图同步、分享可见性',
                    onTap: () => _navigateTo(context, const FilePreferencesPage()),
                  ),
                if (mkw_update.mkwShowUpdateEntry)
                  _SettingsTile(
                    icon: Icons.tune,
                    title: '应用设置',
                    subtitle: '缓存、主题、语言',
                    onTap: () => _navigateTo(context, const AppSettingsPage()),
                  ),
              ],
            ),

            // Pro 功能区域
            if (settings != null) ..._buildProSections(context, settings),

            _buildSection(
              title: '关于',
              children: [
                ListTile(
                  leading: _isCheckingUpdate 
                      ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2))
                      : Icon(Icons.system_update_outlined, color: theme.colorScheme.primary),
                  title: const Text('检测更新', style: TextStyle(fontWeight: FontWeight.w500)),
                  subtitle: Text('当前版本 V$_appVersion${_currentBuild > 0 ? " ($_currentBuild)" : ""}'),
                  trailing: const Icon(Icons.chevron_right, color: Colors.grey),
                  onTap: _isCheckingUpdate ? null : () => _checkUpdate(isManual: true),
                ),
                const Divider(height: 1, indent: 56),
                ListTile(
                  leading: Icon(Icons.info_outline, color: theme.colorScheme.primary),
                  title: const Text('关于小白云盘', style: TextStyle(fontWeight: FontWeight.w500)),
                  subtitle: const Text('开发者、开源协议与合规信息'),
                  trailing: const Icon(Icons.chevron_right, color: Colors.grey),
                  onTap: () => _navigateTo(context, const AboutPage()),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildProSections(BuildContext context, UserSettingModel settings) {
    final sections = <Widget>[];
    final hasStoragePacks = settings.storagePacks.isNotEmpty;
    final hasMembership = settings.groupExpires != null;

    if (hasStoragePacks || hasMembership || settings.credit >= 0) {
      final children = <Widget>[];

      if (hasMembership) {
        children.add(ListTile(
          leading: const Icon(Icons.workspace_premium_outlined),
          title: const Text('会员'),
          subtitle: Text('到期: ${_formatDate(settings.groupExpires!)}'),
          trailing: TextButton(
            onPressed: () => _cancelMembership(context),
            child: Text('取消会员', style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ),
        ));
      }

      if (hasStoragePacks) {
        final totalSize = settings.storagePacks.fold<int>(0, (sum, p) => sum + p.size);
        children.add(ListTile(
          leading: const Icon(Icons.inventory_2_outlined),
          title: const Text('存储包'),
          subtitle: Text('${_formatBytes(totalSize)} · ${settings.storagePacks.length} 个'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => _navigateTo(context, StoragePacksPage(packs: settings.storagePacks)),
        ));
      }

      children.add(ListTile(
        leading: const Icon(Icons.account_balance_wallet_outlined),
        title: const Text('积分'),
        subtitle: Text('${settings.credit} 积分'),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => _navigateTo(context, CreditHistoryPage(currentCredit: settings.credit)),
      ));

      sections.add(_buildSection(title: 'Pro 功能', children: children));
    }

    return sections;
  }

  Widget _buildProfileCard(BuildContext context, UserModel? user, UserSettingModel? settings, UserCapacityModel? capacity) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Card(
      elevation: 0,
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      color: colorScheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: colorScheme.outlineVariant.withValues(alpha: 0.4)),
      ),
      child: InkWell(
        onTap: () => _navigateTo(context, const ProfileEditPage()),
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            children: [
              Row(
                children: [
                  _buildAvatar(context, user, 56),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          user?.nickname ?? '未登录',
                          style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          user?.email ?? '',
                          style: theme.textTheme.bodySmall?.copyWith(color: colorScheme.onSurfaceVariant),
                        ),
                        if (user?.group != null) ...[
                          const SizedBox(height: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: colorScheme.primaryContainer.withValues(alpha: 0.6),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              user!.group!.name,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: colorScheme.primary,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right, color: Colors.grey),
                ],
              ),
              if (capacity != null) ...[
                const SizedBox(height: 20),
                _buildStorageBar(context, capacity),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAvatar(BuildContext context, UserModel? user, double size) {
    return UserAvatar(
      userId: user?.id ?? '',
      email: user?.email,
      displayName: user?.nickname ?? '用户',
      radius: size / 2,
    );
  }

  Widget _buildStorageBar(BuildContext context, UserCapacityModel capacity) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final usedText = _formatBytes(capacity.used);
    final totalText = _formatBytes(capacity.total);
    final percent = capacity.usagePercentage;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('存储空间', style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w500)),
            Text('$usedText / $totalText', style: theme.textTheme.bodySmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
            )),
          ],
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: (percent / 100).clamp(0.0, 1.0),
            minHeight: 6,
            backgroundColor: colorScheme.surfaceContainerHighest,
            valueColor: AlwaysStoppedAnimation<Color>(colorScheme.primary),
          ),
        ),
      ],
    );
  }

  Widget _buildSection({required String title, required List<Widget> children}) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            child: Text(
              title,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.bold,
                color: theme.colorScheme.primary,
              ),
            ),
          ),
          Card(
            elevation: 0,
            margin: const EdgeInsets.symmetric(horizontal: 16),
            color: theme.colorScheme.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: theme.colorScheme.outlineVariant.withValues(alpha: 0.4)),
            ),
            child: Column(children: children),
          ),
        ],
      ),
    );
  }

  String _securitySubtitle(UserSettingModel? settings) {
    if (settings == null) return '';
    final items = <String>[];
    if (settings.twoFaEnabled) items.add('2FA已启用');
    if (settings.passwordless) items.add('无密码登录');
    return items.isEmpty ? '密码、2FA' : items.join('、');
  }

  Future<void> _cancelMembership(BuildContext context) async {
    final theme = Theme.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('取消会员'),
        content: const Text('确定要取消当前会员吗？取消后将失去会员权益。'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('取消')),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: theme.colorScheme.error,
              foregroundColor: theme.colorScheme.onError,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            ),
            child: const Text('确认取消'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await UserSettingService.instance.updateUserSetting(groupExpires: true);
      if (!context.mounted) return;
      await context.read<UserSettingProvider>().loadSettings();
      if (mounted) ToastHelper.success('会员已取消');
    } catch (e) {
      if (mounted) ToastHelper.failure('取消会员失败: $e');
    }
  }

  Future<void> _navigateTo(BuildContext context, Widget page) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
    if (!context.mounted) return;
    if (mounted) {
      context.read<UserSettingProvider>().loadAll();
    }
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  }

  String _formatDate(DateTime date) {
    return '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
  }
}

class _SettingsTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _SettingsTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListTile(
      leading: Icon(icon, color: theme.colorScheme.onSurfaceVariant),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w500)),
      subtitle: Text(subtitle, style: theme.textTheme.bodySmall?.copyWith(color: theme.hintColor)),
      trailing: const Icon(Icons.chevron_right, color: Colors.grey),
      onTap: onTap,
    );
  }
}