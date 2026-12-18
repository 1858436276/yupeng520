import 'package:cloudreve4_flutter/core/utils/date_utils.dart' as date_utils;
import 'package:cloudreve4_flutter/core/utils/file_utils.dart';
import 'package:cloudreve4_flutter/data/models/file_model.dart';
import 'package:cloudreve4_flutter/presentation/widgets/file_operation_dialogs.dart';
import 'package:cloudreve4_flutter/presentation/widgets/folder_picker.dart';
import 'package:cloudreve4_flutter/presentation/widgets/toast_helper.dart';
import 'package:cloudreve4_flutter/services/file_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:provider/provider.dart';
import '../../providers/file_manager_provider.dart';

/// 压缩包内容预览 + 在线解压页面。
///
/// 展示 zip/7z 压缩包内的文件列表，支持勾选部分文件，
/// 选择云盘目标目录后由服务端在线解压（不占本地空间）。
class ArchiveExtractPage extends StatefulWidget {
  final FileModel file;

  const ArchiveExtractPage({super.key, required this.file});

  @override
  State<ArchiveExtractPage> createState() => _ArchiveExtractPageState();
}

class _ArchiveFileEntry {
  final String name;
  final int size;
  final DateTime updatedAt;
  final bool isDirectory;

  const _ArchiveFileEntry({
    required this.name,
    required this.size,
    required this.updatedAt,
    required this.isDirectory,
  });
}

class _ArchiveExtractPageState extends State<ArchiveExtractPage> {
  static const Color _bg = Color(0xFF0D0D16);
  static const Color _cardBg = Color(0xFF15151F);
  static const Color _themeGreen = Color(0xFFA8C65A);

  final _fileService = FileService();

  List<_ArchiveFileEntry> _entries = [];
  bool _isLoading = true;
  String? _errorMessage;
  final Set<String> _selected = {};

  @override
  void initState() {
    super.initState();
    _loadEntries();
  }

  Future<void> _loadEntries() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final response = await _fileService.getArchiveFileList(
        uri: widget.file.path,
      );
      final filesData = response['files'] as List<dynamic>? ?? const [];
      if (!mounted) return;
      setState(() {
        _entries = filesData
            .map(
              (item) => _ArchiveFileEntry(
                name: (item as Map<String, dynamic>)['name']?.toString() ?? '',
                size: _parseSize(item['size']),
                updatedAt:
                    DateTime.tryParse(item['updated_at']?.toString() ?? '') ??
                        DateTime.fromMillisecondsSinceEpoch(0),
                isDirectory: item['is_directory'] == true,
              ),
            )
            .toList();
        _selected.clear();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = '加载压缩包内容失败: $e';
      });
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  int _parseSize(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value) ?? 0;
    return 0;
  }

  void _toggleSelect(String name) {
    setState(() {
      if (!_selected.remove(name)) {
        _selected.add(name);
      }
    });
  }

  void _toggleSelectAll() {
    setState(() {
      if (_selected.length == _entries.length) {
        _selected.clear();
      } else {
        _selected.addAll(_entries.map((e) => e.name));
      }
    });
  }

  Future<void> _extractSelected() async {
    if (_entries.isEmpty) return;

    final fileManager = context.read<FileManagerProvider>();
    final selectedNames = _selected.toList();

    final result = await showDialog<_ExtractDstResult>(
      context: context,
      barrierColor: Colors.black54,
      builder: (ctx) => _ExtractDialog(
        currentPath: fileManager.currentPath,
        selectedCount:
            selectedNames.isEmpty ? _entries.length : selectedNames.length,
        selectedFiles: selectedNames,
      ),
    );

    if (result == null || !mounted) return;

    try {
      final dstUri = result.dstUri;
      await _fileService.extractArchive(
        srcUri: widget.file.path,
        dstUri: dstUri,
        password: result.password.isEmpty ? null : result.password,
        fileMask: selectedNames.isEmpty ? null : selectedNames,
      );
      if (mounted) {
        ToastHelper.success('已创建解压任务，可在任务页查看进度');
      }
    } catch (e) {
      if (mounted) {
        ToastHelper.failure('创建解压任务失败: $e');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final showBottomBar = !_isLoading &&
        _errorMessage == null &&
        _entries.isNotEmpty;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: _bg,
        body: Stack(
          fit: StackFit.expand,
          children: [
            _buildBody(context),
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: _buildTopBar(),
            ),
            if (showBottomBar)
              Align(
                alignment: Alignment.bottomCenter,
                child: _buildBottomBar(),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildTopBar() {
    final topPad = MediaQuery.paddingOf(context).top;

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.black.withValues(alpha: 0.88),
            Colors.transparent,
          ],
        ),
      ),
      padding: EdgeInsets.only(
        top: topPad + 4,
        left: 4,
        right: 16,
        bottom: 12,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          IconButton(
            icon: const Icon(
              Icons.arrow_back_ios_new,
              color: Colors.white,
              size: 20,
            ),
            onPressed: () => Navigator.of(context).pop(),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  widget.file.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    _buildTag('ARCHIVE'),
                    if (!_isLoading && _errorMessage == null) ...[
                      const SizedBox(width: 8),
                      _buildTag('${_entries.length} 项'),
                      if (_selected.isNotEmpty) ...[
                        const SizedBox(width: 8),
                        _buildTag('已选 ${_selected.length}'),
                      ],
                    ],
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTag(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.2),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        text,
        style: const TextStyle(color: Colors.white70, fontSize: 11),
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_isLoading) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 32,
              height: 32,
              child: CircularProgressIndicator(
                strokeWidth: 2.4,
                color: Colors.white70,
              ),
            ),
            const SizedBox(height: 18),
            Text(
              '正在读取压缩包...',
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.6),
                fontSize: 13,
              ),
            ),
          ],
        ),
      );
    }

    if (_errorMessage != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(22),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: 0.06),
                ),
                child: const Icon(
                  Icons.archive_outlined,
                  size: 44,
                  color: Colors.white54,
                ),
              ),
              const SizedBox(height: 22),
              Text(
                _errorMessage!,
                textAlign: TextAlign.center,
                style: TextStyle(
                  height: 1.5,
                  color: Colors.white.withValues(alpha: 0.7),
                ),
              ),
              const SizedBox(height: 26),
              FilledButton.icon(
                onPressed: _loadEntries,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('重试'),
                style: FilledButton.styleFrom(
                  backgroundColor: _themeGreen,
                  foregroundColor: Colors.black,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 26,
                    vertical: 13,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(30),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (_entries.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: 0.06),
              ),
              child: const Icon(
                Icons.archive_outlined,
                size: 44,
                color: Colors.white54,
              ),
            ),
            const SizedBox(height: 18),
            Text(
              '压缩包内没有文件',
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.6),
                fontSize: 13,
              ),
            ),
          ],
        ),
      );
    }

    final topInset = MediaQuery.paddingOf(context).top + 68;
    final bottomInset = MediaQuery.paddingOf(context).bottom + 130;

    return Padding(
      padding: EdgeInsets.only(
        top: topInset,
        bottom: bottomInset,
        left: 12,
        right: 12,
      ),
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: _cardBg,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Colors.white12),
        ),
        child: ListView.separated(
          padding: const EdgeInsets.symmetric(vertical: 6),
          itemCount: _entries.length,
          separatorBuilder: (_, __) => Divider(
            height: 1,
            indent: 56,
            color: Colors.white.withValues(alpha: 0.06),
          ),
          itemBuilder: (context, index) {
            final entry = _entries[index];
            final isSelected = _selected.contains(entry.name);
            final parts = entry.name.split('/');
            final displayName = parts.isNotEmpty ? parts.last : entry.name;

            return ListTile(
              dense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 8),
              onTap: () => _toggleSelect(entry.name),
              leading: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Checkbox(
                    value: isSelected,
                    onChanged: (_) => _toggleSelect(entry.name),
                    activeColor: _themeGreen,
                    checkColor: Colors.black,
                    side: BorderSide(
                      color: Colors.white.withValues(alpha: 0.35),
                      width: 1.4,
                    ),
                  ),
                  Icon(
                    entry.isDirectory
                        ? Icons.folder_outlined
                        : _fileIcon(entry.name),
                    size: 20,
                    color: entry.isDirectory
                        ? const Color(0xFFFFB923)
                        : _themeGreen,
                  ),
                ],
              ),
              title: Text(
                displayName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14,
                  color: Colors.white,
                  fontWeight:
                      entry.isDirectory ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
              subtitle: Padding(
                padding: const EdgeInsets.only(left: 30),
                child: Text(
                  entry.isDirectory
                      ? '文件夹'
                      : '${date_utils.DateUtils.formatFileSize(entry.size)}  ·  ${date_utils.DateUtils.formatDateTime(entry.updatedAt)}',
                  style: TextStyle(
                    fontSize: 12,
                    color: Colors.white.withValues(alpha: 0.55),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildBottomBar() {
    final bottomSafeArea = MediaQuery.paddingOf(context).bottom;
    final allSelected =
        _entries.isNotEmpty && _selected.length == _entries.length;

    return Container(
      margin: EdgeInsets.only(
        left: 16,
        right: 16,
        bottom: 20 + bottomSafeArea,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.white12),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '勾选需要解压的文件 · 支持部分解压',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.6),
                  fontSize: 12,
                ),
              ),
              Text(
                _selected.isEmpty
                    ? '将解压全部 ${_entries.length} 项'
                    : '已选 ${_selected.length} 项',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.6),
                  fontSize: 12,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              _buildPillButton(
                icon: allSelected
                    ? Icons.check_box_outlined
                    : Icons.check_box_outline_blank,
                label: allSelected ? '取消全选' : '全选',
                onTap: _toggleSelectAll,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: GestureDetector(
                  onTap: _extractSelected,
                  child: Container(
                    height: 42,
                    decoration: BoxDecoration(
                      color: _themeGreen,
                      borderRadius: BorderRadius.circular(21),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(
                          Icons.unarchive_rounded,
                          color: Colors.black,
                          size: 18,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            _selected.isEmpty
                                ? '全部解压到云盘'
                                : '解压选中 ${_selected.length} 项',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.black,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPillButton({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 42,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(21),
          border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: Colors.white, size: 16),
            const SizedBox(width: 5),
            Text(
              label,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }

  IconData _fileIcon(String name) {
    if (FileUtils.isArchiveFile(name)) return Icons.archive_outlined;
    if (FileUtils.isImageFile(name)) return Icons.image_outlined;
    if (FileUtils.isDocumentFile(name)) return Icons.description_outlined;
    if (FileUtils.isTextFile(name)) return Icons.article_outlined;
    if (FileUtils.isVideoFile(name)) return Icons.videocam_outlined;
    if (FileUtils.isAudioFile(name)) return Icons.audiotrack_outlined;
    return Icons.insert_drive_file_outlined;
  }
}

class _ExtractDstResult {
  final String dstUri;
  final String password;

  const _ExtractDstResult({required this.dstUri, required this.password});
}

class _ExtractDialog extends StatefulWidget {
  final String currentPath;
  final int selectedCount;
  final List<String> selectedFiles;

  const _ExtractDialog({
    required this.currentPath,
    required this.selectedCount,
    required this.selectedFiles,
  });

  @override
  State<_ExtractDialog> createState() => _ExtractDialogState();
}

class _ExtractDialogState extends State<_ExtractDialog> {
  static const Color _themeGreen = Color(0xFFA8C65A);
  static const Color _cardBg = Color(0xFF15151F);
  static const Color _panelBg = Color(0xFF1D1D28);

  String selectedDst = '';
  bool folderSelected = false;
  final passwordController = TextEditingController();

  @override
  void initState() {
    super.initState();
    selectedDst = widget.currentPath;
  }

  @override
  void dispose() {
    passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDesktop = MediaQuery.of(context).size.width > 600;
    final size = MediaQuery.of(context).size;

    return Theme(
      data: Theme.of(context).copyWith(
        brightness: Brightness.dark,
        colorScheme: ColorScheme.fromSeed(
          seedColor: _themeGreen,
          brightness: Brightness.dark,
        ),
        dividerColor: Colors.white12,
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: Colors.white.withValues(alpha: 0.06),
          hintStyle: TextStyle(color: Colors.white.withValues(alpha: 0.35)),
          labelStyle: TextStyle(color: Colors.white.withValues(alpha: 0.65)),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: Colors.white12),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: Colors.white12),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: _themeGreen, width: 1.4),
          ),
        ),
      ),
      child: Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: EdgeInsets.symmetric(
          horizontal: isDesktop ? 40 : size.width * 0.05,
          vertical: 24,
        ),
        child: Container(
          constraints: BoxConstraints(
            maxWidth: isDesktop ? 520 : size.width * 0.9,
            maxHeight: size.height * 0.82,
          ),
          decoration: BoxDecoration(
            color: _cardBg,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: Colors.white12),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.55),
                blurRadius: 28,
                offset: const Offset(0, 14),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 12, 12),
                child: Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: _themeGreen.withValues(alpha: 0.18),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.unarchive_rounded,
                        color: _themeGreen,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Text(
                        '解压到云盘',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: '关闭',
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(
                        Icons.close_rounded,
                        color: Colors.white54,
                        size: 20,
                      ),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: Colors.white.withValues(alpha: 0.08)),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        widget.selectedFiles.isEmpty
                            ? '将解压压缩包内的全部 ${widget.selectedCount} 个文件'
                            : '将解压选中的 ${widget.selectedFiles.length} 个文件/文件夹',
                        style: TextStyle(
                          fontSize: 13,
                          color: Colors.white.withValues(alpha: 0.65),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        '解压位置',
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.white.withValues(alpha: 0.55),
                          fontWeight: FontWeight.w500,
                          letterSpacing: 0.4,
                        ),
                      ),
                      const SizedBox(height: 8),
                      if (folderSelected)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: _panelBg,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: Colors.white12),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                LucideIcons.folder,
                                size: 18,
                                color: _themeGreen,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  selectedDst == '/' ? '/ (根目录)' : selectedDst,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 14,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              TextButton(
                                onPressed: () =>
                                    setState(() => folderSelected = false),
                                style: TextButton.styleFrom(
                                  foregroundColor: _themeGreen,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                  ),
                                  minimumSize: const Size(0, 30),
                                ),
                                child: const Text('修改'),
                              ),
                            ],
                          ),
                        )
                      else
                        Container(
                          constraints: BoxConstraints(
                            maxHeight: size.height * 0.38,
                          ),
                          decoration: BoxDecoration(
                            color: _panelBg,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: Colors.white12),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: FolderPicker(
                            currentPath: widget.currentPath,
                            maxVisibleItems: isDesktop ? null : 3,
                            onFolderSelected: (path) {
                              setState(() {
                                selectedDst = path;
                                folderSelected = true;
                              });
                            },
                          ),
                        ),
                      const SizedBox(height: 16),
                      TextField(
                        controller: passwordController,
                        obscureText: true,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                        ),
                        decoration: InputDecoration(
                          labelText: '压缩包密码（可选）',
                          hintText: '加密压缩包需输入密码',
                          prefixIcon: Icon(
                            LucideIcons.lock,
                            color: Colors.white.withValues(alpha: 0.55),
                            size: 18,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 18),
                child: Row(
                  children: [
                    Expanded(
                      child: GestureDetector(
                        onTap: () => Navigator.of(context).pop(),
                        child: Container(
                          height: 44,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(22),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.1),
                            ),
                          ),
                          child: const Text(
                            '取消',
                            style: TextStyle(
                              color: Colors.white70,
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 2,
                      child: GestureDetector(
                        onTap: () {
                          final dstUri = _buildDirDst(selectedDst);
                          Navigator.of(context).pop(
                            _ExtractDstResult(
                              dstUri: dstUri,
                              password: passwordController.text.trim(),
                            ),
                          );
                        },
                        child: Container(
                          height: 44,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: _themeGreen,
                            borderRadius: BorderRadius.circular(22),
                          ),
                          child: const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.unarchive_rounded,
                                color: Colors.black,
                                size: 18,
                              ),
                              SizedBox(width: 6),
                              Text(
                                '开始解压',
                                style: TextStyle(
                                  color: Colors.black,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _buildDirDst(String dstPath) {
    return FileUtils.toCloudreveUri(dstPath);
  }
}