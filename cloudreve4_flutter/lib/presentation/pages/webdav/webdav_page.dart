import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:provider/provider.dart';
import '../../../data/models/dav_account_model.dart';
import '../../../data/models/server_model.dart';
import '../../../services/webdav_service.dart';
import '../../../services/storage_service.dart';
import '../../providers/auth_provider.dart';
import '../../widgets/toast_helper.dart';

class WebdavPage extends StatefulWidget {
  const WebdavPage({super.key});

  @override
  State<WebdavPage> createState() => _WebdavPageState();
}

class _WebdavPageState extends State<WebdavPage> {
  List<DavAccountModel> _accounts = [];
  bool _isLoading = false;
  String? _errorMessage;

  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadAccounts();
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      backgroundColor: theme.colorScheme.surface,
      appBar: AppBar(
        title: const Text('WebDAV', style: TextStyle(fontWeight: FontWeight.w600)),
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        actions: [
          IconButton(
            icon: const Icon(LucideIcons.refreshCw, size: 20),
            onPressed: () => _loadAccounts(),
            tooltip: '刷新',
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Column(
        children: [
          _buildSearchBar(),
          Expanded(child: _buildBody()),
        ],
      ),
      floatingActionButton: LayoutBuilder(
        builder: (context, constraints) {
          final isDesktop = constraints.maxWidth >= 800;
          if (isDesktop) return const SizedBox.shrink();
          return Padding(
            // 避让悬浮底栏
            padding: EdgeInsets.only(
              bottom: MediaQuery.paddingOf(context).bottom + 16,
              right: 4,
            ),
            child: FloatingActionButton.extended(
              onPressed: () => _showCreateDialog(context),
              backgroundColor: theme.colorScheme.primary,
              foregroundColor: theme.colorScheme.onPrimary,
              elevation: 0,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
              label: const Text('添加账户', style: TextStyle(fontWeight: FontWeight.w600)),
              icon: const Icon(LucideIcons.plus, size: 20),
            ),
          );
        },
      ),
    );
  }

  Widget _buildSearchBar() {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: SizedBox(
        height: 44,
        child: TextField(
          controller: _searchController,
          decoration: InputDecoration(
            hintText: '搜索 WebDAV 账户...',
            hintStyle: TextStyle(color: theme.hintColor, fontSize: 14),
            prefixIcon: Icon(LucideIcons.search, size: 20, color: theme.hintColor),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(22),
              borderSide: BorderSide.none,
            ),
            filled: true,
            fillColor: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
            contentPadding: const EdgeInsets.symmetric(vertical: 0),
            isDense: true,
          ),
          style: const TextStyle(fontSize: 14),
          onChanged: (value) {
            _searchQuery = value.toLowerCase();
            setState(() {});
          },
        ),
      ),
    );
  }

  Widget _buildBody() {
    final filteredAccounts = _searchQuery.isEmpty
        ? _accounts
        : _accounts
            .where((a) =>
                a.name.toLowerCase().contains(_searchQuery) ||
                a.uri.toLowerCase().contains(_searchQuery))
            .toList();

    if (_isLoading && _accounts.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_errorMessage != null) return _buildErrorState();
    if (filteredAccounts.isEmpty) {
      return _searchQuery.isEmpty ? _buildEmptyState() : _buildNoSearchResult();
    }

    return RefreshIndicator(
      onRefresh: () => _loadAccounts(),
      color: Theme.of(context).colorScheme.primary,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isDesktop = constraints.maxWidth >= 800;
          return isDesktop
              ? _buildDesktopLayout(filteredAccounts)
              : _buildMobileLayout(filteredAccounts);
        },
      ),
    );
  }

  // ─── 桌面端布局 ───

  Widget _buildDesktopLayout(List<DavAccountModel> accounts) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    
    return SingleChildScrollView(
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        top: 8,
        bottom: MediaQuery.paddingOf(context).bottom + 24,
      ),
      child: Column(
        children: [
          SizedBox(
            width: double.infinity,
            child: Card(
              elevation: 0,
              margin: EdgeInsets.zero,
              color: colorScheme.surface,
              clipBehavior: Clip.antiAlias,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(
                  color: colorScheme.outlineVariant.withValues(alpha: 0.4),
                  width: 1,
                ),
              ),
              child: DataTable(
                headingRowColor:
                    WidgetStateProperty.all(colorScheme.surfaceContainerHighest.withValues(alpha: 0.5)),
                columnSpacing: 24,
                horizontalMargin: 20,
                columns: const [
                  DataColumn(label: Text('名称', style: TextStyle(fontWeight: FontWeight.bold))),
                  DataColumn(label: Text('URI', style: TextStyle(fontWeight: FontWeight.bold))),
                  DataColumn(label: Text('密码', style: TextStyle(fontWeight: FontWeight.bold))),
                  DataColumn(label: Text('创建时间', style: TextStyle(fontWeight: FontWeight.bold))),
                  DataColumn(label: Text('操作', style: TextStyle(fontWeight: FontWeight.bold))),
                ],
                rows: accounts.map((account) {
                  return DataRow(
                    cells: [
                      DataCell(
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 200),
                          child: Row(
                            children: [
                              _buildAccountIcon(colorScheme, size: 18),
                              const SizedBox(width: 12),
                              Expanded(child: Text(account.name, overflow: TextOverflow.ellipsis)),
                            ],
                          ),
                        ),
                      ),
                      DataCell(Text(account.uri, style: const TextStyle(fontSize: 12))),
                      DataCell(Text(_maskPassword(account.password),
                          style: const TextStyle(fontFamily: 'monospace', fontSize: 12))),
                      DataCell(Text(_formatDate(account.createdAt), style: const TextStyle(fontSize: 12))),
                      DataCell(
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _buildActionButton(
                              icon: LucideIcons.copy,
                              tooltip: '复制凭据',
                              onPressed: () => _copyCredentials(context, account),
                            ),
                            _buildActionButton(
                              icon: LucideIcons.pencil,
                              tooltip: '编辑',
                              onPressed: () => _showEditDialog(context, account),
                            ),
                            _buildActionButton(
                              icon: LucideIcons.trash2,
                              tooltip: '删除',
                              color: colorScheme.error,
                              onPressed: () => _showDeleteDialog(context, account),
                            ),
                          ],
                        ),
                      ),
                    ],
                  );
                }).toList(),
              ),
            ),
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: () => _showCreateDialog(context),
            icon: const Icon(LucideIcons.plus, size: 18),
            label: const Text('添加账户'),
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
            ),
          ),
          const SizedBox(height: 32),
        ],
      ),
    );
  }

  // ─── 移动端布局 ───

  Widget _buildMobileLayout(List<DavAccountModel> accounts) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    
    return ListView.builder(
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        top: 8,
        bottom: MediaQuery.paddingOf(context).bottom + 24,
      ),
      itemCount: accounts.length,
      itemBuilder: (context, index) {
        final account = accounts[index];
        return Container(
          margin: const EdgeInsets.only(bottom: 10),
          decoration: BoxDecoration(
            color: colorScheme.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: colorScheme.outlineVariant.withValues(alpha: 0.4),
              width: 1,
            ),
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => _showMobileActionMenu(account),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Row(
                  children: [
                    _buildAccountIcon(colorScheme),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            account.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyLarge?.copyWith(
                              fontWeight: FontWeight.w600,
                              fontSize: 15,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${account.uri}  ·  ${_maskPassword(account.password)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.hintColor,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(LucideIcons.moreVertical, size: 20),
                      onPressed: () => _showMobileActionMenu(account),
                      color: theme.hintColor,
                      style: IconButton.styleFrom(
                        padding: EdgeInsets.zero,
                        minimumSize: const Size(36, 36),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  // ─── 账户图标 ───

  Widget _buildAccountIcon(ColorScheme colorScheme, {double size = 18}) {
    return Container(
      width: 38,
      height: 38,
      decoration: BoxDecoration(
        color: colorScheme.primaryContainer.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(LucideIcons.cloud, color: colorScheme.primary, size: size),
    );
  }

  // ─── 桌面端操作按钮 ───

  Widget _buildActionButton({
    required IconData icon,
    required String tooltip,
    Color? color,
    required VoidCallback onPressed,
  }) {
    return IconButton(
      icon: Icon(icon, size: 18, color: color),
      onPressed: onPressed,
      tooltip: tooltip,
      style: IconButton.styleFrom(
        padding: const EdgeInsets.all(6),
        minimumSize: const Size(32, 32),
      ),
    );
  }

  String _maskPassword(String password) {
    if (password.length <= 4) return '••••';
    return '••••${password.substring(password.length - 4)}';
  }

  String _formatDate(DateTime date) {
    final now = DateTime.now();
    final diff = now.difference(date);
    if (diff.inDays == 0) return '今天';
    if (diff.inDays == 1) return '昨天';
    if (diff.inDays < 7) return '${diff.inDays} 天前';
    return '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
  }

  // ─── 移动端菜单 ───

  void _showMobileActionMenu(DavAccountModel account) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    showModalBottomSheet(
      context: context,
      backgroundColor: colorScheme.surface,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 8),
            Container(
              width: 32,
              height: 4,
              decoration: BoxDecoration(
                color: colorScheme.outlineVariant,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 8),
            ListTile(
              leading: const Icon(LucideIcons.copy),
              title: const Text('复制凭据'),
              onTap: () {
                Navigator.pop(context);
                _copyCredentials(this.context, account);
              },
            ),
            ListTile(
              leading: const Icon(LucideIcons.pencil),
              title: const Text('编辑账户'),
              onTap: () {
                Navigator.pop(context);
                _showEditDialog(this.context, account);
              },
            ),
            ListTile(
              leading: Icon(LucideIcons.trash2, color: colorScheme.error),
              title: Text('删除账户', style: TextStyle(color: colorScheme.error)),
              onTap: () {
                Navigator.pop(context);
                _showDeleteDialog(this.context, account);
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  // ─── 空状态 / 错误状态 ───

  Widget _buildEmptyState() {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                shape: BoxShape.circle,
              ),
              child: Icon(LucideIcons.cloud, size: 48, color: theme.colorScheme.outline),
            ),
            const SizedBox(height: 16),
            Text('暂无 WebDAV 账户', style: TextStyle(color: theme.colorScheme.onSurface, fontWeight: FontWeight.w500)),
            const SizedBox(height: 8),
            Text('点击下方按钮添加账户',
                style: TextStyle(fontSize: 13, color: theme.hintColor)),
          ],
        ),
      ),
    );
  }

  Widget _buildNoSearchResult() {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                shape: BoxShape.circle,
              ),
              child: Icon(LucideIcons.searchX, size: 48, color: theme.colorScheme.outline),
            ),
            const SizedBox(height: 16),
            Text('没有找到 "$_searchQuery"', style: TextStyle(color: theme.hintColor)),
          ],
        ),
      ),
    );
  }

  Widget _buildErrorState() {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: theme.colorScheme.error.withValues(alpha: 0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(LucideIcons.alertCircle, size: 48, color: theme.colorScheme.error),
            ),
            const SizedBox(height: 16),
            Text('加载失败', style: TextStyle(color: theme.hintColor)),
            const SizedBox(height: 8),
            Text(_errorMessage ?? '未知错误',
                style: TextStyle(fontSize: 12, color: theme.hintColor)),
            const SizedBox(height: 24),
            FilledButton.icon(
              icon: const Icon(LucideIcons.refreshCw, size: 18),
              label: const Text('重试'),
              onPressed: _loadAccounts,
              style: FilledButton.styleFrom(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ─── 数据操作 ───

  Future<void> _loadAccounts() async {
    if (!mounted) return;
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final response = await WebdavService().listAccounts(pageSize: 50);
      final accountsData = response as Map<String, dynamic>?;
      final accountsList = accountsData?['accounts'] as List<dynamic>? ?? [];
      final accounts = accountsList
          .map((a) => DavAccountModel.fromJson(a as Map<String, dynamic>))
          .toList();

      if (!mounted) return;
      setState(() {
        _accounts = accounts;
        _isLoading = false;
      });
      ToastHelper.success('刷新成功');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = e.toString();
      });
      ToastHelper.failure('刷新失败: $e');
    }
  }

  void _copyCredentials(BuildContext context, DavAccountModel account) async {
    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    final username = authProvider.user?.email ?? account.id;

    final storageService = StorageService.instance;
    final servers = await storageService.servers;
    final lastLabel = await storageService.lastSelectedServerLabel;

    String davUrl = account.uri;
    if (lastLabel != null) {
      final currentServer = servers.firstWhere(
        (s) => s.label == lastLabel,
        orElse: () => ServerModel(label: '', baseUrl: ''),
      );
      if (currentServer.baseUrl.isNotEmpty) {
        final cleanBaseUrl = currentServer.baseUrl.replaceAll(RegExp(r'/api/v4/?$'), '');
        davUrl = '$cleanBaseUrl/dav';
      }
    }

    final credentials = '地址: $davUrl\n用户: $username\n密码: ${account.password}';
    Clipboard.setData(ClipboardData(text: credentials));
    if (mounted) ToastHelper.success('凭据已复制到剪贴板');
  }

  // ─── 公共输入框样式 ───
  InputDecoration _dialogInputDecoration(String label, String hint, IconData icon) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      prefixIcon: Icon(icon, size: 20),
      filled: true,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide.none,
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    );
  }

  Future<void> _showCreateDialog(BuildContext context) async {
    final nameController = TextEditingController();
    final uriController = TextEditingController();
    final proxyController = TextEditingController(text: 'false');
    final readonlyController = TextEditingController(text: 'false');

    final created = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('添加 WebDAV 账户'),
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameController,
                decoration: _dialogInputDecoration('名称', '请输入备注名称', LucideIcons.tag),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: uriController,
                decoration: _dialogInputDecoration('URI', '/ or /folder', LucideIcons.link),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: proxyController,
                      decoration: _dialogInputDecoration('反向代理', 'true/false', LucideIcons.arrowLeftRight),
                      keyboardType: TextInputType.text,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: readonlyController,
                      decoration: _dialogInputDecoration('只读', 'true/false', LucideIcons.eyeOff),
                      keyboardType: TextInputType.text,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            ),
            child: const Text('创建'),
          ),
        ],
      ),
    );

    if (!mounted) return;
    if (created == true) {
      final name = nameController.text.trim();
      String uri = uriController.text.trim();
      final proxy = proxyController.text.trim().toLowerCase() == 'true';
      final readonly = readonlyController.text.trim().toLowerCase() == 'true';

      if (name.isEmpty || uri.isEmpty) {
        ToastHelper.error('请填写名称和URI');
        return;
      }

      setState(() => _isLoading = true);
      try {
        final account = await WebdavService().createAccount(
          uri: 'cloudreve://my$uri',
          name: name,
          proxy: proxy,
          readonly: readonly,
        );
        if (!mounted) return;
        setState(() {
          _accounts.add(account);
          _isLoading = false;
        });
        ToastHelper.success('创建成功');
      } catch (e) {
        if (!mounted) return;
        setState(() => _isLoading = false);
        ToastHelper.failure('创建失败: $e');
      }
    }
  }

  Future<void> _showEditDialog(BuildContext context, DavAccountModel account) async {
    final nameController = TextEditingController(text: account.name);
    final uriController = TextEditingController(text: account.uri);

    final updated = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('编辑 WebDAV 账户'),
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameController,
                decoration: _dialogInputDecoration('名称', '请输入备注名称', LucideIcons.tag),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: uriController,
                decoration: _dialogInputDecoration('URI', 'cloudreve://my', LucideIcons.link),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            ),
            child: const Text('保存'),
          ),
        ],
      ),
    );

    if (!mounted) return;
    if (updated == true) {
      final name = nameController.text.trim();
      final uri = uriController.text.trim();
      if (name.isEmpty || uri.isEmpty) {
        ToastHelper.error('请填写名称和URI');
        return;
      }

      setState(() => _isLoading = true);
      try {
        await WebdavService().updateAccount(id: account.id, name: name, uri: uri);
        if (!mounted) return;
        setState(() {
          final index = _accounts.indexWhere((a) => a.id == account.id);
          if (index != -1) {
            _accounts[index] = account.copyWith(name: name, uri: uri);
          }
          _isLoading = false;
        });
        ToastHelper.success('更新成功');
      } catch (e) {
        if (!mounted) return;
        setState(() => _isLoading = false);
        ToastHelper.failure('更新失败: $e');
      }
    }
  }

  Future<void> _showDeleteDialog(BuildContext context, DavAccountModel account) async {
    final colorScheme = Theme.of(context).colorScheme;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('删除账户'),
        content: Text('确定要删除 WebDAV 账户 "${account.name}" 吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: colorScheme.error,
              foregroundColor: colorScheme.onError,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            ),
            child: const Text('删除'),
          ),
        ],
      ),
    );

    if (!mounted) return;
    if (confirmed == true) {
      setState(() => _isLoading = true);
      try {
        await WebdavService().deleteAccount(account.id);
        if (!mounted) return;
        setState(() {
          _accounts.removeWhere((a) => a.id == account.id);
          _isLoading = false;
        });
        ToastHelper.success('删除成功');
      } catch (e) {
        if (!mounted) return;
        setState(() => _isLoading = false);
        ToastHelper.failure('删除失败: $e');
      }
    }
  }
}

extension DavAccountModelExtension on DavAccountModel {
  DavAccountModel copyWith({
    String? name,
    String? uri,
    DateTime? createdAt,
    String? password,
    String? options,
  }) {
    return DavAccountModel(
      id: id,
      createdAt: createdAt ?? this.createdAt,
      name: name ?? this.name,
      uri: uri ?? this.uri,
      password: password ?? this.password,
      options: options ?? this.options,
    );
  }
}