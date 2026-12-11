import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:provider/provider.dart';

import '../../services/native_content_reader.dart';
import '../providers/file_manager_provider.dart';
import '../providers/navigation_provider.dart';
import '../providers/upload_manager_provider.dart';
import 'custom_file_picker.dart';
import 'glassmorphism_container.dart';
import 'toast_helper.dart';

enum _PickerSource { custom, system }

void showUploadDialog(BuildContext context) {
  showGeneralDialog(
    context: context,
    barrierDismissible: true,
    barrierLabel: '上传',
    barrierColor: Colors.black38,
    transitionDuration: const Duration(milliseconds: 250),
    transitionBuilder: (context, animation, secondaryAnimation, child) {
      final scaleAnim = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
      ).drive(Tween(begin: 0.92, end: 1.0));
      final fadeAnim = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOut,
      ).drive(Tween(begin: 0.0, end: 1.0));
      return ScaleTransition(
        scale: scaleAnim,
        child: FadeTransition(opacity: fadeAnim, child: child),
      );
    },
    pageBuilder: (context, animation, secondaryAnimation) =>
        const _UploadDialogContent(),
  );
}

Future<void> pickAndUploadFiles(
  BuildContext context,
  FileType type, {
  bool closeDialog = false,
}) async {
  try {
    final uploadManager = Provider.of<UploadManagerProvider>(
      context,
      listen: false,
    );
    final fileManager = Provider.of<FileManagerProvider>(
      context,
      listen: false,
    );

    if (Platform.isAndroid) {
      final files = await NativeContentReader.instance.pickFiles(
        type: _nativePickerType(type),
        allowMultiple: true,
      );

      if (closeDialog && context.mounted) {
        Navigator.of(context).pop();
      }

      if (!context.mounted) return;
      if (files.isEmpty) {
        ToastHelper.warning('未选择文件');
        return;
      }

      uploadManager.markShouldShowDialog();
      await uploadManager.startUploadNativeFiles(
        files,
        fileManager.currentPath,
      );

      if (context.mounted) {
        ToastHelper.info('上传已开始，查看任务页');
      }
      return;
    }

    final result = await FilePicker.platform.pickFiles(
      type: type,
      allowMultiple: true,
    );

    if (closeDialog && context.mounted) {
      Navigator.of(context).pop();
    }

    if (!context.mounted) return;
    if (result == null || result.files.isEmpty) {
      ToastHelper.warning('未选择文件');
      return;
    }

    uploadManager.markShouldShowDialog();
    await uploadManager.startUploadPlatformFiles(
      result.files,
      fileManager.currentPath,
    );

    if (context.mounted) {
      ToastHelper.info('上传已开始，查看任务页');
    }
  } catch (e) {
    if (!context.mounted) return;
    ToastHelper.failure('选择文件失败: $e');
  }
}

Future<void> pickAndUploadFolder(
  BuildContext context, {
  bool closeDialog = false,
}) async {
  if (!Platform.isWindows && !Platform.isLinux && !Platform.isMacOS) {
    ToastHelper.warning('文件夹上传仅支持桌面端');
    return;
  }

  try {
    final uploadManager = Provider.of<UploadManagerProvider>(
      context,
      listen: false,
    );
    final fileManager = Provider.of<FileManagerProvider>(
      context,
      listen: false,
    );

    final directoryPath = await FilePicker.platform.getDirectoryPath(
      dialogTitle: '选择要上传的文件夹',
    );

    if (closeDialog && context.mounted) {
      Navigator.of(context).pop();
    }

    if (!context.mounted) return;
    if (directoryPath == null || directoryPath.trim().isEmpty) {
      ToastHelper.warning('未选择文件夹');
      return;
    }

    uploadManager.markShouldShowDialog();
    final result = await uploadManager.startUploadDirectory(
      Directory(directoryPath),
      fileManager.currentPath,
    );

    unawaited(fileManager.loadFiles(refresh: true));

    if (context.mounted) {
      if (result.isEmpty) {
        ToastHelper.warning('所选文件夹为空或不可读取');
      } else {
        ToastHelper.info(
          '文件夹上传已开始：${result.queuedFiles} 个文件，${result.ensuredFolders} 个文件夹',
        );
      }
    }
  } catch (e) {
    if (!context.mounted) return;
    ToastHelper.failure('选择文件夹失败: $e');
  }
}

Future<void> pickAndUploadByCustomPicker(
  BuildContext context,
  CustomPickerCategory category, {
  bool closeDialog = true,
}) async {
  if (Platform.isIOS) {
    await pickAndUploadFiles(
      context,
      _fileTypeFor(category),
      closeDialog: closeDialog,
    );
    return;
  }

  try {
    final picked = await showCustomFilePicker(context, category);
    if (picked == null || picked.isEmpty) return;

    if (closeDialog && context.mounted) {
      Navigator.of(context).pop();
    }

    if (!context.mounted) return;

    final uploadManager = Provider.of<UploadManagerProvider>(
      context,
      listen: false,
    );
    final fileManager = Provider.of<FileManagerProvider>(
      context,
      listen: false,
    );

    uploadManager.markShouldShowDialog();

    if (Platform.isAndroid) {
      await uploadManager.startUploadNativeFiles(
        picked,
        fileManager.currentPath,
      );
    } else {
      final platformFiles = picked
          .map((e) => PlatformFile(
                name: e.name,
                size: e.size,
                path: e.uri,
              ))
          .toList(growable: false);
      await uploadManager.startUploadPlatformFiles(
        platformFiles,
        fileManager.currentPath,
      );
    }

    if (context.mounted) {
      ToastHelper.info('上传已开始，查看任务页');
    }
  } catch (e) {
    if (!context.mounted) return;
    ToastHelper.failure('选择文件失败: $e');
  }
}

FileType _fileTypeFor(CustomPickerCategory category) {
  switch (category) {
    case CustomPickerCategory.image:
      return FileType.image;
    case CustomPickerCategory.video:
      return FileType.video;
    case CustomPickerCategory.audio:
      return FileType.audio;
    case CustomPickerCategory.apk:
    case CustomPickerCategory.other:
      return FileType.any;
  }
}

String _nativePickerType(FileType type) {
  switch (type) {
    case FileType.image:
      return 'image';
    case FileType.video:
      return 'video';
    case FileType.audio:
      return 'audio';
    default:
      return 'any';
  }
}

class _UploadDialogContent extends StatefulWidget {
  const _UploadDialogContent();

  @override
  State<_UploadDialogContent> createState() => _UploadDialogContentState();
}

class _UploadDialogContentState extends State<_UploadDialogContent> {
  _PickerSource _source = _PickerSource.custom;

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;
    final dialogWidth = screenWidth >= 600 ? 440.0 : screenWidth - 40.0;

    return Center(
      child: SizedBox(
        width: dialogWidth,
        child: GlassmorphismContainer(
          borderRadius: 16,
          sigmaX: 20,
          sigmaY: 20,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Material(
              color: Colors.transparent,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _buildHeader(context),
                  const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                    child: _buildSourceSwitch(context),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 14,
                    ),
                    child: _buildFileSelectionButtons(context),
                  ),
                  const Divider(height: 1),
                  _buildViewTasksButton(context),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 8, 12),
      child: Row(
        children: [
          Icon(LucideIcons.uploadCloud, size: 20, color: theme.hintColor),
          const SizedBox(width: 10),
          Text(
            '上传文件 / 文件夹',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const Spacer(),
          IconButton(
            icon: const Icon(LucideIcons.x, size: 20),
            onPressed: () => Navigator.of(context).pop(),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
          ),
        ],
      ),
    );
  }

  Widget _buildSourceSwitch(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      height: 40,
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(12),
      ),
      padding: const EdgeInsets.all(3),
      child: Row(
        children: [
          _sourceTab(
            context,
            icon: LucideIcons.layoutGrid,
            label: '自建选择器',
            value: _PickerSource.custom,
          ),
          _sourceTab(
            context,
            icon: LucideIcons.smartphone,
            label: '系统选择器',
            value: _PickerSource.system,
          ),
        ],
      ),
    );
  }

  Widget _sourceTab(
    BuildContext context, {
    required IconData icon,
    required String label,
    required _PickerSource value,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    final active = _source == value;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _source = value),
        behavior: HitTestBehavior.opaque,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          decoration: BoxDecoration(
            color: active ? colorScheme.surface : Colors.transparent,
            borderRadius: BorderRadius.circular(9),
            boxShadow: active
                ? [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.06),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ]
                : null,
          ),
          alignment: Alignment.center,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 15,
                color: active
                    ? colorScheme.primary
                    : colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                  color: active
                      ? colorScheme.primary
                      : colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFileSelectionButtons(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDesktop =
        Platform.isWindows || Platform.isLinux || Platform.isMacOS;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildUploadOption(
          context,
          icon: LucideIcons.file,
          label: '上传文件',
          description: _source == _PickerSource.custom
              ? '自建选择器列出常见目录下的所有文件'
              : '调用系统文件选择器（不限类型）',
          color: colorScheme.primary,
          onTap: () => _dispatch(CustomPickerCategory.other, FileType.any),
        ),
        const SizedBox(height: 12),
        _buildUploadOption(
          context,
          icon: LucideIcons.folderOpen,
          label: '上传文件夹',
          description: isDesktop
              ? '保留目录层级上传（系统选择器）'
              : '文件夹上传仅支持 Windows / macOS / Linux',
          color: Colors.teal.shade400,
          onTap: () => pickAndUploadFolder(context, closeDialog: true),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: Divider(
                color:
                    Theme.of(context).dividerColor.withValues(alpha: 0.55),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Text(
                '按类型快速选择',
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).hintColor,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            Expanded(
              child: Divider(
                color:
                    Theme.of(context).dividerColor.withValues(alpha: 0.55),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        _buildUploadOption(
          context,
          icon: LucideIcons.image,
          label: '上传图片',
          description: 'JPG, PNG, GIF, WebP 等',
          color: Colors.purple.shade400,
          onTap: () => _dispatch(CustomPickerCategory.image, FileType.image),
        ),
        const SizedBox(height: 10),
        _buildUploadOption(
          context,
          icon: LucideIcons.video,
          label: '上传视频',
          description: 'MP4, AVI, MKV 等',
          color: Colors.orange.shade400,
          onTap: () => _dispatch(CustomPickerCategory.video, FileType.video),
        ),
        const SizedBox(height: 10),
        _buildUploadOption(
          context,
          icon: LucideIcons.music,
          label: '上传音频',
          description: 'MP3, FLAC, WAV, AAC 等',
          color: Colors.cyan.shade400,
          onTap: () => _dispatch(CustomPickerCategory.audio, FileType.audio),
        ),
        const SizedBox(height: 10),
        _buildUploadOption(
          context,
          icon: LucideIcons.package,
          label: '上传安装包',
          description: 'APK 等安装包文件',
          color: Colors.green.shade400,
          onTap: () => _dispatch(CustomPickerCategory.apk, FileType.any),
        ),
      ],
    );
  }

  void _dispatch(CustomPickerCategory category, FileType type) {
    if (_source == _PickerSource.system) {
      pickAndUploadFiles(context, type, closeDialog: true);
    } else {
      pickAndUploadByCustomPicker(context, category, closeDialog: true);
    }
  }

  Widget _buildUploadOption(
    BuildContext context, {
    required IconData icon,
    required String label,
    required String description,
    required Color color,
    required VoidCallback onTap,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        decoration: BoxDecoration(
          border: Border.all(
            color: isDark
                ? Colors.white.withValues(alpha: 0.1)
                : Colors.black.withValues(alpha: 0.06),
          ),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, size: 20, color: color),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: const TextStyle(
                      fontWeight: FontWeight.w500,
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    description,
                    style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(context).hintColor,
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              LucideIcons.chevronRight,
              size: 18,
              color: Theme.of(context).hintColor,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildViewTasksButton(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: () {
        Navigator.of(context).pop();
        Provider.of<NavigationProvider>(context, listen: false).setIndex(2);
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(LucideIcons.list, size: 18, color: colorScheme.primary),
            const SizedBox(width: 8),
            Text(
              '查看上传任务',
              style: TextStyle(
                fontWeight: FontWeight.w500,
                color: colorScheme.primary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}