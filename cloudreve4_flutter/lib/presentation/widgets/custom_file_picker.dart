import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:permission_handler/permission_handler.dart';
import '../../services/native_content_reader.dart';

const String _kAllFoldersKey = '__all__';

enum CustomPickerCategory { image, video, audio, apk, other }

extension CustomPickerCategoryX on CustomPickerCategory {
  String get key {
    switch (this) {
      case CustomPickerCategory.image:
        return 'image';
      case CustomPickerCategory.video:
        return 'video';
      case CustomPickerCategory.audio:
        return 'audio';
      case CustomPickerCategory.apk:
        return 'apk';
      case CustomPickerCategory.other:
        return 'other';
    }
  }

  String get label {
    switch (this) {
      case CustomPickerCategory.image:
        return '图片';
      case CustomPickerCategory.video:
        return '视频';
      case CustomPickerCategory.audio:
        return '音频';
      case CustomPickerCategory.apk:
        return '安装包';
      case CustomPickerCategory.other:
        return '文件';
    }
  }

  String get emptyHint {
    switch (this) {
      case CustomPickerCategory.image:
        return '没有找到图片';
      case CustomPickerCategory.video:
        return '没有找到视频';
      case CustomPickerCategory.audio:
        return '没有找到音频';
      case CustomPickerCategory.apk:
        return '没有找到安装包';
      case CustomPickerCategory.other:
        return '没有找到文件';
    }
  }

  String get permissionHint {
    switch (this) {
      case CustomPickerCategory.image:
        return '需要“照片和视频”权限才能列出图片';
      case CustomPickerCategory.video:
        return '需要“视频”权限才能列出视频';
      case CustomPickerCategory.audio:
        return '需要“音乐和音频”权限才能列出音频';
      case CustomPickerCategory.apk:
        return '需要“所有文件访问权限”才能列出安装包';
      case CustomPickerCategory.other:
        return '需要“所有文件访问权限”才能列出文件';
    }
  }

  IconData get icon {
    switch (this) {
      case CustomPickerCategory.image:
        return LucideIcons.image;
      case CustomPickerCategory.video:
        return LucideIcons.video;
      case CustomPickerCategory.audio:
        return LucideIcons.music;
      case CustomPickerCategory.apk:
        return LucideIcons.package;
      case CustomPickerCategory.other:
        return LucideIcons.fileText;
    }
  }

  Color get accent {
    switch (this) {
      case CustomPickerCategory.image:
        return const Color(0xFF9C6ADE);
      case CustomPickerCategory.video:
        return const Color(0xFFFF9F43);
      case CustomPickerCategory.audio:
        return const Color(0xFF26C6DA);
      case CustomPickerCategory.apk:
        return const Color(0xFF4CAF50);
      case CustomPickerCategory.other:
        return const Color(0xFF5B8DEF);
    }
  }

  bool get isMediaGrid =>
      this == CustomPickerCategory.image || this == CustomPickerCategory.video;
}

/// 目录条目：路径 / 显示名 / 文件数 / 封面 URI
class _FolderEntry {
  final String path;
  final String name;
  final int count;
  final String? coverUri;

  const _FolderEntry({
    required this.path,
    required this.name,
    required this.count,
    this.coverUri,
  });
}

Future<List<NativePickedFile>?> showCustomFilePicker(
  BuildContext context,
  CustomPickerCategory category,
) {
  return Navigator.of(context).push<List<NativePickedFile>>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => CustomFilePickerPage(category: category),
    ),
  );
}

class CustomFilePickerPage extends StatefulWidget {
  final CustomPickerCategory category;

  const CustomFilePickerPage({super.key, required this.category});

  @override
  State<CustomFilePickerPage> createState() => _CustomFilePickerPageState();
}

class _PermissionCheck {
  final bool granted;
  final bool permanentlyDenied;

  const _PermissionCheck({
    required this.granted,
    this.permanentlyDenied = false,
  });
}

class _CustomFilePickerPageState extends State<CustomFilePickerPage> {
  bool _loading = true;
  bool _permissionDenied = false;
  bool _permanentlyDenied = false;
  String? _error;

  List<NativePickedFile> _items = [];
  final Set<String> _selectedUris = {};

  final TextEditingController _searchController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  String _query = '';

  // 目录筛选状态
  String? _selectedFolderPath;
  List<_FolderEntry> _folders = [];
  String? _rootCoverUri;

  List<NativePickedFile> get _filteredItems {
    if (_query.trim().isEmpty) return _items;
    final q = _query.trim().toLowerCase();
    return _items.where((e) => e.name.toLowerCase().contains(q)).toList();
  }

  String get _currentFolderLabel {
    final path = _selectedFolderPath;
    if (path == null) return '全部文件';
    for (final f in _folders) {
      if (f.path == path) return f.name;
    }
    final segs = path.split('/');
    return segs.isEmpty ? '目录' : segs.last;
  }

  int get _currentFolderCount {
    final path = _selectedFolderPath;
    if (path == null) return _items.length;
    for (final f in _folders) {
      if (f.path == path) return f.count;
    }
    return _items.length;
  }

  @override
  void initState() {
    super.initState();
    _searchController.addListener(_onSearchChanged);
    _load();
  }

  @override
  void dispose() {
    _searchController.removeListener(_onSearchChanged);
    _searchController.dispose();
    _scrollController.dispose();
    NativeContentReader.instance.clearThumbnailCache();
    super.dispose();
  }

  void _onSearchChanged() {
    final text = _searchController.text;
    if (text == _query) return;
    setState(() => _query = text);
  }

  Future<_PermissionCheck> _ensurePermission() async {
    if (!Platform.isAndroid) return const _PermissionCheck(granted: true);
    switch (widget.category) {
      case CustomPickerCategory.image:
        return _checkAndRequest(Permission.photos);
      case CustomPickerCategory.video:
        return _checkAndRequest(Permission.videos);
      case CustomPickerCategory.audio:
        return _checkAndRequest(Permission.audio);
      case CustomPickerCategory.apk:
      case CustomPickerCategory.other:
        return _checkAndRequestManageStorage();
    }
  }

  Future<_PermissionCheck> _checkAndRequest(Permission permission) async {
    var status = await permission.status;
    if (status.isGranted || status.isLimited) {
      return const _PermissionCheck(granted: true);
    }
    status = await permission.request();
    if (status.isGranted || status.isLimited) {
      return const _PermissionCheck(granted: true);
    }
    return _PermissionCheck(
      granted: false,
      permanentlyDenied: status.isPermanentlyDenied,
    );
  }

  Future<_PermissionCheck> _checkAndRequestManageStorage() async {
    if (await Permission.manageExternalStorage.isGranted) {
      return const _PermissionCheck(granted: true);
    }
    final status = await Permission.manageExternalStorage.request();
    if (status.isGranted) return const _PermissionCheck(granted: true);
    if (await Permission.manageExternalStorage.isGranted) {
      return const _PermissionCheck(granted: true);
    }
    return _PermissionCheck(
      granted: false,
      permanentlyDenied: status.isPermanentlyDenied || status.isDenied,
    );
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _permissionDenied = false;
      _permanentlyDenied = false;
    });

    final perm = await _ensurePermission();
    if (!mounted) return;
    if (!perm.granted) {
      setState(() {
        _loading = false;
        _permissionDenied = true;
        _permanentlyDenied = perm.permanentlyDenied;
      });
      return;
    }

    try {
      final items = await NativeContentReader.instance.listMediaFiles(
        widget.category.key,
        folderPath: _selectedFolderPath,
      );
      if (!mounted) return;

      // 首次加载（全部文件）时重建目录索引
      if (_selectedFolderPath == null) {
        _rootCoverUri = items.isNotEmpty ? items.first.uri : null;

        final names = <String, String>{};
        final counts = <String, int>{};
        final covers = <String, String>{};

        for (final file in items) {
          if (file.path.isEmpty) continue;
          final lastSlash = file.path.lastIndexOf('/');
          if (lastSlash <= 0) continue;
          final dirPath = file.path.substring(0, lastSlash);
          final dirName = dirPath.split('/').last;
          if (dirName.isEmpty) continue;

          names[dirPath] = dirName;
          counts[dirPath] = (counts[dirPath] ?? 0) + 1;
          covers.putIfAbsent(dirPath, () => file.uri);
        }

        final list = names.entries
            .map((e) => _FolderEntry(
                  path: e.key,
                  name: e.value,
                  count: counts[e.key] ?? 0,
                  coverUri: covers[e.key],
                ))
            .toList()
          ..sort((a, b) =>
              a.name.toLowerCase().compareTo(b.name.toLowerCase()));

        _folders = list;
      }

      setState(() {
        _items = items;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  void _toggle(String uri) {
    setState(() {
      if (_selectedUris.contains(uri)) {
        _selectedUris.remove(uri);
      } else {
        _selectedUris.add(uri);
      }
    });
  }

  void _toggleAll() {
    final visible = _filteredItems;
    if (visible.isEmpty) return;
    final allSelected =
        visible.every((e) => _selectedUris.contains(e.uri));
    setState(() {
      if (allSelected) {
        for (final e in visible) {
          _selectedUris.remove(e.uri);
        }
      } else {
        for (final e in visible) {
          _selectedUris.add(e.uri);
        }
      }
    });
  }

  void _confirm() {
    if (_selectedUris.isEmpty) return;
    final selected = _items
        .where((item) => _selectedUris.contains(item.uri))
        .toList(growable: false);
    Navigator.of(context).pop(selected);
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final showFilters = !_loading &&
        !_permissionDenied &&
        (_items.isNotEmpty || _folders.isNotEmpty);

    return Scaffold(
      backgroundColor: colorScheme.surface,
      appBar: _buildAppBar(context),
      body: Column(
        children: [
          if (showFilters) ...[
            _buildSearchBar(context),
            _buildFolderSelector(context),
          ],
          Expanded(child: _buildBody(context)),
        ],
      ),
      bottomNavigationBar: _buildBottomBar(context),
    );
  }

  PreferredSizeWidget _buildAppBar(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final category = widget.category;
    final filtered = _filteredItems;
    final allSelected = filtered.isNotEmpty &&
        filtered.every((e) => _selectedUris.contains(e.uri));

    return AppBar(
      backgroundColor: colorScheme.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0.5,
      leading: IconButton(
        icon: const Icon(LucideIcons.x),
        tooltip: '取消',
        onPressed: () => Navigator.of(context).pop(),
      ),
      titleSpacing: 0,
      title: Row(
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: category.accent.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(category.icon, size: 16, color: category.accent),
          ),
          const SizedBox(width: 10),
          Text(
            '选择${category.label}',
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
          ),
          if (_items.isNotEmpty) ...[
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '${_items.length}',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ],
      ),
      actions: [
        if (!_loading && !_permissionDenied && filtered.isNotEmpty)
          TextButton(
            onPressed: _toggleAll,
            child: Text(allSelected ? '取消全选' : '全选'),
          ),
        const SizedBox(width: 4),
      ],
    );
  }

  Widget _buildSearchBar(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
      child: Container(
        height: 42,
        decoration: BoxDecoration(
          color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(12),
        ),
        child: TextField(
          controller: _searchController,
          style: const TextStyle(fontSize: 14),
          decoration: InputDecoration(
            hintText: '搜索${widget.category.label}',
            hintStyle: TextStyle(
              fontSize: 14,
              color: colorScheme.onSurfaceVariant,
            ),
            prefixIcon: Icon(
              LucideIcons.search,
              size: 18,
              color: colorScheme.onSurfaceVariant,
            ),
            suffixIcon: _query.isEmpty
                ? null
                : IconButton(
                    icon: Icon(
                      LucideIcons.x,
                      size: 16,
                      color: colorScheme.onSurfaceVariant,
                    ),
                    onPressed: () => _searchController.clear(),
                    splashRadius: 16,
                  ),
            border: InputBorder.none,
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(vertical: 11),
          ),
        ),
      ),
    );
  }

  /// 目录选择入口（替代原来的横向 Chip）
  Widget _buildFolderSelector(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final accent = widget.category.accent;
    final canPick = _folders.isNotEmpty;
    final isFiltered = _selectedFolderPath != null;

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
      child: Row(
        children: [
          Flexible(
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: canPick ? _showFolderSheet : null,
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  height: 36,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    color: isFiltered
                        ? accent.withValues(alpha: 0.10)
                        : colorScheme.surfaceContainerHighest
                            .withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: isFiltered
                          ? accent.withValues(alpha: 0.55)
                          : colorScheme.outlineVariant.withValues(alpha: 0.4),
                      width: 1,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(LucideIcons.folderOpen, size: 15, color: accent),
                      const SizedBox(width: 7),
                      Flexible(
                        child: Text(
                          _currentFolderLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: isFiltered ? accent : colorScheme.onSurface,
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        LucideIcons.chevronDown,
                        size: 15,
                        color: isFiltered
                            ? accent
                            : colorScheme.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Text(
            '$_currentFolderCount 项',
            style: TextStyle(
              fontSize: 12,
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showFolderSheet() async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => _buildFolderSheet(ctx),
    );

    if (!mounted || picked == null) return;
    final next = picked == _kAllFoldersKey ? null : picked;
    if (next == _selectedFolderPath) return;
    setState(() => _selectedFolderPath = next);
    _load();
  }

  Widget _buildFolderSheet(BuildContext ctx) {
    final colorScheme = Theme.of(ctx).colorScheme;
    final accent = widget.category.accent;

    final entries = <_FolderEntry>[
      _FolderEntry(
        path: _kAllFoldersKey,
        name: '全部文件',
        count: _items.length,
        coverUri: _rootCoverUri,
      ),
      ..._folders,
    ];

    final currentKey = _selectedFolderPath ?? _kAllFoldersKey;
    final maxHeight = MediaQuery.sizeOf(ctx).height * 0.66;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // 拖拽条
          Container(
            margin: const EdgeInsets.only(top: 10, bottom: 6),
            width: 36,
            height: 4,
            decoration: BoxDecoration(
              color: colorScheme.outlineVariant.withValues(alpha: 0.6),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          // 标题栏
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 8, 8),
            child: Row(
              children: [
                Container(
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(LucideIcons.folderTree,
                      size: 15, color: accent),
                ),
                const SizedBox(width: 10),
                const Text(
                  '选择目录',
                  style:
                      TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600),
                ),
                const Spacer(),
                IconButton(
                  icon: Icon(
                    LucideIcons.x,
                    size: 18,
                    color: colorScheme.onSurfaceVariant,
                  ),
                  splashRadius: 18,
                  onPressed: () => Navigator.of(ctx).pop(),
                ),
              ],
            ),
          ),
          Divider(
            height: 1,
            thickness: 1,
            color: colorScheme.outlineVariant.withValues(alpha: 0.25),
          ),
          Flexible(
                        child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              itemCount: entries.length,
              separatorBuilder: (_, __) => const SizedBox(height: 6),
              itemBuilder: (_, index) {
                final entry = entries[index];
                final selected = entry.path == currentKey;
                final isAll = entry.path == _kAllFoldersKey;

                return Material(
                  color: Colors.transparent,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => Navigator.of(ctx).pop(entry.path),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 140),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        color: selected
                            ? accent.withValues(alpha: 0.08)
                            : colorScheme.surfaceContainerHighest
                                .withValues(alpha: 0.32),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: selected
                              ? accent.withValues(alpha: 0.65)
                              : Colors.transparent,
                          width: 1.4,
                        ),
                      ),
                      child: Row(
                        children: [
                          _FolderCover(
                            coverUri: entry.coverUri,
                            accent: accent,
                            fallbackIcon:
                                isAll ? LucideIcons.layers : LucideIcons.folder,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  entry.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: selected
                                        ? FontWeight.w600
                                        : FontWeight.w500,
                                    color: selected
                                        ? accent
                                        : colorScheme.onSurface,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  '${entry.count} 项',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 140),
                            width: 22,
                            height: 22,
                            decoration: BoxDecoration(
                              color: selected ? accent : Colors.transparent,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: selected
                                    ? accent
                                    : colorScheme.outlineVariant,
                                width: 1.8,
                              ),
                            ),
                            child: selected
                                ? const Icon(
                                    LucideIcons.check,
                                    size: 13,
                                    color: Colors.white,
                                  )
                                : null,
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          SizedBox(height: MediaQuery.paddingOf(ctx).bottom + 6),
        ],
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_loading) return _buildSkeleton(context);
    if (_permissionDenied) return _buildPermissionView(context);
    if (_error != null) return _buildErrorView(context);
    if (_filteredItems.isEmpty) return _buildEmptyView(context);
    return widget.category.isMediaGrid
        ? _buildMediaGrid(context)
        : _buildFileList(context);
  }

  Widget _buildSkeleton(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final base = colorScheme.surfaceContainerHighest.withValues(alpha: 0.45);
    final soft = colorScheme.surfaceContainerHighest.withValues(alpha: 0.3);

    if (widget.category.isMediaGrid) {
      return GridView.builder(
        padding: const EdgeInsets.all(12),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          mainAxisSpacing: 6,
          crossAxisSpacing: 6,
        ),
        itemCount: 15,
        itemBuilder: (_, __) => _SkeletonBox(color: base, radius: 12),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      itemCount: 9,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (_, __) => Container(
        height: 68,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: base,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            _SkeletonBox(width: 44, height: 44, radius: 10, color: soft),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _SkeletonBox(height: 12, radius: 4, color: soft),
                  const SizedBox(height: 8),
                  FractionallySizedBox(
                    widthFactor: 0.4,
                    child: _SkeletonBox(height: 10, radius: 4, color: soft),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMediaGrid(BuildContext context) {
    final items = _filteredItems;
    return GridView.builder(
      controller: _scrollController,
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 120),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        mainAxisSpacing: 6,
        crossAxisSpacing: 6,
      ),
      itemCount: items.length,
      itemBuilder: (context, index) {
        final item = items[index];
        return _MediaThumb(
          key: ValueKey('thumb_${item.uri}'),
          item: item,
          category: widget.category,
          isSelected: _selectedUris.contains(item.uri),
          onTap: () => _toggle(item.uri),
        );
      },
    );
  }

  Widget _buildFileList(BuildContext context) {
    final items = _filteredItems;
    return ListView.separated(
      controller: _scrollController,
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 120),
      itemCount: items.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final item = items[index];
        return _MediaRow(
          key: ValueKey('row_${item.uri}'),
          item: item,
          category: widget.category,
          isSelected: _selectedUris.contains(item.uri),
          onTap: () => _toggle(item.uri),
        );
      },
    );
  }

  Widget _buildPermissionView(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 88,
              height: 88,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    colorScheme.primary.withValues(alpha: 0.16),
                    colorScheme.primary.withValues(alpha: 0.04),
                  ],
                ),
                shape: BoxShape.circle,
              ),
              child: Icon(
                _permanentlyDenied ? LucideIcons.shieldAlert : LucideIcons.lock,
                size: 40,
                color: colorScheme.primary,
              ),
            ),
            const SizedBox(height: 22),
            Text(
              widget.category.permissionHint,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Text(
              _permanentlyDenied
                  ? '权限已被永久拒绝，请前往系统设置手动开启。'
                  : '未获得权限无法列出文件。',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 24),
            if (_permanentlyDenied)
              FilledButton.icon(
                onPressed: openAppSettings,
                icon: const Icon(LucideIcons.settings, size: 16),
                label: const Text('打开系统设置'),
                style: FilledButton.styleFrom(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              )
            else
              FilledButton.icon(
                onPressed: _load,
                icon: const Icon(LucideIcons.refreshCw, size: 16),
                label: const Text('重新授权'),
                style: FilledButton.styleFrom(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildErrorView(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(LucideIcons.alertTriangle, size: 56, color: colorScheme.error),
            const SizedBox(height: 16),
            const Text(
              '读取失败',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            Text(
              _error ?? '',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12.5,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: _load,
              icon: const Icon(LucideIcons.refreshCw, size: 16),
              label: const Text('重试'),
              style: FilledButton.styleFrom(
                padding:
                    const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyView(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isSearching = _query.isNotEmpty;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              isSearching ? LucideIcons.searchX : widget.category.icon,
              size: 64,
              color: colorScheme.outlineVariant,
            ),
            const SizedBox(height: 16),
            Text(
              isSearching
                  ? '没有匹配的${widget.category.label}'
                  : widget.category.emptyHint,
              style: TextStyle(
                fontSize: 14,
                color: colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: isSearching ? () => _searchController.clear() : _load,
              icon: Icon(
                isSearching ? LucideIcons.x : LucideIcons.refreshCw,
                size: 16,
              ),
              label: Text(isSearching ? '清除搜索' : '刷新'),
              style: OutlinedButton.styleFrom(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomBar(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final hasSelection = _selectedUris.isNotEmpty;
    return Container(
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        top: 10,
        bottom: MediaQuery.paddingOf(context).bottom + 12,
      ),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        border: Border(
          top: BorderSide(
            color: colorScheme.outlineVariant.withValues(alpha: 0.35),
          ),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              child: hasSelection
                  ? Row(
                      key: const ValueKey('selected'),
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          constraints: const BoxConstraints(minWidth: 26),
                          height: 26,
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          decoration: BoxDecoration(
                            color: colorScheme.primary,
                            borderRadius: BorderRadius.circular(13),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            '${_selectedUris.length}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: colorScheme.onPrimary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          '已选择',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    )
                  : Text(
                      key: const ValueKey('hint'),
                      '选择${widget.category.label}以上传',
                      style: TextStyle(
                        fontSize: 13,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
            ),
          ),
          FilledButton.icon(
            onPressed: hasSelection ? _confirm : null,
            icon: const Icon(LucideIcons.uploadCloud, size: 18),
            label: const Text('确认上传'),
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              textStyle:
                  const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

/// 目录封面：优先用该目录第一张图的缩略图，失败降级为文件夹图标
class _FolderCover extends StatefulWidget {
  final String? coverUri;
  final Color accent;
  final IconData fallbackIcon;

  const _FolderCover({
    required this.coverUri,
    required this.accent,
    required this.fallbackIcon,
  });

  @override
  State<_FolderCover> createState() => _FolderCoverState();
}

class _FolderCoverState extends State<_FolderCover> {
  Uint8List? _bytes;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final uri = widget.coverUri;
    if (uri == null || uri.isEmpty) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    final bytes =
        await NativeContentReader.instance.loadThumbnail(uri, maxSize: 160);
    if (!mounted) return;
    setState(() {
      _bytes = bytes;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final accent = widget.accent;
    return Container(
      width: 46,
      height: 46,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (_bytes != null)
            Image.memory(
              _bytes!,
              fit: BoxFit.cover,
              gaplessPlayback: true,
            )
          else
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    accent.withValues(alpha: 0.22),
                    accent.withValues(alpha: 0.06),
                  ],
                ),
              ),
              child: Center(
                child: _loading
                    ? SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 1.6,
                          valueColor: AlwaysStoppedAnimation(accent),
                        ),
                      )
                    : Icon(
                        widget.fallbackIcon,
                        size: 21,
                        color: accent.withValues(alpha: 0.85),
                      ),
              ),
            ),
        ],
      ),
    );
  }
}

class _MediaThumb extends StatefulWidget {
  final NativePickedFile item;
  final CustomPickerCategory category;
  final bool isSelected;
  final VoidCallback onTap;

  const _MediaThumb({
    super.key,
    required this.item,
    required this.category,
    required this.isSelected,
    required this.onTap,
  });

  @override
  State<_MediaThumb> createState() => _MediaThumbState();
}

class _MediaThumbState extends State<_MediaThumb> {
  Uint8List? _thumbBytes;
  bool _loadingThumb = true;

  bool get _isLocalImage =>
      widget.category == CustomPickerCategory.image &&
      !widget.item.uri.startsWith('content://');

  @override
  void initState() {
    super.initState();
    _loadThumb();
  }

  Future<void> _loadThumb() async {
    if (_isLocalImage) {
      if (mounted) setState(() => _loadingThumb = false);
      return;
    }
    final bytes = await NativeContentReader.instance
        .loadThumbnail(widget.item.uri, maxSize: 240);
    if (!mounted) return;
    setState(() {
      _thumbBytes = bytes;
      _loadingThumb = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final accent = widget.category.accent;
    final isVideo = widget.category == CustomPickerCategory.video;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: widget.onTap,
        borderRadius: BorderRadius.circular(12),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          decoration: BoxDecoration(
            color: Theme.of(context)
                .colorScheme
                .surfaceContainerHighest
                .withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: widget.isSelected ? accent : Colors.transparent,
              width: 2.5,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            fit: StackFit.expand,
            children: [
              _buildContent(),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(6, 16, 6, 6),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.transparent,
                        Colors.black.withValues(alpha: 0.72),
                      ],
                    ),
                  ),
                  child: Text(
                    widget.item.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ),
              if (isVideo)
                Center(
                  child: Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.45),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      LucideIcons.play,
                      size: 14,
                      color: Colors.white,
                    ),
                  ),
                ),
              Positioned(
                top: 6,
                right: 6,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    color: widget.isSelected
                        ? accent
                        : Colors.black.withValues(alpha: 0.35),
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 1.5),
                  ),
                  child: widget.isSelected
                      ? const Icon(LucideIcons.check,
                          size: 12, color: Colors.white)
                      : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildContent() {
    final colorScheme = Theme.of(context).colorScheme;
    if (_isLocalImage) {
      return Image.file(
        File(widget.item.uri),
        fit: BoxFit.cover,
        cacheWidth: 300,
        errorBuilder: (_, __, ___) => _placeholder(),
      );
    }
    if (_thumbBytes != null) {
      return Image.memory(
        _thumbBytes!,
        fit: BoxFit.cover,
        gaplessPlayback: true,
      );
    }
    if (_loadingThumb) {
      return Container(
        color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
        child: Center(
          child: SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(
              strokeWidth: 1.6,
              valueColor: AlwaysStoppedAnimation(widget.category.accent),
            ),
          ),
        ),
      );
    }
    return _placeholder();
  }

  Widget _placeholder() {
    return Container(
      color: widget.category.accent.withValues(alpha: 0.08),
      child: Center(
        child: Icon(
          widget.category.icon,
          size: 32,
          color: widget.category.accent.withValues(alpha: 0.6),
        ),
      ),
    );
  }
}

class _MediaRow extends StatelessWidget {
  final NativePickedFile item;
  final CustomPickerCategory category;
  final bool isSelected;
  final VoidCallback onTap;

  const _MediaRow({
    super.key,
    required this.item,
    required this.category,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final accent = category.accent;
    final size = _formatSize(item.size);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          decoration: BoxDecoration(
            color: isSelected
                ? accent.withValues(alpha: 0.08)
                : colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isSelected ? accent : Colors.transparent,
              width: 1.5,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      accent.withValues(alpha: 0.22),
                      accent.withValues(alpha: 0.06),
                    ],
                  ),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(category.icon, size: 22, color: accent),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      item.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    if (size.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        size,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  color: isSelected ? accent : Colors.transparent,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: isSelected ? accent : colorScheme.outlineVariant,
                    width: 1.8,
                  ),
                ),
                child: isSelected
                    ? const Icon(LucideIcons.check,
                        size: 13, color: Colors.white)
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SkeletonBox extends StatelessWidget {
  final double? width;
  final double? height;
  final double radius;
  final Color color;

  const _SkeletonBox({
    this.width,
    this.height,
    this.radius = 8,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(radius),
      ),
    );
  }
}

String _formatSize(int bytes) {
  if (bytes <= 0) return '';
  const units = ['B', 'K', 'M', 'G', 'T'];
  var value = bytes.toDouble();
  var i = 0;
  while (value >= 1024 && i < units.length - 1) {
    value /= 1024;
    i++;
  }
  final fixed = i == 0 ? value.toStringAsFixed(0) : value.toStringAsFixed(1);
  final compact =
      fixed.endsWith('.0') ? fixed.substring(0, fixed.length - 2) : fixed;
  return '$compact${units[i]}';
}

             