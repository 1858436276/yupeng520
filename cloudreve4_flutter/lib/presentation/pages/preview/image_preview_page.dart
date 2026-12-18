import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:cross_file/cross_file.dart';
import 'package:dio/dio.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:photo_view/photo_view.dart';
import 'package:share_plus/share_plus.dart';
import '../../../data/models/file_model.dart';
import '../../../services/cache_manager_service.dart';
import '../../../services/file_service.dart';
import '../../widgets/toast_helper.dart';

/// 图片预览页面（大厂现代风格：统一底栏、主题色、圆角卡片等）
class ImagePreviewPage extends StatefulWidget {
  final FileModel file;
  final String? entityId;
  final List<FileModel>? files;
  final int initialIndex;

  const ImagePreviewPage({
    super.key,
    required this.file,
    this.entityId,
    this.files,
    this.initialIndex = 0,
  });

  @override
  State<ImagePreviewPage> createState() => _ImagePreviewPageState();
}

class _ImagePreviewPageState extends State<ImagePreviewPage>
    with SingleTickerProviderStateMixin {
  // 统一主题色
  static const Color _themeGreen = Color(0xFFA8C65A);

  String? _imageUrl;
  bool _isLoading = true;
  String? _errorMessage;

  final PhotoViewController _photoController = PhotoViewController();
  late final AnimationController _zoomController;
  late Animation<double> _zoomAnimation;
  bool _showOverlay = true;

  int _quarterTurns = 0;

  late final List<FileModel> _images;
  late int _index;

  /// 用于点击当前缩略图时强制重建 PhotoView 重置缩放的计数器
  int _photoResetKey = 0;

  bool _saving = false;
  bool _sharing = false;

  // --- 缩略图列表展开相关状态 ---
  bool _showThumbnailList = false;
  final Map<String, String> _thumbUrls = {};
  final ScrollController _thumbScrollController = ScrollController();

  // --- 下滑关闭相关状态 ---
  double _pullDownOffset = 0.0;
  double? _startY;
  bool _isDraggingDown = false;

  bool get _isDesktop =>
      Platform.isWindows || Platform.isLinux || Platform.isMacOS;

  FileModel get _currentFile => _images[_index];
  bool get _canPrev => _images.length > 1 && _index > 0;
  bool get _canNext => _images.length > 1 && _index < _images.length - 1;

  @override
  void initState() {
    super.initState();
    _images = (widget.files != null && widget.files!.isNotEmpty)
        ? widget.files!
        : [widget.file];
    _index = widget.initialIndex.clamp(0, _images.length - 1);
    _zoomController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 200),
    );
    _zoomAnimation = Tween<double>(begin: 1, end: 1).animate(_zoomController);
    _zoomController.addListener(_onZoomTick);
    _loadImageUrl();
  }

  @override
  void dispose() {
    _zoomController.removeListener(_onZoomTick);
    _zoomController.dispose();
    _photoController.dispose();
    _thumbScrollController.dispose();
    if (!_isDesktop) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
    super.dispose();
  }

  Future<void> _loadImageUrl() async {
    try {
      final response = await FileService().getDownloadUrls(
        uris: [_currentFile.relativePath],
        download: false,
        entity: widget.entityId,
      );

      final urls = response['urls'] as List<dynamic>? ?? [];
      if (urls.isNotEmpty) {
        final urlData = urls[0] as Map<String, dynamic>;
        final url = urlData['url'] as String;

        if (mounted) {
          setState(() {
            _imageUrl = url;
            _thumbUrls[_currentFile.relativePath] = url;
            _isLoading = false;
          });
        }
      } else {
        if (mounted) {
          setState(() {
            _errorMessage = '无法获取图片URL';
            _isLoading = false;
          });
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = e.toString();
          _isLoading = false;
        });
      }
    }
  }

  /// 批量加载列表中尚未缓存的缩略图 URL
  Future<void> _loadThumbUrls() async {
    final missing = _images
        .where((f) => !_thumbUrls.containsKey(f.relativePath))
        .map((f) => f.relativePath)
        .toList();

    if (missing.isEmpty) return;

    try {
      final response = await FileService().getDownloadUrls(
        uris: missing,
        download: false,
        entity: widget.entityId,
      );
      final urls = response['urls'] as List<dynamic>? ?? [];
      if (!mounted) return;

      setState(() {
        for (var i = 0; i < urls.length && i < missing.length; i++) {
          final urlData = urls[i] as Map<String, dynamic>;
          final url = urlData['url'] as String?;
          if (url != null) {
            _thumbUrls[missing[i]] = url;
          }
        }
      });
    } catch (_) {
      // 缩略图加载失败不影响主流程
    }
  }

  void _onZoomTick() {
    _photoController.scale = _zoomAnimation.value;
  }

  void _animateScaleTo(double target) {
    final from = _photoController.scale ?? 1.0;
    _zoomController.stop();
    _zoomAnimation = Tween<double>(begin: from, end: target).animate(
      CurvedAnimation(parent: _zoomController, curve: Curves.easeOut),
    );
    _zoomController.forward(from: 0);
  }

  void _toggleOverlay() {
    setState(() => _showOverlay = !_showOverlay);
    if (!_isDesktop) {
      SystemChrome.setEnabledSystemUIMode(
        _showOverlay ? SystemUiMode.edgeToEdge : SystemUiMode.immersiveSticky,
      );
    }
  }

  void _toggleThumbnailList() {
    setState(() {
      _showThumbnailList = !_showThumbnailList;
    });
    if (_showThumbnailList) {
      _loadThumbUrls().then((_) {
        if (mounted) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _scrollToCurrentThumb();
          });
        }
      });
    }
  }

  void _scrollToCurrentThumb() {
    if (!_thumbScrollController.hasClients) return;
    const itemExtent = 104.0 + 8.0;
    final viewport = _thumbScrollController.position.viewportDimension;
    final target = (_index * itemExtent - (viewport - itemExtent) / 2).clamp(
      0.0,
      _thumbScrollController.position.maxScrollExtent,
    );
    _thumbScrollController.animateTo(
      target,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
    );
  }

  void _jumpTo(int index) {
    if (index < 0 || index >= _images.length) return;
    _zoomController.stop();

    final same = index == _index;
    final targetFile = _images[index];
    final cachedUrl = _thumbUrls[targetFile.relativePath];

    setState(() {
      // 点击当前图片也重置缩放
      if (same) _photoResetKey++;
      _index = index;
      _quarterTurns = 0;
      _isLoading = cachedUrl == null;
      _errorMessage = null;
      _imageUrl = cachedUrl;
      _pullDownOffset = 0;
    });

    _loadImageUrl();
    if (_showThumbnailList) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _scrollToCurrentThumb();
      });
    }
  }

  void _goPrev() {
    if (_canPrev) _jumpTo(_index - 1);
  }

  void _goNext() {
    if (_canNext) _jumpTo(_index + 1);
  }

  void _onPointerSignal(PointerScrollEvent e) {
    final isControlPressed =
        HardwareKeyboard.instance.logicalKeysPressed
                .contains(LogicalKeyboardKey.controlLeft) ||
            HardwareKeyboard.instance.logicalKeysPressed
                .contains(LogicalKeyboardKey.controlRight);
    if (!isControlPressed) return;
    final current = _photoController.scale ?? 1.0;
    final target = (current - e.scrollDelta.dy * 0.001).clamp(0.1, 5.0);
    _animateScaleTo(target);
  }

  void _onDoubleTap() {
    final current = _photoController.scale ?? 1.0;
    final target = current > 1.4 ? 1.0 : 2.6;
    _animateScaleTo(target);
  }

  void _handlePointerDown(PointerDownEvent event) {
    // 仅在图片未放大时允许下拉手势
    if ((_photoController.scale ?? 1.0) > 1.05) return;
    _startY = event.position.dy;
    _isDraggingDown = false;
  }

  void _handlePointerMove(PointerMoveEvent event) {
    if (_startY == null) return;
    // 如果此时图片被放大（比如多指缩放），取消下拉
    if ((_photoController.scale ?? 1.0) > 1.05) {
      _startY = null;
      setState(() => _pullDownOffset = 0);
      return;
    }

    final dy = event.position.dy - _startY!;
    // 只处理向下滑动
    if (dy > 0) {
      _isDraggingDown = true;
      setState(() {
        // 增加阻力系数
        _pullDownOffset = dy * 0.7;
      });
    } else if (_isDraggingDown && dy < 0) {
      // 如果已经触发下拉，向上滑动可以收回
      setState(() {
        _pullDownOffset = (dy * 0.7).clamp(0.0, double.infinity);
      });
    }
  }

  void _handlePointerUp(PointerUpEvent event) {
    if (_isDraggingDown) {
      _isDraggingDown = false;
      if (_pullDownOffset > 120) {
        Navigator.of(context).pop();
      } else {
        // 距离不够，回弹
        setState(() => _pullDownOffset = 0);
      }
    }
    _startY = null;
  }

  void _handlePointerCancel(PointerCancelEvent event) {
    _startY = null;
    _isDraggingDown = false;
    setState(() => _pullDownOffset = 0);
  }

  void _rotate() {
    setState(() => _quarterTurns = (_quarterTurns + 1) % 4);
  }

  Future<Uint8List> _downloadBytes() async {
    final resp = await Dio().get<List<int>>(
      _imageUrl!,
      options: Options(responseType: ResponseType.bytes),
    );
    final data = resp.data;
    if (data == null || data.isEmpty) {
      throw Exception('下载内容为空');
    }
    return Uint8List.fromList(data);
  }

  String _mimeType() {
    final name = _currentFile.name.toLowerCase();
    if (name.endsWith('.png')) return 'image/png';
    if (name.endsWith('.gif')) return 'image/gif';
    if (name.endsWith('.webp')) return 'image/webp';
    if (name.endsWith('.bmp')) return 'image/bmp';
    return 'image/jpeg';
  }

  Future<void> _saveImage() async {
    if (_saving || _imageUrl == null) return;
    setState(() => _saving = true);
    try {
      final bytes = await _downloadBytes();
      final dir = await getDownloadsDirectory();
      if (dir == null) {
        ToastHelper.failure('无法获取下载目录');
        return;
      }
      var dest =
          File('${dir.path}${Platform.pathSeparator}${_currentFile.name}');
      var index = 1;
      while (dest.existsSync()) {
        final dot = _currentFile.name.lastIndexOf('.');
        final stem =
            dot > 0 ? _currentFile.name.substring(0, dot) : _currentFile.name;
        final ext = dot > 0 ? _currentFile.name.substring(dot) : '';
        dest = File('${dir.path}${Platform.pathSeparator}$stem($index)$ext');
        index++;
      }
      await dest.writeAsBytes(bytes);
      if (mounted) ToastHelper.success('已保存到下载目录');
    } catch (e) {
      if (mounted) ToastHelper.failure('保存失败：$e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _shareImage() async {
    if (_sharing || _imageUrl == null) return;
    setState(() => _sharing = true);
    try {
      final bytes = await _downloadBytes();
      final tempDir = await getTemporaryDirectory();
      final file = File(
        '${tempDir.path}${Platform.pathSeparator}${_currentFile.name}',
      );
      await file.writeAsBytes(bytes);
      await Share.shareXFiles(
        [XFile(file.path, mimeType: _mimeType())],
        subject: _currentFile.name,
      );
    } catch (e) {
      if (mounted) ToastHelper.failure('分享失败：$e');
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // 动态计算背景透明度（下拉时逐渐透明）
    final bgOpacity = (1 - _pullDownOffset / 300).clamp(0.0, 1.0);

    return Scaffold(
      backgroundColor: Colors.black.withValues(alpha: bgOpacity),
      body: Stack(
        fit: StackFit.expand,
        children: [
          _buildBody(),

          // 左右切换按钮（悬浮在两侧）
          if (_images.length > 1 && _pullDownOffset == 0)
            IgnorePointer(
              ignoring: !_showOverlay,
              child: AnimatedOpacity(
                opacity: _showOverlay ? 1.0 : 0.0,
                duration: const Duration(milliseconds: 220),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(left: 16),
                      child: _buildNavButton(
                        Icons.chevron_left,
                        _canPrev,
                        _goPrev,
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(right: 16),
                      child: _buildNavButton(
                        Icons.chevron_right,
                        _canNext,
                        _goNext,
                      ),
                    ),
                  ],
                ),
              ),
            ),

          // 顶部与底部控制栏（下拉时隐藏）
          if (_pullDownOffset == 0)
            AnimatedOpacity(
              opacity: _showOverlay ? 1.0 : 0.0,
              duration: const Duration(milliseconds: 220),
              child: IgnorePointer(
                ignoring: !_showOverlay,
                child: Column(
                  children: [
                    _buildTopBar(),
                    const Spacer(),
                    if (_showThumbnailList) _buildThumbnailPanel(),
                    _buildBottomBar(),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// 图二风格的缩略图展开面板（横向 3 列感、选中项主题色描边、右上角收起按钮）
  Widget _buildThumbnailPanel() {
    final bottomSafeArea = MediaQuery.of(context).padding.bottom;
    return Container(
      width: double.infinity,
      margin: EdgeInsets.only(
        left: 16,
        right: 16,
        bottom: 10 + bottomSafeArea * 0.2,
      ),
      padding: const EdgeInsets.only(top: 8, bottom: 10),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.white12),
      ),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 16),
              LayoutBuilder(
                builder: (context, constraints) {
                  const horizontalPadding = 12.0;
                  const separator = 8.0;
                  final thumbSize = ((constraints.maxWidth -
                              horizontalPadding * 2 -
                              separator * 2) /
                          3)
                      .clamp(78.0, 112.0)
                      .toDouble();

                  return SizedBox(
                    height: thumbSize,
                    child: ListView.separated(
                      controller: _thumbScrollController,
                      scrollDirection: Axis.horizontal,
                      physics: const BouncingScrollPhysics(),
                      padding: const EdgeInsets.symmetric(
                        horizontal: horizontalPadding,
                      ),
                      itemCount: _images.length,
                      separatorBuilder: (_, __) =>
                          const SizedBox(width: separator),
                      itemBuilder: (context, i) {
                        final file = _images[i];
                        final selected = i == _index;
                        final url = _thumbUrls[file.relativePath];

                        return GestureDetector(
                          onTap: () => _jumpTo(i),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            width: thumbSize,
                            height: thumbSize,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: selected
                                    ? _themeGreen
                                    : Colors.white.withValues(alpha: 0.15),
                                width: selected ? 3 : 1,
                              ),
                              color: Colors.white.withValues(alpha: 0.06),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: url == null
                                ? const Center(
                                    child: SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white38,
                                      ),
                                    ),
                                  )
                                : CachedNetworkImage(
                                    imageUrl: url,
                                    fit: BoxFit.cover,
                                    cacheManager:
                                        CacheManagerService.instance.manager,
                                    placeholder: (_, __) => const Center(
                                      child: SizedBox(
                                        width: 16,
                                        height: 16,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: Colors.white38,
                                        ),
                                      ),
                                    ),
                                    errorWidget: (_, __, ___) => const Center(
                                      child: Icon(
                                        Icons.broken_image_rounded,
                                        color: Colors.white30,
                                        size: 22,
                                      ),
                                    ),
                                  ),
                          ),
                        );
                      },
                    ),
                  );
                },
              ),
            ],
          ),
          // 右上角收起箭头（与图二一致的悬浮小按钮风格）
          Positioned(
            top: 0,
            right: 10,
            child: GestureDetector(
              onTap: _toggleThumbnailList,
              child: Container(
                width: 38,
                height: 30,
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.65),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.white12),
                ),
                child: const Icon(
                  Icons.keyboard_arrow_down_rounded,
                  color: Colors.white,
                  size: 24,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // 统一风格的圆形毛玻璃导航按钮
  Widget _buildNavButton(IconData icon, bool enabled, VoidCallback onTap) {
    return ClipOval(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
        child: Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: enabled ? 0.4 : 0.1),
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white.withValues(alpha: 0.15)),
          ),
          child: IconButton(
            icon: Icon(
              icon,
              color: enabled ? Colors.white : Colors.white30,
              size: 28,
            ),
            onPressed: enabled ? onTap : null,
          ),
        ),
      ),
    );
  }

  // 顶栏：主标题为文件名，副标题显示格式与索引
  Widget _buildTopBar() {
    String ext = '';
    final dotIndex = _currentFile.name.lastIndexOf('.');
    if (dotIndex > 0) {
      ext = _currentFile.name.substring(dotIndex + 1).toUpperCase();
    }

    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.black54, Colors.transparent],
        ),
      ),
      padding: EdgeInsets.only(
        top: MediaQuery.of(context).padding.top + 4,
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
                  _currentFile.name,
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
                    if (ext.isNotEmpty)
                      Container(
                        margin: const EdgeInsets.only(right: 8),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          ext,
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 11,
                          ),
                        ),
                      ),
                    if (_images.length > 1)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          '${_index + 1} / ${_images.length}',
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 11,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // 底栏：大圆角深色卡片，右侧胶囊按钮
  Widget _buildBottomBar() {
    final size = _currentFile.size;
    final bottomSafeArea = MediaQuery.of(context).padding.bottom;

    return Container(
      margin: EdgeInsets.only(left: 16, right: 16, bottom: 20 + bottomSafeArea),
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
          // 信息行
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '双指缩放 · 双击放大 · 下拉关闭',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.6),
                  fontSize: 12,
                ),
              ),
              if (size != null && size > 0)
                Text(
                  _formatSize(size),
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.6),
                    fontSize: 12,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          // 按钮行
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  physics: const BouncingScrollPhysics(),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (_images.length > 1) ...[
                        _buildPillButton(
                          icon: Icons.view_list_rounded,
                          label: _showThumbnailList ? '收起' : '列表',
                          onTap: _toggleThumbnailList,
                          active: _showThumbnailList,
                        ),
                        const SizedBox(width: 8),
                      ],
                      _buildPillButton(
                        icon: Icons.rotate_right_rounded,
                        label: '旋转',
                        onTap: _rotate,
                      ),
                      const SizedBox(width: 8),
                      _buildPillButton(
                        icon: Icons.download_rounded,
                        label: _saving ? '保存中' : '保存',
                        onTap: _saving ? null : _saveImage,
                      ),
                      const SizedBox(width: 8),
                      _buildPillButton(
                        icon: Icons.share_rounded,
                        label: _sharing ? '分享中' : '分享',
                        onTap: _sharing ? null : _shareImage,
                      ),
                    ],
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
    required VoidCallback? onTap,
    bool active = false,
  }) {
    final enabled = onTap != null;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: active
              ? _themeGreen.withValues(alpha: 0.22)
              : Colors.white.withValues(alpha: enabled ? 0.1 : 0.05),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: active
                ? _themeGreen
                : Colors.white.withValues(alpha: 0.1),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              color: active
                  ? _themeGreen
                  : (enabled ? Colors.white : Colors.white38),
              size: 16,
            ),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                color: active
                    ? _themeGreen
                    : (enabled ? Colors.white : Colors.white38),
                fontSize: 13,
                fontWeight: active ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody() {
    if (_isLoading) {
      return const Center(
        child: SizedBox(
          width: 32,
          height: 32,
          child: CircularProgressIndicator(
            strokeWidth: 2.4,
            color: Colors.white70,
          ),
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
                  Icons.broken_image_rounded,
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
                onPressed: () {
                  setState(() {
                    _isLoading = true;
                    _errorMessage = null;
                  });
                  _loadImageUrl();
                },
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

    if (_imageUrl == null) {
      return const Center(
        child: Text('无法加载图片', style: TextStyle(color: Colors.white70)),
      );
    }

    return Listener(
      // 处理鼠标滚轮缩放（桌面端）
      onPointerSignal: (signal) {
        if (signal is PointerScrollEvent) _onPointerSignal(signal);
      },
      // 处理下拉关闭（手指）
      onPointerDown: _handlePointerDown,
      onPointerMove: _handlePointerMove,
      onPointerUp: _handlePointerUp,
      onPointerCancel: _handlePointerCancel,
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: 0, end: _pullDownOffset),
        duration:
            _isDraggingDown ? Duration.zero : const Duration(milliseconds: 250),
        curve: Curves.easeOutCubic,
        builder: (context, value, child) {
          // 下拉时图片渐渐缩小，更符合物理直觉
          final scale = (1 - value / 1200).clamp(0.8, 1.0);
          return Transform.translate(
            offset: Offset(0, value),
            child: Transform.scale(
              scale: scale,
              child: child,
            ),
          );
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _toggleOverlay,
          onDoubleTap: _onDoubleTap,
          child: RotatedBox(
            quarterTurns: _quarterTurns,
            child: PhotoView(
              // 关键：key 随图片切换/重置计数变化，强制重建 State，
              // 使 PhotoView 重新应用 initialScale（contained），缩放自动复位
              key: ValueKey(
                '${_index}_${_photoResetKey}_${_currentFile.relativePath}',
              ),
              controller: _photoController,
              imageProvider: CachedNetworkImageProvider(
                _imageUrl!,
                cacheManager: CacheManagerService.instance.manager,
              ),
              minScale: PhotoViewComputedScale.contained,
              maxScale: PhotoViewComputedScale.covered * 3,
              initialScale: PhotoViewComputedScale.contained,
              backgroundDecoration:
                  const BoxDecoration(color: Colors.transparent),
              loadingBuilder: (context, event) => const Center(
                child: CircularProgressIndicator(color: Colors.white70),
              ),
              errorBuilder: (context, error, stackTrace) => const Center(
                child: Icon(
                  Icons.error_outline,
                  size: 48,
                  color: Colors.white54,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  static String _formatSize(int bytes) {
    if (bytes <= 0) return '0 B';
    const units = ['B', 'KB', 'MB', 'GB', 'TB'];
    var size = bytes.toDouble();
    var unitIndex = 0;
    while (size >= 1024 && unitIndex < units.length - 1) {
      size /= 1024;
      unitIndex++;
    }
    final text =
        unitIndex == 0 ? size.toStringAsFixed(0) : size.toStringAsFixed(1);
    return '$text ${units[unitIndex]}';
  }
}