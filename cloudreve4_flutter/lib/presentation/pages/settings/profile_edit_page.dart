import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:image_picker/image_picker.dart';
import '../../../data/models/user_model.dart';
import '../../../services/user_setting_service.dart';
import '../../providers/auth_provider.dart';
import '../../providers/user_setting_provider.dart';
import '../../widgets/toast_helper.dart';
import '../../widgets/desktop_constrained.dart';
import '../../widgets/user_avatar.dart';

/// 个人资料编辑页
class ProfileEditPage extends StatefulWidget {
  const ProfileEditPage({super.key});

  @override
  State<ProfileEditPage> createState() => _ProfileEditPageState();
}

class _ProfileEditPageState extends State<ProfileEditPage> {
  bool _isUploadingAvatar = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final auth = context.watch<AuthProvider>();
    final user = auth.user;

    return Scaffold(
      backgroundColor: theme.colorScheme.surface,
      appBar: AppBar(
        title: const Text('个人资料', style: TextStyle(fontWeight: FontWeight.w600)),
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      body: DesktopConstrained(
        child: ListView(
          // 避让底部安全区
          padding: EdgeInsets.only(
            top: 24,
            bottom: MediaQuery.paddingOf(context).bottom + 24,
          ),
          children: [
            _buildAvatarSection(context, user),
            const SizedBox(height: 32),
            
            // 将信息项统一包裹在一个卡片中
            Card(
              elevation: 0,
              margin: const EdgeInsets.symmetric(horizontal: 16),
              color: theme.colorScheme.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(color: theme.colorScheme.outlineVariant.withValues(alpha: 0.4)),
              ),
              child: Column(
                children: [
                  _buildInfoTile(
                    context,
                    icon: Icons.badge_outlined,
                    title: '昵称',
                    value: user?.nickname ?? '',
                    onTap: () => _showEditNickDialog(context, user),
                  ),
                  Divider(height: 1, indent: 56, color: theme.colorScheme.outlineVariant.withValues(alpha: 0.3)),
                  _buildInfoTile(
                    context,
                    icon: Icons.email_outlined,
                    title: '邮箱',
                    value: user?.email ?? '',
                    onTap: null, // 邮箱不可修改
                  ),
                  Divider(height: 1, indent: 56, color: theme.colorScheme.outlineVariant.withValues(alpha: 0.3)),
                  _buildInfoTile(
                    context,
                    icon: Icons.group_outlined,
                    title: '用户组',
                    value: user?.group?.name ?? '',
                    onTap: null,
                  ),
                  Divider(height: 1, indent: 56, color: theme.colorScheme.outlineVariant.withValues(alpha: 0.3)),
                  _buildInfoTile(
                    context,
                    icon: Icons.calendar_today_outlined,
                    title: '注册时间',
                    value: _formatDate(user?.createdAt),
                    onTap: null,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAvatarSection(BuildContext context, UserModel? user) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Center(
      child: Stack(
        children: [
          _buildAvatar(context, user, 80),
          Positioned(
            right: 0,
            bottom: 0,
            child: Container(
              decoration: BoxDecoration(
                color: colorScheme.primary,
                shape: BoxShape.circle,
                border: Border.all(color: colorScheme.surface, width: 3),
                boxShadow: [
                  BoxShadow(
                    color: colorScheme.primary.withValues(alpha: 0.3),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: _isUploadingAvatar
                  ? Padding(
                      padding: const EdgeInsets.all(6),
                      child: SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: colorScheme.onPrimary,
                        ),
                      ),
                    )
                  : IconButton(
                      icon: Icon(Icons.camera_alt, size: 16, color: colorScheme.onPrimary),
                      onPressed: _showAvatarOptions,
                      padding: const EdgeInsets.all(6),
                      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                    ),
            ),
          ),
        ],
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

  Widget _buildInfoTile(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String value,
    VoidCallback? onTap,
  }) {
    final theme = Theme.of(context);
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      leading: Icon(icon, color: theme.colorScheme.primary),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w500)),
      subtitle: Text(value, style: TextStyle(color: theme.hintColor, fontSize: 13)),
      trailing: onTap != null ? const Icon(Icons.chevron_right, color: Colors.grey) : null,
      onTap: onTap,
    );
  }

  Future<void> _showAvatarOptions() async {
    final theme = Theme.of(context);
    final result = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: theme.colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 8),
            Container(
              width: 32,
              height: 4,
              decoration: BoxDecoration(
                color: theme.colorScheme.outlineVariant,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 8),
            ListTile(
              leading: const Icon(Icons.photo_library),
              title: const Text('从相册选择'),
              onTap: () => Navigator.of(ctx).pop('gallery'),
            ),
            ListTile(
              leading: const Icon(Icons.camera_alt),
              title: const Text('拍照'),
              onTap: () => Navigator.of(ctx).pop('camera'),
            ),
            ListTile(
              leading: const Icon(Icons.person_outline),
              title: const Text('使用 Gravatar'),
              subtitle: const Text('根据邮箱自动生成头像'),
              onTap: () => Navigator.of(ctx).pop('gravatar'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );

    if (result == null || !mounted) return;

    if (result == 'gravatar') {
      await _resetToGravatar();
    } else {
      final source = result == 'camera' ? ImageSource.camera : ImageSource.gallery;
      await _pickAndUploadAvatar(source);
    }
  }

  Future<void> _pickAndUploadAvatar(ImageSource source) async {
    try {
      final picker = ImagePicker();
      final image = await picker.pickImage(source: source, maxWidth: 512, maxHeight: 512);
      if (image == null || !mounted) return;

      setState(() => _isUploadingAvatar = true);

      final bytes = await image.readAsBytes();
      final service = UserSettingService.instance;
      await service.updateAvatar(bytes);
      if (!mounted) return;
      // 刷新用户信息
      await context.read<AuthProvider>().refreshUser();
      // 清除头像缓存，使其他页面的 UserAvatar 刷新
      if (!mounted) return;
      final userId = context.read<AuthProvider>().user?.id ?? '';
      await UserAvatar.evictCache(userId);

      if (mounted) {
        setState(() => _isUploadingAvatar = false);
        ToastHelper.success('头像已更新');
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isUploadingAvatar = false);
        ToastHelper.failure('上传头像失败: $e');
      }
    }
  }

  Future<void> _resetToGravatar() async {
    try {
      setState(() => _isUploadingAvatar = true);
      final service = UserSettingService.instance;
      await service.updateAvatar(null);
      if (!mounted) return;
      await context.read<AuthProvider>().refreshUser();
      if (!mounted) return;
      // 清除头像缓存，使其他页面的 UserAvatar 刷新
      final userId = context.read<AuthProvider>().user?.id ?? '';
      await UserAvatar.evictCache(userId);

      if (mounted) {
        setState(() => _isUploadingAvatar = false);
        ToastHelper.success('已切换为 Gravatar');
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isUploadingAvatar = false);
        ToastHelper.failure('操作失败: $e');
      }
    }
  }

  Future<void> _showEditNickDialog(BuildContext context, UserModel? user) async {
    final theme = Theme.of(context);
    final controller = TextEditingController(text: user?.nickname ?? '');
    final formKey = GlobalKey<FormState>();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('修改昵称', style: TextStyle(fontWeight: FontWeight.w600)),
        content: Form(
          key: formKey,
          child: TextFormField(
            controller: controller,
            autofocus: true,
            decoration: InputDecoration(
              labelText: '昵称',
              hintText: '请输入新昵称',
              filled: true,
              fillColor: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
            ),
            validator: (v) {
              if (v == null || v.trim().isEmpty) return '昵称不能为空';
              if (v.trim().length > 255) return '昵称不能超过255个字符';
              return null;
            },
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('取消')),
          FilledButton(
            onPressed: () {
              if (formKey.currentState!.validate()) {
                Navigator.of(ctx).pop(true);
              }
            },
            style: FilledButton.styleFrom(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            ),
            child: const Text('确定'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    final newNick = controller.text.trim();
    if (newNick == user?.nickname) return;
    if (!context.mounted) return;
    final success = await context.read<UserSettingProvider>().updateNick(newNick);
    if (!mounted) return;
    if (!context.mounted) return;
    if (success) {
      // 同步刷新 AuthProvider 中的用户信息
      await context.read<AuthProvider>().refreshUser();
      ToastHelper.success('昵称已修改');
    } else {
      ToastHelper.failure('修改昵称失败');
    }
  }

  String _formatDate(DateTime? date) {
    if (date == null) return '';
    return '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
  }
}