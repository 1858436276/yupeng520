import 'dart:async';

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import '../../../data/models/file_model.dart';
import '../../../services/file_service.dart';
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

  /// 当前是否已把缓存上限放大（每次打开新视频重置为 false）
  bool _cacheUnlimited = false;

  /// 切换请求序号：每次切换自增，用于丢弃过期的「等首帧」结果
  int _switchSerial = 0;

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

  /// 每次打开新视频前：把 demuxer 缓存上限压回 150 KiB，让首帧尽快解出。
  Future<void> _applyStartupBuffer() async {
    _cacheUnlimited = false;
    try {
      final vc = await controller.platform.future;
      await (vc as dynamic).setProperty('demuxer-max-bytes', '150KiB');
    } catch (e) {
      debugPrint('applyStartupBuffer failed: $e');
    }
  }

  /// 起播后：放大缓存并显式设置 cache / 预读参数。
  ///
  /// 补上 `cache=yes`、`demuxer-readahead-secs`、`demuxer-max-back-bytes`
  /// 以及 `cache-pause=no`，解决：
  /// - 播放中预读不足导致的卡顿；
  /// - 暂停后 demuxer 不再填充缓存的问题。
  Future<void> _applyFullBuffer() async {
    if (_cacheUnlimited) return;
    _cacheUnlimited = true;
    try {
      final vc = await controller.platform.future;
      final impl = vc as dynamic;

      // 启停缓存引擎
      await impl.setProperty('cache', 'yes');

      // 向前缓冲：最多 512 MiB，最多 1800 秒
      await impl.setProperty('demuxer-max-bytes', '512MiB');
      await impl.setProperty('cache-secs', '1800');

      // 预读：向前预读 60 秒，向后保留 64 MiB（方便回退/重播）
      await impl.setProperty('demuxer-readahead-secs', '60');
      await impl.setProperty('demuxer-max-back-bytes', '64MiB');

      // 缓冲策略：不因 buffer 暂时不足而暂停播放；暂停时仍继续填充 cache
      await impl.setProperty('cache-pause', 'no');
      await impl.setProperty('cache-pause-initial', 'no');
      await impl.setProperty('cache-pause-wait', '1');
      await impl.setProperty('demuxer-hysteresis-secs', '5');
    } catch (e) {
      debugPrint('applyFullBuffer failed: $e');
    }
  }

  /// 快速打开：open(不自动播) → 等首帧（最多 600ms）→ play → 撤遮罩。
  ///
  /// 关键点：
  /// - 等首帧最长时间 600ms，超时直接播，避免切换卡住；
  /// - play 后只等 100ms 让渲染管线推首帧，再撤遮罩；
  /// - 缓存放大不阻塞遮罩撤除（`_applyFullBuffer` 不 await）。
  Future<void> _openAndWaitFirstFrame(String url, int serial) async {
    // 1) 打开但不播放：替换旧媒体，旧声音立即停止
    await player.open(Media(url), play: false);

    // 2) 等第一帧解出（videoParams 有宽高），最多 600ms
    await _waitUntilVideoFrameReady(
      maxWait: const Duration(milliseconds: 600),
      serial: serial,
    );

    // 3) 如果期间用户又切了别的，放弃这次播放
    if (serial != _switchSerial) return;

    // 4) 开始播放
    await player.play();

    // 5) 让渲染管线把首帧推上屏，避免「声音先出、画面后出」
    await Future<void>.delayed(const Duration(milliseconds: 100));

    // 6) 缓存放大异步执行，不阻塞遮罩撤除
    _applyFullBuffer();
  }

  /// 等待新视频的第一帧就绪，判断标准：videoParams 宽高均大于 0。
  ///
  /// [serial] 不为空时，每次事件都会检查是否仍是最新切换，
  /// 若不是立即结束，避免旧切换的等待拖住新切换。
  Future<void> _waitUntilVideoFrameReady({
    Duration maxWait = const Duration(milliseconds: 600),
    int? serial,
  }) async {
    final completer = Completer<void>();
    StreamSubscription<VideoParams>? sub;
    Timer? timer;

    // 有些机型 open 返回时 state.videoParams 已经更新，直接放行
    final initial = player.state.videoParams;
    final alreadyReady = initial.w != null &&
        initial.w! > 0 &&
        initial.h != null &&
        initial.h! > 0;

    if (alreadyReady) {
      return;
    }

    sub = player.stream.videoParams.listen((p) {
      if (serial != null && serial != _switchSerial) {
        if (!completer.isCompleted) completer.complete();
        return;
      }
      if (p.w != null && p.w! > 0 && p.h != null && p.h! > 0) {
        if (!completer.isCompleted) completer.complete();
      }
    });

    timer = Timer(maxWait, () {
      if (!completer.isCompleted) completer.complete();
    });

    try {
      await completer.future;
    } finally {
      await sub.cancel();
      timer?.cancel();
    }
  }

  Future<void> _openFile(FileModel file, {bool isSwitch = false}) async {
    final targetIndex = _videos.indexWhere((f) => f.id == file.id);
    if (targetIndex >= 0) _index = targetIndex;

    // 每次切换都自增，丢弃过期的切换结果
    final serial = ++_switchSerial;

    if (mounted) {
      setState(() {
        if (isSwitch) {
          _switching = true;
          _errorMessage = null;
          // 立即暂停旧视频，声音秒停
          player.pause();
        }
      });
    }

    await _applyStartupBuffer();

    try {
      // 命中缓存则直接打开，无需等待网络请求，实现立即切换
      final cachedUrl = _urlCache[file.id];
      if (cachedUrl != null) {
        try {
          await _openAndWaitFirstFrame(cachedUrl, serial);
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

      // 网络请求返回后再次确认仍是最新切换
      if (serial != _switchSerial) return;

      await _openAndWaitFirstFrame(url, serial);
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
      // 只有最新一次切换才撤遮罩，避免旧的切换把新的遮罩撤掉
      if (mounted && serial == _switchSerial) {
        setState(() => _switching = false);
      }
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

  /// 投屏直链：复用 `_urlCache`，命中直接返回，避免重复请求。
  ///
  /// 返回的是 `getDownloadUrls(download: false)` 的播放直链，
  /// 需要电视能访问（公网域名或同局域网 IP）。
  Future<String?> _getCastUrl(FileModel file) async {
    final cached = _urlCache[file.id];
    if (cached != null && cached.trim().isNotEmpty) {
      return cached;
    }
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

  @override
  void dispose() {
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
                          // 投屏直链获取
                          onGetCastUrl: _getCastUrl,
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
