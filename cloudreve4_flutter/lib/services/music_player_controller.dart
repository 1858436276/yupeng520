import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';
import '../../data/models/file_model.dart';
import 'file_service.dart';

/// 全局音乐播放控制器：播放器生命周期独立于页面，
/// 退出音乐播放器界面后仍可继续播放，并驱动全局悬浮播放球。
///
/// 切歌性能：
/// - 同一批文件只 open(Playlist) 一次，之后一律 jump(index) 复用管线
/// - 首次加载批量获取下载 URL 并缓存（15min TTL），切歌 0 网络请求
///
/// 缓存策略（参考视频控制栏）：
/// - 起播档：demuxer-readahead-secs=1 / cache-secs=10，极小预读，减少首音等待
/// - 起播后档：readahead/cache-secs=3600、demuxer-max-bytes=512MiB，整首缓存
/// - cache=yes + cache-pause=no：暂停时 demuxer 继续拉取，不因缓存不足暂停
class MusicPlayerController extends ChangeNotifier {
  MusicPlayerController._();
  static final MusicPlayerController instance = MusicPlayerController._();

  Player? _player;
  FileModel? _current;
  List<FileModel> _playlist = const [];
  int _index = 0;
  String? _entityId;
  String? _contextHint;
  bool _loading = false;
  String? _error;
  bool _audioPageVisible = false;

  /// 播放会话版本号：每次 play()/stop() 递增，用于丢弃过期的 completed 跳歌
  int _playVersion = 0;
  /// 加载序号：避免并发 _load 互相覆盖
  int _loadSeq = 0;

  /// URL 缓存：relativePath → 签名 URL（带 TTL）
  final Map<String, _CachedUrl> _urlCache = {};

  /// 已加载到 player.playlist 的文件路径序列。
  /// 非空表示播放管线已就绪，切歌可直接 jump 而非重建。
  List<String>? _loadedPaths;

  /// 当前缓存放大的档位：false=起播档，true=整首缓存档
  bool _cacheAggressive = false;

  StreamSubscription<void>? _completedSub;
  StreamSubscription<bool>? _playingSub;

  Player? get player => _player;
  FileModel? get current => _current;
  List<FileModel> get playlist => _playlist;
  int get index => _index;
  String? get contextHint => _contextHint;
  String? get error => _error;

  bool get active => _player != null;
  bool get loading => _loading;
  bool get playing => _player?.state.playing ?? false;
  bool get hasPrev => _playlist.length > 1 && _index > 0;
  bool get hasNext => _playlist.length > 1 && _index < _playlist.length - 1;

  bool get audioPageVisible => _audioPageVisible;

  void setAudioPageVisible(bool visible) {
    if (_audioPageVisible == visible) return;
    _audioPageVisible = visible;
    notifyListeners();
  }

  // ───────────────────────── 缓存策略 ─────────────────────────

  /// aggressive=true  起播完成后放开缓存到整首
  /// aggressive=false 起播瞬间收紧预读，保证首音快
  void _applyCache({required bool aggressive}) {
    if (_cacheAggressive == aggressive) return;
    final platform = _player?.platform;
    if (platform == null) return;
    final dyn = platform as dynamic;
    try {
      // 缓存总开关 + 暂停时继续拉、不因缓存不足暂停
      dyn.setProperty('cache', 'yes');
      dyn.setProperty('cache-pause', 'no');
      if (aggressive) {
        dyn.setProperty('demuxer-readahead-secs', '3600');
        dyn.setProperty('cache-secs', '3600');
        dyn.setProperty('demuxer-max-bytes', '512MiB');
      } else {
        dyn.setProperty('demuxer-readahead-secs', '1');
        dyn.setProperty('cache-secs', '10');
        dyn.setProperty('demuxer-max-bytes', '32MiB');
      }
      _cacheAggressive = aggressive;
    } catch (e) {
      debugPrint('设置缓存策略失败: $e');
    }
  }

  // ───────────────────────── 入口 ─────────────────────────

  /// 播放列表，从 [index] 处开始。
  /// - 首次 / 列表变更 → 建 Playlist 并 open
  /// - 同一批文件再调用 → 只 jump，瞬间切歌
  void play(
    List<FileModel> files,
    int index, {
    String? entityId,
    String? contextHint,
  }) {
    if (files.isEmpty) return;
    _entityId = entityId;
    _contextHint = contextHint;
    _playlist = files;
    _index = index.clamp(0, files.length - 1);
    _current = _playlist[_index];
    _player ??= Player();
    _playVersion++;

    final newPaths = files.map((f) => f.relativePath).toList(growable: false);
    final sameList = _loadedPaths != null && listEquals(_loadedPaths, newPaths);
    if (sameList) {
      _jumpToCurrent();
    } else {
      _loadPlaylist();
    }
    notifyListeners();
  }

  Future<void> next() async {
    if (_playlist.isEmpty) return;
    _index = _index < _playlist.length - 1 ? _index + 1 : 0;
    _current = _playlist[_index];
    if (_loadedPaths != null) {
      await _jumpToCurrent();
    } else {
      await _loadPlaylist();
    }
  }

  Future<void> prev() async {
    if (_playlist.isEmpty) return;
    _index = _index > 0 ? _index - 1 : _playlist.length - 1;
    _current = _playlist[_index];
    if (_loadedPaths != null) {
      await _jumpToCurrent();
    } else {
      await _loadPlaylist();
    }
  }

  // ───────────────────────── 快路径：只 jump ─────────────────────────

  /// 同一 Playlist 内切歌：复用已有管线，本地文件一般 <100ms 出声。
  Future<void> _jumpToCurrent() async {
    final player = _player;
    if (player == null) return;
    final seq = ++_loadSeq;
    _loading = true;
    _error = null;
    // 起播档：收紧预读，让首包尽快出声
    _applyCache(aggressive: false);
    notifyListeners();
    try {
      await player.jump(_index);
      if (seq != _loadSeq) return;
      if (!player.state.playing) await player.play();
    } catch (e) {
      if (seq == _loadSeq) {
        _error = e.toString();
        // 兜底：URL 可能已失效，下次强制重建管线
        _loadedPaths = null;
        _urlCache.clear();
      }
    } finally {
      if (seq == _loadSeq) {
        _loading = false;
        notifyListeners();
      }
      // jump 后 playing 可能已经是 true 不会再 emit，这里主动放开缓存
      Future.delayed(const Duration(milliseconds: 120), () {
        if (seq == _loadSeq) _applyCache(aggressive: true);
      });
    }
  }

  // ───────────────────────── 慢路径：重建 Playlist ─────────────────────────

  /// 首次加载 / 列表变更时重建管线：批量取 URL → open(Playlist) → jump。
  Future<void> _loadPlaylist() async {
    final files = _playlist;
    final player = _player;
    if (files.isEmpty || player == null) return;
    final seq = ++_loadSeq;
    _loading = true;
    _error = null;
    // 起播档：减小预读，加快首音
    _applyCache(aggressive: false);
    // open 新媒体前先取消 completed 订阅，避免替换旧媒体时触发跳歌
    _completedSub?.cancel();
    notifyListeners();
    try {
      await _ensureUrls(files, seq);
      if (seq != _loadSeq) return;

      final urls = files
          .map((f) => _urlCache[f.relativePath]?.url)
          .toList(growable: false);
      if (urls.any((u) => u == null || u.isEmpty)) {
        throw Exception('部分音频URL获取失败');
      }

      // 一次性构建整条 Playlist，之后所有切歌走 jump
      await player.open(
        Playlist(urls.map((u) => Media(u!)).toList(growable: false)),
        play: false,
      );
      _loadedPaths = files.map((f) => f.relativePath).toList(growable: false);
      if (seq != _loadSeq) return;

      await player.jump(_index);
      if (seq != _loadSeq) return;
      if (!player.state.playing) await player.play();
    } catch (e) {
      if (seq == _loadSeq) _error = e.toString();
    } finally {
      _subscribeCompleted();
      if (seq == _loadSeq) {
        _loading = false;
        notifyListeners();
      }
      Future.delayed(const Duration(milliseconds: 120), () {
        if (seq == _loadSeq) _applyCache(aggressive: true);
      });
    }
  }

  /// 批量补齐缺失（或过期）的 URL，切歌时不再发起请求。
  Future<void> _ensureUrls(List<FileModel> files, int seq) async {
    final missing = <FileModel>[];
    for (final f in files) {
      final c = _urlCache[f.relativePath];
      if (c == null || c.expired) missing.add(f);
    }
    if (missing.isEmpty) return;

    final resp = await FileService().getDownloadUrls(
      uris: missing.map((f) => f.relativePath).toList(growable: false),
      download: false,
      entity: _entityId,
    );
    if (seq != _loadSeq) return;

    final urls = resp['urls'] as List<dynamic>? ?? const [];
    // 接口按 uris 顺序返回，逐项回填
    for (var i = 0; i < missing.length && i < urls.length; i++) {
      final m = urls[i];
      if (m is! Map) continue;
      final u = m['url'] as String?;
      if (u != null && u.isNotEmpty) {
        _urlCache[missing[i].relativePath] = _CachedUrl(u);
      }
    }
  }

  // ───────────────────────── 订阅 / 其它接口 ─────────────────────────

  void _subscribeCompleted() {
    _completedSub?.cancel();
    _completedSub = _player?.stream.completed.listen((_) {
      final p = _player;
      if (p == null || !p.state.completed) return;
      final v = _playVersion;
      // 延迟执行并校验版本：期间若用户切换了新的播放会话则忽略，避免跳错歌
      Future.microtask(() {
        if (v != _playVersion) return;
        if (_playlist.length > 1) next();
      });
    });
    // 订阅 playing 流：系统暂停/恢复等异步状态变化时同步通知栏按钮，
    // 并在真正出声后把缓存档位放开到整首
    _playingSub?.cancel();
    _playingSub = _player?.stream.playing.listen((playing) {
      if (playing) _applyCache(aggressive: true);
      notifyListeners();
    });
  }

  void toggle() {
    final player = _player;
    if (player == null) return;
    if (player.state.playing) {
      player.pause();
    } else if (player.state.completed) {
      _playFromStartIfCompleted(player);
    } else {
      player.play();
    }
    notifyListeners();
  }

  /// 播放完毕（completed）状态下 play() 不会恢复，需先回到开头再播放。
  void _playFromStartIfCompleted(Player player) {
    if (player.state.completed) {
      player.seek(Duration.zero).then((_) => player.play());
    }
  }

  void resumePlay() {
    final player = _player;
    if (player == null) return;
    if (player.state.completed) {
      _playFromStartIfCompleted(player);
    } else {
      player.play();
    }
    notifyListeners();
  }

  void pause() {
    final player = _player;
    if (player == null || !player.state.playing) return;
    player.pause();
    notifyListeners();
  }

  Future<void> seek(Duration position) async {
    await _player?.seek(position);
    notifyListeners();
  }

  /// 真正退出：销毁播放器并清空状态。
  void stop() {
    _playVersion++;
    _completedSub?.cancel();
    _completedSub = null;
    _playingSub?.cancel();
    _playingSub = null;
    _player?.dispose();
    _player = null;
    _current = null;
    _playlist = const [];
    _index = 0;
    _loading = false;
    _error = null;
    _urlCache.clear();
    _loadedPaths = null;
    _cacheAggressive = false;
    notifyListeners();
  }
}

/// 缓存签名 URL（file service 返回的 URL 通常带时效，15 分钟后视为过期重取）
class _CachedUrl {
  final String url;
  final DateTime at;
  _CachedUrl(this.url) : at = DateTime.now();
  bool get expired => DateTime.now().difference(at).inMinutes > 15;
}