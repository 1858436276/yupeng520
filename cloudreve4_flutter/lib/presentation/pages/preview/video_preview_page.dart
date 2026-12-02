import 'dart:async';

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import '../../../data/models/file_model.dart';
import '../../../services/file_service.dart';
import '../../../services/dlna_cast_service.dart';
import '../../../services/mini_video_controller.dart';
import '../../widgets/toast_helper.dart';
import 'widgets/video_controls_overlay.dart';

/// 视频预览页面
class VideoPreviewPage extends StatefulWidget {
  final FileModel file;
  final String? entityId;

  /// 当前目录视频列表（用于全屏后选择/切换视频）
  final List<FileModel>? files;
  final int initialIndex;

  /// 从视频小窗恢复全屏时复用既有播放器/控制器
  final VideoController? existingController;

  const VideoPreviewPage({
    super.key,
    required this.file,
    this.entityId,
    this.files,
    this.initialIndex = 0,
    this.existingController,
  });

  @override
  State<VideoPreviewPage> createState() => _VideoPreviewPageState();
}

class _VideoPreviewPageState extends State<VideoPreviewPage> {
  late final Player player;
  late final VideoController controller;
  late final List<FileModel> _videos;
  late int _index;

  // 画面比例 / 解码方式
  String _aspectMode = 'original';
  String _hwdec = 'auto';

  bool _isLoading = true;
  String? _errorMessage;

  /// 播放器是否已转交小屏播放（转交后由小窗负责销毁）
  bool _transferredToMini = false;

  /// 切换视频中（网络慢时旧视频继续播放，同时显示加载遮罩）
  bool _switching = false;

  /// 已获取的视频 URL 缓存，网络不好时切换视频也能立即打开
  final Map<String, String> _urlCache = {};

  /// 当前“等待起播后放大缓存”的订阅，dispose 时取消
  StreamSubscription<bool>? _playingSub;

  /// 每次打开新视频自增，用于让旧的 playing 订阅自动失效
  int _openSerial = 0;

  /// 当前是否已把缓存上限放大到 512 MiB（每次打开新视频重置为 false）
  bool _cacheUnlimited = false;

  @override
  void initState() {
    super.initState();
    final useExisting = widget.existingController != null;
    if (useExisting) {
      controller = widget.existingController!;
      player = controller.player;
      // 从小窗恢复：播放器已在播放，视为已解除起播限制
      _cacheUnlimited = true;
    } else {
      // 初始创建时也带 150 KB 上限，作为起播默认值
      player = Player(
        configuration: const PlayerConfiguration(
          bufferSize: 150 * 1024, // 150 KiB
        ),
      );
      controller = VideoController(player);
    }
    _videos = (widget.files != null && widget.files!.isNotEmpty)
        ? widget.files!
        : [widget.file];
    _index = widget.initialIndex.clamp(0, _videos.length - 1);
    if (useExisting) {
      // 从小窗恢复：复用当前播放状态，不重新加载媒体
      _isLoading = false;
    } else {
      // 横竖屏识别、方向锁定、默认全屏由 VideoControlsOverlay 统一管理
      _loadVideoUrl();
    }
  }

  /// 切换到小屏播放：接管播放器，退出当前预览页继续播放
  void _enterMiniPlayer() {
    _transferredToMini = true;
    final mini = MiniVideoController.instance;
    mini.enterMini(
      videoController: controller,
      player: player,
      files: _videos,
      index: _index,
      entityId: widget.entityId,
      title: _videos[_index].name,
    );
    Navigator.of(context).pop();
  }

  /// 每次打开新视频前调用：把 demuxer 缓存上限压回 150 KiB，
  /// 并标记“起播后需要放大”。
  Future<void> _applyStartupBuffer() async {
    _cacheUnlimited = false;
    try {
      final vc = await controller.platform.future;
      await (vc as dynamic).setProperty('demuxer-max-bytes', '150KiB');
    } catch (e) {
      debugPrint('applyStartupBuffer failed: $e');
    }
  }

  /// 起播后调用：把向前缓冲上限放大并放宽时间维度。
  Future<void> _applyFullBuffer() async {
    if (_cacheUnlimited) return;
    _cacheUnlimited = true;
    try {
      final vc = await controller.platform.future;
      await (vc as dynamic).setProperty('demuxer-max-bytes', '512MiB');
      await (vc as dynamic).setProperty('cache-secs', '1800');
      await (vc as dynamic).setProperty('demuxer-hysteresis-secs', '5');
    } catch (e) {
      debugPrint('applyFullBuffer failed: $e');
    }
  }

  /// 在当前这次打开（serial）起播后，自动放大缓存。
  /// 如果已经处于 playing 状态，直接放大。
  void _armFullBufferOnPlay() {
    _playingSub?.cancel();
    final serial = _openSerial;

    if (player.state.playing) {
      // 已经起播（例如从暂停恢复或短媒体立即出画），直接放大
      _applyFullBuffer();
      return;
    }

    _playingSub = player.stream.playing.listen((playing) {
      if (serial != _openSerial) {
        _playingSub?.cancel();
        return;
      }
      if (!playing) return;
      _playingSub?.cancel();
      _applyFullBuffer();
    });

    // 兜底：15 秒后仍未起播则取消订阅，避免泄漏
    Future.delayed(const Duration(seconds: 15), () {
      if (serial == _openSerial) {
        _playingSub?.cancel();
      }
    });
  }

  Future<void> _openFile(FileModel file, {bool isSwitch = false}) async {
    final targetIndex = _videos.indexWhere((f) => f.id == file.id);
    if (targetIndex >= 0) _index = targetIndex;

    if (mounted) {
      setState(() {
        if (isSwitch) {
          _switching = true;
          _errorMessage = null;
          // 网络不好也要立刻切换：先暂停旧视频，立即进入切换状态
          player.pause();
        }
      });
    }

    // 每次打开新视频都重新走 150 KB 起播
    _openSerial++;
    await _applyStartupBuffer();

    try {
      // 命中缓存则直接打开，无需等待网络请求，实现立即切换
      final cachedUrl = _urlCache[file.id];
      if (cachedUrl != null) {
        try {
          await player.open(Media(cachedUrl), play: true);
          _armFullBufferOnPlay();
          return;
        } catch (_) {
          _urlCache.remove(file.id);
        }
      }

      final response = await FileService().getDownloadUrls(
        uris: [file.relativePath],
        download: false,
        entity: widget.entityId,
      );

      final urls = response['urls'] as List<dynamic>? ?? [];
      if (urls.isEmpty) {
        throw Exception('无法获取视频URL');
      }
      final url = (urls[0] as Map<String, dynamic>)['url'] as String;
      _urlCache[file.id] = url;
      await player.open(Media(url), play: true);
      _armFullBufferOnPlay();
    } catch (e) {
      if (mounted) {
        if (isSwitch) {
          // 切换失败：恢复旧视频播放，并恢复大缓存
          ToastHelper.error('视频加载失败，请重试');
          player.play();
          await _applyFullBuffer();
        } else {
          setState(() => _errorMessage = e.toString());
        }
      }
    } finally {
      // 无论缓存命中 return 还是网络加载，都会走到这里，遮罩一定撤掉
      if (mounted) setState(() => _switching = false);
      _schedulePrefetch();
    }
  }

  /// 预取列表中下一个视频的 URL，网络不好时切换视频无需等待网络请求
  Future<void> _schedulePrefetch() async {
    final nextIndex = _index + 1;
    if (nextIndex >= _videos.length) return;
    final next = _videos[nextIndex];
    if (_urlCache.containsKey(next.id)) return;
    try {
      final response = await FileService().getDownloadUrls(
        uris: [next.relativePath],
        download: false,
        entity: widget.entityId,
      );
      final urls = response['urls'] as List<dynamic>? ?? [];
      if (urls.isEmpty) return;
      _urlCache[next.id] = (urls[0] as Map<String, dynamic>)['url'] as String;
    } catch (_) {}
  }

  Future<void> _loadVideoUrl() async {
    try {
      setState(() => _isLoading = true);
      await _openFile(_videos[_index]);
      if (mounted) setState(() => _isLoading = false);
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = e.toString();
          _isLoading = false;
        });
      }
    }
  }

  /// 重开当前媒体（解码方式切换后生效，保留进度与倍速）
  Future<void> _reload(Player p) async {
    final position = p.state.position;
    final rate = p.state.rate;
    try {
      await _openFile(_videos[_index], isSwitch: true);
      await p.seek(position);
      await p.setRate(rate);
    } catch (_) {}
  }

  void _setAspect(String mode) {
    setState(() => _aspectMode = mode);
    // 画面比例由 Video 组件的 aspectRatio + BoxFit 控制
  }

  Future<void> _setHwdec(String mode) async {
    setState(() => _hwdec = mode);
    // media_kit 1.2.6 未在 Player 上公开 setProperty，改由 VideoController
    // 的平台实现设置 mpv hwdec 属性（Native/Android 实现均提供该方法）。
    try {
      final vc = await controller.platform.future;
      await (vc as dynamic).setProperty('hwdec', mode);
    } catch (_) {}
    await _reload(player);
  }

  /// ========== 投屏：获取当前视频的直链 ==========
  ///
  /// 复用 `_urlCache`，命中缓存直接返回，避免重复请求。
  /// 投屏需要的是「电视能直接访问的 URL」，所以这里用的仍然是
  /// `getDownloadUrls(download: false)` 返回的播放直链。
  /// 如果电视和手机在同一局域网且直链是 Cloudreve 的相对地址，
  /// 需要确保服务器地址对电视可达（公网域名或局域网 IP）。
  Future<String?> _getCastUrl(FileModel file) async {
    // 1) 先查缓存
    final cached = _urlCache[file.id];
    if (cached != null && cached.trim().isNotEmpty) {
      return cached;
    }

    // 2) 网络获取（download: false 得到的是播放/预览直链）
    try {
      final response = await FileService().getDownloadUrls(
        uris: [file.relativePath],
        download: false,
        entity: widget.entityId,
      );
      final urls = response['urls'] as List<dynamic>? ?? [];
      if (urls.isEmpty) return null;
      final url = (urls[0] as Map<String, dynamic>)['url'] as String?;
      if (url == null || url.trim().isEmpty) return null;
      _urlCache[file.id] = url;
      return url;
    } catch (e) {
      debugPrint('getCastUrl failed: $e');
      return null;
    }
  }

  /// ========== 投屏：获取直链 → 发现设备 → 用户选择 → 发送指令 ==========
  Future<void> _startCast() async {
    final file = _videos[_index];

    // 1) 拿直链（命中 _urlCache 时几乎立即返回）
    final url = await _getCastUrl(file);
    if (!mounted) return;
    if (url == null) {
      ToastHelper.failure('无法获取投屏直链');
      return;
    }

    // 2) 搜索设备期间显示 loading
    BuildContext? loadingCtx;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        loadingCtx = ctx;
        return const Center(
          child: Card(
            color: Colors.black87,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 24, vertical: 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(color: Colors.white),
                  SizedBox(height: 12),
                  Text(
                    '正在搜索投屏设备…',
                    style: TextStyle(color: Colors.white),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
    // 让 loading dialog 先进入路由栈，保证 loadingCtx 已被赋值
    await Future<void>.delayed(Duration.zero);
    if (!mounted) return;

    List<CastDevice> devices;
    try {
      devices = await DlnaCastService.instance.discover();
    } catch (e) {
      _dismissLoading(loadingCtx);
      if (mounted) ToastHelper.failure('搜索设备失败：$e');
      return;
    }
    _dismissLoading(loadingCtx);
    if (!mounted) return;

    if (devices.isEmpty) {
      ToastHelper.failure('未发现可投屏设备，请确认手机与电视在同一局域网');
      return;
    }

    // 3) 选择设备
    final selected = await showModalBottomSheet<CastDevice>(
      context: context,
      backgroundColor: Colors.black87,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
      ),
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              '选择投屏设备（${devices.length}）',
              style: const TextStyle(color: Colors.white70, fontSize: 14),
            ),
          ),
          const Divider(height: 1, color: Colors.white24),
          ...devices.map(
            (d) => ListTile(
              leading: const Icon(Icons.tv, color: Colors.white54),
              title: Text(
                d.friendlyName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white),
              ),
              onTap: () => Navigator.of(ctx).pop(d),
            ),
          ),
          SizedBox(height: MediaQuery.of(ctx).viewPadding.bottom + 8),
        ],
      ),
    );
    if (selected == null || !mounted) return;

    // 4) 发送投屏指令
    try {
      await DlnaCastService.instance.castUrl(
        selected,
        url,
        title: file.name,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已投屏到 ${selected.friendlyName}')),
      );
      // 投屏成功后暂停本地，避免手机与电视同时出声
      player.pause();
    } catch (e) {
      if (mounted) ToastHelper.failure('投屏失败：$e');
    }
  }

  /// 安全关闭 loading dialog：用 dialog 自己的 context 且做 mounted 判断，
  /// 避免用户中途按返回键已关闭 dialog 时再次 pop 掉播放页本身。
  void _dismissLoading(BuildContext? loadingCtx) {
    if (loadingCtx != null && loadingCtx.mounted) {
      Navigator.of(loadingCtx).pop();
    }
  }

  @override
  void dispose() {
    _playingSub?.cancel();
    // 播放器转交小窗后由小窗负责销毁；未转交时本页负责销毁
    if (!_transferredToMini) {
      player.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fit = _aspectMode == 'fill' ? BoxFit.fill : BoxFit.contain;
    final aspectRatio = switch (_aspectMode) {
      '16:9' => 16 / 9,
      '4:3' => 4 / 3,
      '1:1' => 1.0,
      _ => null,
    };

    return Scaffold(
      backgroundColor: Colors.black,
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: Colors.white))
          : _errorMessage != null
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.error_outline,
                          size: 64, color: Colors.white),
                      const SizedBox(height: 16),
                      Text(
                        _errorMessage!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white70),
                      ),
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: () {
                          setState(() {
                            _isLoading = true;
                            _errorMessage = null;
                          });
                          _loadVideoUrl();
                        },
                        child: const Text('重试'),
                      ),
                    ],
                  ),
                )
              : ExcludeSemantics(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Video(
                        controller: controller,
                        fit: fit,
                        aspectRatio: aspectRatio,
                        controls: (state) => VideoControlsOverlay(
                          state: state,
                          title: _videos[_index].name,
                          playlist: _videos,
                          playlistIndex: _index,
                          onSwitchVideo: (file, p) =>
                              _openFile(file, isSwitch: true),
                          onReload: _reload,
                          aspectMode: _aspectMode,
                          onSetAspect: _setAspect,
                          hwdecMode: _hwdec,
                          onSetHwdec: _setHwdec,
                          onMiniPlayer: _enterMiniPlayer,
                          onCast: _startCast,
                        ),
                      ),
                      if (_switching)
                        const ColoredBox(
                          color: Colors.black,
                          child: Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                CircularProgressIndicator(
                                    color: Colors.white),
                                SizedBox(height: 10),
                                Text(
                                  '正在切换视频…',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 14,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
    );
  }
}