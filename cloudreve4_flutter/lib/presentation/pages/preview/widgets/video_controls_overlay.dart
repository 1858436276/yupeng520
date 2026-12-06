import 'dart:async';
import 'dart:io';
import 'dart:ui' show ImageFilter;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:window_manager/window_manager.dart';
import '../../../../core/utils/video_fullscreen.dart';
import '../../../../data/models/file_model.dart';
import '../../../widgets/toast_helper.dart';

/// 自定义视频控制栏叠加层（高仿大厂风格，全功能接入）
class VideoControlsOverlay extends StatefulWidget {
  final VideoState state;
  final String title;
  final List<FileModel>? playlist;
  final int playlistIndex;
  final Future<void> Function(FileModel file, Player player)? onSwitchVideo;
  final Future<void> Function(Player player)? onReload;
  final String aspectMode;
  final ValueChanged<String>? onSetAspect;
  final String hwdecMode;
  final ValueChanged<String>? onSetHwdec;
  final VoidCallback? onMiniPlayer;
  final VoidCallback? onCast;

  const VideoControlsOverlay({
    super.key,
    required this.state,
    required this.title,
    this.playlist,
    this.playlistIndex = 0,
    this.onSwitchVideo,
    this.onReload,
    this.aspectMode = 'original',
    this.onSetAspect,
    this.hwdecMode = 'auto',
    this.onSetHwdec,
    this.onMiniPlayer,
    this.onCast,
  });

  @override
  State<VideoControlsOverlay> createState() => _VideoControlsOverlayState();
}

class _VideoControlsOverlayState extends State<VideoControlsOverlay> with WindowListener {
  Player get player => widget.state.widget.controller.player;

  static const Color _themeGreen = Color(0xFFA8C65A);

  bool _controlsVisible = true;
  Timer? _hideTimer;
  bool _isLongPressing = false;
  double _rateBeforeLongPress = 1.0;

  bool _isSeeking = false;
  Duration _seekPosition = Duration.zero;

  // 进度平滑推进相关
  final ValueNotifier<Duration> _positionNotifier = ValueNotifier(Duration.zero);
  Timer? _positionTimer;
  StreamSubscription<Duration>? _positionSub;

  bool _isFullscreen = false;
  late int _playlistIndex;
  late String _title;

  _VideoOrientation _orientation = _VideoOrientation.auto;
  bool _userOrientationOverride = false;
  StreamSubscription<VideoParams>? _videoParamsSub;

  int _videoWidth = 0;
  int _videoHeight = 0;

  bool _locked = false;

  bool _verticalAdjusting = false;
  _VerticalZone _verticalZone = _VerticalZone.none;
  double _verticalDragStartDy = 0.0;
  double _verticalDragStartHeight = 1.0;
  double _brightness = 1.0;
  double _brightnessStart = 1.0;
  double _volumeStart = 0.0;
  double _volumeValue = 0.0;
  bool _showVerticalIndicator = false;
  Timer? _verticalIndicatorTimer;

  bool _dragSeeking = false;
  double _dragStartFraction = 0.0;
  double _dragStartDx = 0.0;
  Duration _dragBubblePosition = Duration.zero;

  int _playPauseFlashSerial = 0;
  bool _lastFlashIsPlaying = true;
  Timer? _playPauseFlashTimer;

  final FocusNode _focusNode = FocusNode();
  Timer? _mouseHoverTimer;

  Timer? _sleepTimer;
  bool _autoPlayNext = true;
  bool _stopAfterCurrent = false;
  StreamSubscription<bool>? _completedSub;

  String _currentSoundEffect = '原声';

  bool get _isDesktop => Platform.isWindows || Platform.isLinux || Platform.isMacOS;

  @override
  void initState() {
    super.initState();
    _playlistIndex = widget.playlistIndex;
    _title = widget.title;
    _startHideTimer();
    if (_isDesktop) windowManager.addListener(this);
    _initAutoOrientation();
    
    _completedSub = player.stream.completed.listen((completed) {
      if (completed) _handlePlaybackCompleted();
    });

    // 初始化并监听真实进度
    _positionNotifier.value = player.state.position;
    _positionSub = player.stream.position.listen((pos) {
      if (!_isSeeking && !_dragSeeking) {
        _positionNotifier.value = pos;
      }
    });

    // 每 200ms 平滑推进进度，解决 1 秒跳一下的问题
    _positionTimer = Timer.periodic(const Duration(milliseconds: 200), (timer) {
      if (mounted && player.state.playing && !_isSeeking && !_dragSeeking) {
        final current = _positionNotifier.value;
        final duration = player.state.duration;
        if (current < duration) {
          final next = current + const Duration(milliseconds: 200);
          _positionNotifier.value = next > duration ? duration : next;
        }
      }
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _focusNode.requestFocus();
      if (!_isFullscreen) _toggleFullscreen();
    });
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _mouseHoverTimer?.cancel();
    _verticalIndicatorTimer?.cancel();
    _playPauseFlashTimer?.cancel();
    _sleepTimer?.cancel();
    _videoParamsSub?.cancel();
    _completedSub?.cancel();
    _positionTimer?.cancel();
    _positionSub?.cancel();
    _positionNotifier.dispose();
    _focusNode.dispose();
    if (_isDesktop) windowManager.removeListener(this);
    
    if (_isFullscreen) {
      _doExitFullscreen();
    } else if (!_isDesktop) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.manual, overlays: SystemUiOverlay.values);
    }
    if (!_isDesktop) {
      SystemChrome.setPreferredOrientations([
        DeviceOrientation.portraitUp,
        DeviceOrientation.portraitDown,
      ]);
    }
    super.dispose();
  }

  // ========== 自动连播与定时关闭 ==========
  void _handlePlaybackCompleted() {
    if (_stopAfterCurrent) {
      player.pause();
      setState(() => _stopAfterCurrent = false);
      ToastHelper.info('播放完毕，已按设置关闭');
      return;
    }
    if (_autoPlayNext) {
      final playlist = widget.playlist;
      if (playlist != null && _playlistIndex < playlist.length - 1) {
        _switchVideo(playlist[_playlistIndex + 1], _playlistIndex + 1);
      }
    }
  }

  void _setSleepTimer(Duration? duration, {bool endOfCurrent = false}) {
    _sleepTimer?.cancel();
    _stopAfterCurrent = false;
    setState(() {});
    if (endOfCurrent) {
      _stopAfterCurrent = true;
      ToastHelper.info('已设置：播放完本集后关闭');
      return;
    }
    if (duration == null) return;
    _sleepTimer = Timer(duration, () {
      if (mounted) {
        player.pause();
        ToastHelper.info('定时时间到，已暂停播放');
        setState(() {});
      }
    });
    ToastHelper.success('已设置 ${duration.inMinutes} 分钟后关闭');
  }

  // ========== 屏幕方向 & 全屏 ==========
  void _initAutoOrientation() {
    if (_isDesktop) return;
    _videoParamsSub = player.stream.videoParams.listen((params) {
      final w = params.w;
      final h = params.h;
      if (w != null && h != null && w > 0 && h > 0) {
        setState(() {
          _videoWidth = w;
          _videoHeight = h;
        });
        if (_userOrientationOverride) return;
        final next = w > h ? _VideoOrientation.landscape : _VideoOrientation.portrait;
        if (_orientation != next) {
          _orientation = next;
          _applyOrientation();
        }
      }
    });
  }

  Future<void> _applyOrientation() async {
    if (_isDesktop) return;
    switch (_orientation) {
      case _VideoOrientation.portrait:
        await SystemChrome.setPreferredOrientations(
            [DeviceOrientation.portraitUp, DeviceOrientation.portraitDown]);
        break;
      case _VideoOrientation.landscape:
        await SystemChrome.setPreferredOrientations(
            [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
        break;
      case _VideoOrientation.auto:
        await SystemChrome.setPreferredOrientations(DeviceOrientation.values);
        break;
    }
  }

  void _toggleOrientation() {
    if (_isDesktop) return;
    _userOrientationOverride = true;
    final next = _orientation == _VideoOrientation.landscape
        ? _VideoOrientation.portrait
        : _VideoOrientation.landscape;
    setState(() => _orientation = next);
    _applyOrientation();
    _startHideTimer();
  }

  @override
  void onWindowEnterFullScreen() {
    if (!_isFullscreen && mounted) setState(() => _isFullscreen = true);
  }

  @override
  void onWindowLeaveFullScreen() {
    if (_isFullscreen && mounted) {
      setState(() => _isFullscreen = false);
      videoFullscreenNotifier.value = false;
    }
  }

  Future<void> _toggleFullscreen() async {
    if (_isFullscreen) {
      await _doExitFullscreen();
    } else {
      await _doEnterFullscreen();
    }
    if (mounted) setState(() {});
  }

  Future<void> _doEnterFullscreen() async {
    _isFullscreen = true;
    if (_isDesktop) {
      videoFullscreenNotifier.value = true;
      await windowManager.setFullScreen(true);
    } else {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky, overlays: []);
    }
  }

  Future<void> _doExitFullscreen() async {
    _isFullscreen = false;
    if (_isDesktop) {
      await windowManager.setFullScreen(false);
      videoFullscreenNotifier.value = false;
    } else {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.manual,
          overlays: SystemUiOverlay.values);
    }
  }

  void _onBack() {
    if (_isFullscreen) {
      _doExitFullscreen().then((_) {
        if (mounted) {
          setState(() {});
          Navigator.of(context).pop(); 
        }
      });
    } else {
      Navigator.of(context).pop();
    }
  }

  // ========== 显隐控制 ==========
  void _startHideTimer() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 3), () {
      if (mounted && !_isLongPressing) _hideControls();
    });
  }

  void _hideControls() => setState(() => _controlsVisible = false);

  void _showControls() {
    setState(() => _controlsVisible = true);
    _startHideTimer();
  }

  void _toggleControls() => _controlsVisible ? _hideControls() : _showControls();

  void _onLockToggle() {
    if (_locked) {
      _unlock();
    } else {
      _hideTimer?.cancel();
      _mouseHoverTimer?.cancel();
      setState(() {
        _locked = true;
        _controlsVisible = false;
      });
    }
  }

  void _unlock() {
    _hideTimer?.cancel();
    setState(() => _locked = false);
    _showControls();
  }

  // ========== 手势处理 ==========
  void _onVerticalDragStart(DragStartDetails details) {
    final width = MediaQuery.of(context).size.width;
    final dx = details.localPosition.dx;
    final zone = dx < width / 3
        ? _VerticalZone.brightness
        : dx > width * 2 / 3
            ? _VerticalZone.volume
            : _VerticalZone.none;
    if (zone == _VerticalZone.none) return;
    _hideTimer?.cancel();
    _mouseHoverTimer?.cancel();
    _verticalIndicatorTimer?.cancel();
    _verticalZone = zone;
    _verticalAdjusting = true;
    _verticalDragStartDy = details.localPosition.dy;
    _verticalDragStartHeight = MediaQuery.of(context).size.height;
    if (zone == _VerticalZone.brightness) {
      _brightnessStart = _brightness;
    } else {
      _volumeStart = player.state.volume;
      _volumeValue = _volumeStart;
    }
    setState(() => _showVerticalIndicator = true);
  }

  void _onVerticalDragUpdate(DragUpdateDetails details) {
    if (!_verticalAdjusting) return;
    final height = _verticalDragStartHeight;
    if (height <= 0) return;
    final delta = (_verticalDragStartDy - details.localPosition.dy) / height;
    if (_verticalZone == _VerticalZone.brightness) {
      _brightness = (_brightnessStart + delta).clamp(0.0, 1.0).toDouble();
    } else {
      _volumeValue = (_volumeStart + delta * 100).clamp(0.0, 100.0).toDouble();
      player.setVolume(_volumeValue);
    }
    setState(() {});
  }

  void _onVerticalDragEnd(DragEndDetails details) {
    if (!_verticalAdjusting) return;
    _verticalAdjusting = false;
    _verticalIndicatorTimer = Timer(const Duration(milliseconds: 800), () {
      if (mounted && _showVerticalIndicator) setState(() => _showVerticalIndicator = false);
    });
    _startHideTimer();
    if (_isDesktop) _startMouseHoverTimer();
  }

  void _onDragSeekStart(DragStartDetails details) {
    final dur = player.state.duration;
    if (dur.inMilliseconds <= 0) return;
    _hideTimer?.cancel();
    _mouseHoverTimer?.cancel();
    _dragStartDx = details.localPosition.dx;
    setState(() {
      _dragSeeking = true;
      _dragStartFraction = _positionNotifier.value.inMilliseconds / dur.inMilliseconds;
      _dragBubblePosition = _positionNotifier.value;
      _isSeeking = true;
      _seekPosition = _positionNotifier.value;
    });
  }

  void _onDragSeekUpdate(DragUpdateDetails details) {
    if (!_dragSeeking) return;
    final dur = player.state.duration;
    final width = MediaQuery.of(context).size.width;
    if (dur.inMilliseconds <= 0 || width <= 0) return;
    final delta = (details.localPosition.dx - _dragStartDx) / width;
    final target = (_dragStartFraction + delta).clamp(0.0, 1.0);
    final targetPos = Duration(milliseconds: (dur.inMilliseconds * target).round());
    setState(() {
      _seekPosition = targetPos;
      _dragBubblePosition = targetPos;
    });
  }

  void _onDragSeekEnd(DragEndDetails details) {
    if (!_dragSeeking) return;
    player.seek(_seekPosition);
    _positionNotifier.value = _seekPosition;
    setState(() {
      _dragSeeking = false;
      _isSeeking = false;
    });
    _startHideTimer();
    if (_isDesktop) _startMouseHoverTimer();
  }

  void _togglePlayPause() {
    final willPlay = !player.state.playing;
    player.playOrPause();
    setState(() {
      _lastFlashIsPlaying = willPlay;
      _playPauseFlashSerial++;
    });
    _playPauseFlashTimer?.cancel();
    _playPauseFlashTimer = Timer(const Duration(milliseconds: 700), () {
      if (mounted && _playPauseFlashSerial != 0) setState(() => _playPauseFlashSerial = 0);
    });
  }

  void _onLongPressStart() {
    _hideTimer?.cancel();
    _rateBeforeLongPress = player.state.rate;
    player.setRate(2.0);
    setState(() {
      _isLongPressing = true;
      _controlsVisible = false;
    });
  }

  void _onLongPressEnd() {
    player.setRate(_rateBeforeLongPress);
    setState(() {
      _isLongPressing = false;
      _controlsVisible = true;
    });
    _startHideTimer();
  }

  void _onMouseHover(PointerHoverEvent event) {
    if (_locked) return;
    if (!_controlsVisible) setState(() => _controlsVisible = true);
    _hideTimer?.cancel();
    _mouseHoverTimer?.cancel();
    _mouseHoverTimer = Timer(const Duration(seconds: 1), () {
      if (mounted && !_isLongPressing && !_isSeeking) _hideControls();
    });
  }

  void _onMouseExit(PointerExitEvent event) {
    _mouseHoverTimer?.cancel();
    _startHideTimer();
  }

  void _onKeyEvent(KeyEvent event) {
    if (event is! KeyDownEvent || _locked) return;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.space) {
      player.playOrPause();
    } else if (key == LogicalKeyboardKey.keyM) {
      _toggleMute();
    } else if (key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.numpadEnter) {
      _toggleFullscreen();
    } else if (key == LogicalKeyboardKey.escape && _isFullscreen) {
      _onBack();
    } else if (key == LogicalKeyboardKey.arrowLeft) {
      final pos = _positionNotifier.value - const Duration(seconds: 5);
      final target = pos < Duration.zero ? Duration.zero : pos;
      player.seek(target);
      _positionNotifier.value = target;
    } else if (key == LogicalKeyboardKey.arrowRight) {
      final pos = _positionNotifier.value + const Duration(seconds: 5);
      final target = pos > player.state.duration ? player.state.duration : pos;
      player.seek(target);
      _positionNotifier.value = target;
    } else if (key == LogicalKeyboardKey.arrowUp) {
      player.setVolume((player.state.volume + 5).clamp(0.0, 100.0).toDouble());
    } else if (key == LogicalKeyboardKey.arrowDown) {
      player.setVolume((player.state.volume - 5).clamp(0.0, 100.0).toDouble());
    }
  }

  void _toggleMute() {
    if (player.state.volume <= 0) {
      player.setVolume(100);
    } else {
      player.setVolume(0);
    }
  }

  void _startMouseHoverTimer() {
    _mouseHoverTimer?.cancel();
    _mouseHoverTimer = Timer(const Duration(seconds: 1), () {
      if (mounted && !_isLongPressing && !_isSeeking) _hideControls();
    });
  }

  // ========== 音效功能 ==========
  void _setSoundEffect(String effect) {
    setState(() => _currentSoundEffect = effect);
    try {
      final platform = player.platform;
      if (platform != null) {
        String filter = '';
        switch (effect) {
          case '低音增强':
            filter = "firequalizer=gain_entry='entry(32,6);entry(64,5);entry(125,3);entry(250,1);entry(500,0);entry(1000,0);entry(2000,0);entry(4000,0);entry(8000,0);entry(16000,0)'";
            break;
          case '人声增强':
            filter = "firequalizer=gain_entry='entry(32,-4);entry(64,-2);entry(125,0);entry(250,2);entry(500,4);entry(1000,5);entry(2000,4);entry(4000,2);entry(8000,0);entry(16000,-2)'";
            break;
          case '流行':
            filter = "firequalizer=gain_entry='entry(32,-2);entry(64,0);entry(125,2);entry(250,4);entry(500,2);entry(1000,0);entry(2000,2);entry(4000,4);entry(8000,2);entry(16000,0)'";
            break;
          case '摇滚':
            filter = "firequalizer=gain_entry='entry(32,5);entry(64,4);entry(125,2);entry(250,0);entry(500,-2);entry(1000,-2);entry(2000,0);entry(4000,2);entry(8000,4);entry(16000,5)'";
            break;
          case '原声':
          default:
            filter = "";
            break;
        }
        (platform as dynamic).setProperty('af', filter);
      }
    } catch (e) {
      debugPrint('设置音效失败: $e');
    }
  }

  void _showAudioEffectsPanel() {
    _hideTimer?.cancel();
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1E1E1E),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return SafeArea(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text('音效均衡器', style: Theme.of(context).textTheme.titleMedium?.copyWith(color: Colors.white, fontWeight: FontWeight.bold)),
                  ),
                  const Divider(height: 1, color: Colors.white12),
                  const SizedBox(height: 20),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Wrap(
                      spacing: 12, runSpacing: 12,
                      children: ['原声', '流行', '摇滚', '低音增强', '人声增强'].map((effect) {
                        final selected = _currentSoundEffect == effect;
                        return GestureDetector(
                          onTap: () {
                            _setSoundEffect(effect);
                            setModalState(() {});
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                            decoration: BoxDecoration(
                              color: selected ? _themeGreen.withValues(alpha: 0.2) : Colors.white.withValues(alpha: 0.08),
                              border: Border.all(color: selected ? _themeGreen : Colors.transparent, width: 1),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              effect,
                              style: TextStyle(color: selected ? _themeGreen : Colors.white70, fontSize: 14, fontWeight: selected ? FontWeight.bold : FontWeight.normal),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                  const SizedBox(height: 40),
                ],
              ),
            );
          },
        );
      },
    ).whenComplete(() => _startHideTimer());
  }

  // ========== 弹窗菜单 ==========
  void _showSpeedMenu() {
    _hideTimer?.cancel();
    final rates = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0, 2.5, 3.0];
    final currentRate = player.state.rate;
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1E1E1E),
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text('倍速播放',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: Colors.white, fontWeight: FontWeight.bold)),
            ),
            const Divider(height: 1, color: Colors.white12),
            Wrap(
              children: rates.map((rate) {
                final selected = (rate - currentRate).abs() < 0.01;
                return SizedBox(
                  width: MediaQuery.of(context).size.width / 4,
                  child: ListTile(
                    title: Text(
                      '${rate}x',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: selected ? _themeGreen : Colors.white70,
                        fontWeight: selected ? FontWeight.bold : FontWeight.normal,
                        fontSize: 15,
                      ),
                    ),
                    onTap: () {
                      player.setRate(rate);
                      Navigator.of(ctx).pop();
                      _startHideTimer();
                    },
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    ).whenComplete(() => _startHideTimer());
  }

  Future<void> _showPlaylist() async {
    final playlist = widget.playlist;
    if (playlist == null || playlist.isEmpty) return;
    _hideTimer?.cancel();
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF1E1E1E),
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                '选集 (${_playlistIndex + 1}/${playlist.length})',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: Colors.white, fontWeight: FontWeight.bold),
              ),
            ),
            const Divider(height: 1, color: Colors.white12),
            ConstrainedBox(
              constraints:
                  BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.55),
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: playlist.length,
                itemBuilder: (context, i) {
                  final file = playlist[i];
                  final selected = i == _playlistIndex;
                  return ListTile(
                    leading: Icon(
                      selected ? Icons.play_circle_fill : Icons.play_circle_outline,
                      color: selected ? _themeGreen : Colors.white54,
                    ),
                    title: Text(
                      file.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: selected ? _themeGreen : Colors.white70,
                        fontWeight: selected ? FontWeight.bold : FontWeight.normal,
                        fontSize: 14,
                      ),
                    ),
                    onTap: () {
                      Navigator.of(ctx).pop();
                      if (i != _playlistIndex) _switchVideo(file, i);
                    },
                  );
                },
              ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    ).whenComplete(() => _startHideTimer());
  }

  Future<void> _switchVideo(FileModel file, int index) async {
    _hideTimer?.cancel();
    setState(() {
      _playlistIndex = index;
      _title = file.name;
      _controlsVisible = true;
    });
    _positionNotifier.value = Duration.zero;
    try {
      await widget.onSwitchVideo?.call(file, player);
    } catch (e) {
      if (mounted) {
        ToastHelper.failure('切换失败：$e');
        setState(() => _controlsVisible = true);
      }
    }
    _startHideTimer();
  }

  // ========== 音轨与字幕切换面板 ==========
  void _showTrackMenu() {
    _hideTimer?.cancel();
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF1E1E1E),
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) {
        return SafeArea(
          child: DefaultTabController(
            length: 2,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const TabBar(
                  indicatorColor: _themeGreen,
                  labelColor: _themeGreen,
                  unselectedLabelColor: Colors.white70,
                  tabs: [
                    Tab(text: '音轨'),
                    Tab(text: '字幕'),
                  ],
                ),
                SizedBox(
                  height: 250,
                  child: StreamBuilder<Tracks>(
                    stream: player.stream.tracks,
                    initialData: player.state.tracks,
                    builder: (context, trackSnapshot) {
                      final tracks = trackSnapshot.data ?? player.state.tracks;

                      Widget buildList(List<dynamic> list, dynamic currentTrack,
                          Function(dynamic) onSelect) {
                        if (list.isEmpty) {
                          return const Center(
                            child: Text('暂无可用轨道',
                                style: TextStyle(color: Colors.white54)),
                          );
                        }
                        return ListView.builder(
                          shrinkWrap: true,
                          itemCount: list.length,
                          itemBuilder: (context, i) {
                            final track = list[i];
                            final selected = track.id == currentTrack?.id;
                            final name =
                                track.title ?? track.language ?? '轨道 ${i + 1}';
                            return ListTile(
                              title: Text(name,
                                  style: TextStyle(
                                      color: selected ? _themeGreen : Colors.white70)),
                              trailing: selected
                                  ? const Icon(Icons.check, color: _themeGreen, size: 20)
                                  : null,
                              onTap: () {
                                onSelect(track);
                                Navigator.of(ctx).pop();
                              },
                            );
                          },
                        );
                      }

                      return TabBarView(
                        children: [
                          buildList(tracks.audio, player.state.track.audio,
                              (t) => player.setAudioTrack(t)),
                          buildList(tracks.subtitle, player.state.track.subtitle,
                              (t) => player.setSubtitleTrack(t)),
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ).whenComplete(() => _startHideTimer());
  }

  // ========== 滑动设置面板 ==========
  void _showSettingsPanel() {
    _hideTimer?.cancel();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return DraggableScrollableSheet(
          initialChildSize: 0.85,
          minChildSize: 0.5,
          maxChildSize: 0.95,
          expand: false,
          builder: (context, scrollController) {
            return ClipRRect(
              borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 30, sigmaY: 30),
                child: Container(
                  color: Colors.black.withValues(alpha: 0.75),
                  child: Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 20, bottom: 16, left: 20, right: 20),
                        child: Row(
                          children: [
                            const Text('更多设置',
                                style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 20,
                                    fontWeight: FontWeight.bold)),
                            const Spacer(),
                            Container(
                              width: 36,
                              height: 4,
                              decoration: BoxDecoration(
                                  color: Colors.white24,
                                  borderRadius: BorderRadius.circular(2)),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: ListView(
                          controller: scrollController,
                          padding: const EdgeInsets.symmetric(horizontal: 20),
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: _buildLargeButton(
                                    icon: Icons.hd_outlined,
                                    label: '画质 · ${_videoHeight > 0 ? "${_videoHeight}P" : "自动"}',
                                    onTap: () => ToastHelper.info(
                                        '当前分辨率: ${_videoWidth}x$_videoHeight'),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: _buildLargeButton(
                                    icon: Icons.subtitles_outlined,
                                    label: '音轨 / 字幕',
                                    onTap: () {
                                      Navigator.of(ctx).pop();
                                      _showTrackMenu();
                                    },
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 28),
                            _buildSectionTitle('画面比例'),
                            Wrap(
                              spacing: 12,
                              runSpacing: 12,
                              children: [
                                _buildChip('适应', widget.aspectMode == 'original', () {
                                  widget.onSetAspect?.call('original');
                                  Navigator.of(ctx).pop();
                                }),
                                _buildChip('铺满', widget.aspectMode == 'fill', () {
                                  widget.onSetAspect?.call('fill');
                                  Navigator.of(ctx).pop();
                                }),
                                _buildChip('16:9', widget.aspectMode == '16:9', () {
                                  widget.onSetAspect?.call('16:9');
                                  Navigator.of(ctx).pop();
                                }),
                                _buildChip('4:3', widget.aspectMode == '4:3', () {
                                  widget.onSetAspect?.call('4:3');
                                  Navigator.of(ctx).pop();
                                }),
                              ],
                            ),
                            const SizedBox(height: 28),
                            _buildSectionTitle('解码方式 (硬/软解)'),
                            Wrap(
                              spacing: 12,
                              runSpacing: 12,
                              children: [
                                _buildChip('硬解码 (Auto)', widget.hwdecMode == 'auto', () {
                                  widget.onSetHwdec?.call('auto');
                                  Navigator.of(ctx).pop();
                                }),
                                _buildChip('软解码 (No)', widget.hwdecMode == 'no', () {
                                  widget.onSetHwdec?.call('no');
                                  Navigator.of(ctx).pop();
                                }),
                              ],
                            ),
                            const SizedBox(height: 28),
                            _buildSectionTitle('定时关闭'),
                            Wrap(
                              spacing: 12,
                              runSpacing: 12,
                              children: [
                                _buildChip('关', _sleepTimer == null && !_stopAfterCurrent, () {
                                  _setSleepTimer(null);
                                  Navigator.of(ctx).pop();
                                }),
                                _buildChip('本集完', _stopAfterCurrent, () {
                                  _setSleepTimer(null, endOfCurrent: true);
                                  Navigator.of(ctx).pop();
                                }),
                                _buildChip('15分', false, () {
                                  _setSleepTimer(const Duration(minutes: 15));
                                  Navigator.of(ctx).pop();
                                }),
                                _buildChip('30分', false, () {
                                  _setSleepTimer(const Duration(minutes: 30));
                                  Navigator.of(ctx).pop();
                                }),
                                _buildChip('60分', false, () {
                                  _setSleepTimer(const Duration(minutes: 60));
                                  Navigator.of(ctx).pop();
                                }),
                              ],
                            ),
                            const SizedBox(height: 28),
                            _buildSectionTitle('自动连播'),
                            Wrap(
                              spacing: 12,
                              runSpacing: 12,
                              children: [
                                _buildChip('开启', _autoPlayNext, () {
                                  setState(() => _autoPlayNext = true);
                                  Navigator.of(ctx).pop();
                                }),
                                _buildChip('关闭', !_autoPlayNext, () {
                                  setState(() => _autoPlayNext = false);
                                  Navigator.of(ctx).pop();
                                }),
                              ],
                            ),
                            const SizedBox(height: 36),
                            Wrap(
                              spacing: 12,
                              runSpacing: 12,
                              children: [
                                _buildActionButton(Icons.info_outline, '技术信息', () {
                                  Navigator.of(ctx).pop();
                                  ToastHelper.info(
                                      '分辨率: ${_videoWidth}x$_videoHeight | 当前时间: ${_formatDuration(_positionNotifier.value)}');
                                }),
                                _buildActionButton(Icons.copy, '复制剧名', () {
                                  Clipboard.setData(ClipboardData(text: _title));
                                  ToastHelper.success('已复制');
                                  Navigator.of(ctx).pop();
                                }),
                              ],
                            ),
                            const SizedBox(height: 40),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    ).whenComplete(() => _startHideTimer());
  }

  Widget _buildSectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Text(title,
          style: const TextStyle(
              color: Colors.white70, fontSize: 14, fontWeight: FontWeight.w500)),
    );
  }

  Widget _buildLargeButton({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.white12),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: Colors.white70, size: 18),
            const SizedBox(width: 8),
            Text(label, style: const TextStyle(color: Colors.white, fontSize: 14)),
          ],
        ),
      ),
    );
  }

  Widget _buildChip(String label, bool selected, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
        decoration: BoxDecoration(
          color: selected
              ? _themeGreen.withValues(alpha: 0.2)
              : Colors.white.withValues(alpha: 0.08),
          border: Border.all(
              color: selected ? _themeGreen : Colors.transparent, width: 1),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? _themeGreen : Colors.white70,
            fontSize: 14,
            fontWeight: selected ? FontWeight.bold : FontWeight.normal,
          ),
        ),
      ),
    );
  }

  Widget _buildActionButton(IconData icon, String label, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: (MediaQuery.of(context).size.width - 52) / 2,
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: Colors.white70, size: 18),
            const SizedBox(width: 8),
            Text(label, style: const TextStyle(color: Colors.white70, fontSize: 14)),
          ],
        ),
      ),
    );
  }

  // ========== UI 构建 ==========
  @override
  Widget build(BuildContext context) {
    Widget overlay = GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: _locked ? _unlock : _toggleControls,
      onDoubleTap: _locked ? null : _toggleFullscreen,
      onVerticalDragStart: _locked ? null : _onVerticalDragStart,
      onVerticalDragUpdate: _locked ? null : _onVerticalDragUpdate,
      onVerticalDragEnd: _locked ? null : _onVerticalDragEnd,
      onHorizontalDragStart: _locked ? null : _onDragSeekStart,
      onHorizontalDragUpdate: _locked ? null : _onDragSeekUpdate,
      onHorizontalDragEnd: _locked ? null : _onDragSeekEnd,
      onLongPressStart: _locked ? null : (_) => _onLongPressStart(),
      onLongPressEnd: _locked ? null : (_) => _onLongPressEnd(),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (_dragSeeking)
            Center(child: _DragSeekBubble(text: _formatDuration(_dragBubblePosition))),
          if (_playPauseFlashSerial != 0)
            Center(
              child: _PlayPauseFlash(
                key: ValueKey(_playPauseFlashSerial),
                isPlaying: _lastFlashIsPlaying,
              ),
            ),
          if (_isLongPressing)
            Center(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                decoration: BoxDecoration(
                    color: Colors.black54, borderRadius: BorderRadius.circular(8)),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.fast_forward, color: Colors.white, size: 20),
                    const SizedBox(width: 8),
                    Text('2.0x 快进中',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          shadows: [
                            Shadow(
                                color: Colors.black.withValues(alpha: 0.5),
                                blurRadius: 4)
                          ],
                        )),
                  ],
                ),
              ),
            ),
          StreamBuilder<bool>(
            stream: player.stream.buffering,
            initialData: player.state.buffering,
            builder: (context, snapshot) {
              if (!(snapshot.data ?? player.state.buffering)) {
                return const SizedBox.shrink();
              }
              return Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const CircularProgressIndicator(color: Colors.white70),
                    const SizedBox(height: 10),
                    Text('网络不佳，正在缓冲…',
                        style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.9),
                            fontSize: 14)),
                  ],
                ),
              );
            },
          ),
          StreamBuilder<bool>(
            stream: player.stream.completed,
            builder: (context, snapshot) {
              if (!(snapshot.data ?? false)) return const SizedBox.shrink();
              return ValueListenableBuilder<Duration>(
                valueListenable: _positionNotifier,
                builder: (context, pos, _) {
                  if (pos < player.state.duration) {
                    return const SizedBox.shrink();
                  }
                  return Center(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        player.seek(Duration.zero);
                        _positionNotifier.value = Duration.zero;
                        player.play();
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 14),
                        decoration: BoxDecoration(
                            color: Colors.black45,
                            borderRadius: BorderRadius.circular(12)),
                        child: const Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.replay_circle_filled_outlined,
                                color: Colors.white, size: 58),
                            SizedBox(height: 6),
                            Text('重播',
                                style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600)),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              );
            },
          ),
          AnimatedOpacity(
            opacity: _controlsVisible ? 1.0 : 0.0,
            duration: const Duration(milliseconds: 250),
            child: IgnorePointer(
              ignoring: !_controlsVisible,
              child: Column(
                children: [
                  _buildTopBar(),
                  const Spacer(),
                  _buildBottomBar(),
                ],
              ),
            ),
          ),
          if (_isDesktop)
            AnimatedOpacity(
              opacity: _controlsVisible ? 0.4 : 0.0,
              duration: const Duration(milliseconds: 250),
              child: IgnorePointer(
                ignoring: !_controlsVisible,
                child: _buildShortcutsHint(),
              ),
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.only(left: 12),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _onLockToggle,
                child: Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: Colors.black38,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white38, width: 1),
                  ),
                  child: Icon(_locked ? Icons.lock : Icons.lock_open,
                      color: Colors.white, size: 22),
                ),
              ),
            ),
          ),
          if (_locked)
            Center(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                decoration: BoxDecoration(
                    color: Colors.black54, borderRadius: BorderRadius.circular(10)),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.lock, color: Colors.white, size: 18),
                    SizedBox(width: 8),
                    Text('已锁定 · 轻点屏幕解锁',
                        style: TextStyle(color: Colors.white, fontSize: 14)),
                  ],
                ),
              ),
            ),
          if (_showVerticalIndicator && !_locked)
            Center(
              child: _AdjustIndicator(
                icon: _verticalZone == _VerticalZone.brightness
                    ? Icons.brightness_6
                    : Icons.volume_up,
                label: _verticalZone == _VerticalZone.brightness
                    ? '${(_brightness * 100).round()}%'
                    : '${_volumeValue.round()}%',
                fraction: _verticalZone == _VerticalZone.brightness
                    ? _brightness
                    : _volumeValue / 100,
              ),
            ),
          if (_brightness < 0.999)
            Positioned.fill(
              child: IgnorePointer(
                child: ColoredBox(
                  color: Colors.black.withValues(
                      alpha: ((1 - _brightness) * 0.9).clamp(0.0, 1.0).toDouble()),
                ),
              ),
            ),
        ],
      ),
    );

    if (_isDesktop) {
      overlay = MouseRegion(
        onHover: _onMouseHover,
        onExit: _onMouseExit,
        child: KeyboardListener(
          focusNode: _focusNode,
          onKeyEvent: _onKeyEvent,
          child: overlay,
        ),
      );
    }

    return PopScope(
      canPop: !_isFullscreen,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _onBack();
      },
      child: overlay,
    );
  }

  // 顶栏：主标题为文件名，副标题显示详细信息
  Widget _buildTopBar() {
    String fileName = _title;
    String ext = '';
    final dotIndex = fileName.lastIndexOf('.');
    if (dotIndex > 0) {
      ext = fileName.substring(dotIndex + 1).toUpperCase();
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
        right: 8,
        bottom: 8,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconButton(
            icon: const Icon(Icons.arrow_back_ios_new, color: Colors.white, size: 20),
            onPressed: _onBack,
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  fileName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    if (ext.isNotEmpty)
                      Container(
                        margin: const EdgeInsets.only(right: 8),
                        padding:
                            const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(ext,
                            style: const TextStyle(color: Colors.white70, fontSize: 11)),
                      ),
                    if (_videoHeight > 0)
                      Container(
                        margin: const EdgeInsets.only(right: 8),
                        padding:
                            const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text('${_videoHeight}P',
                            style: const TextStyle(color: Colors.white70, fontSize: 11)),
                      ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        '${_playlistIndex + 1}/${widget.playlist?.length ?? 1}',
                        style: const TextStyle(color: Colors.white70, fontSize: 11),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (widget.onCast != null)
            IconButton(
              icon: const Icon(Icons.cast, color: Colors.white, size: 24),
              onPressed: widget.onCast,
            ),
          if (widget.onMiniPlayer != null)
            IconButton(
              icon: const Icon(Icons.picture_in_picture_alt_outlined,
                  color: Colors.white, size: 24),
              onPressed: widget.onMiniPlayer,
            ),
          IconButton(
            icon: const Icon(Icons.favorite, color: Colors.white, size: 24),
            onPressed: () => ToastHelper.success('已加入收藏'),
          ),
          IconButton(
            icon: const Icon(Icons.more_horiz, color: Colors.white, size: 24),
            onPressed: () {},
          ),
        ],
      ),
    );
  }

  // 底栏：大圆角深色卡片
  Widget _buildBottomBar() {
    // 拦截底栏点击事件，防止点击到空白处触发隐藏控制栏
    return GestureDetector(
      onTap: () {}, 
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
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
              children: [
                // 【修复】使用 ValueListenableBuilder 监听实时平滑进度
                ValueListenableBuilder<Duration>(
                  valueListenable: _positionNotifier,
                  builder: (context, pos, _) {
                    final displayPos = _isSeeking ? _seekPosition : pos;
                    return Text(
                      _formatDuration(displayPos),
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          fontFeatures: [FontFeature.tabularFigures()]),
                    );
                  },
                ),
                const SizedBox(width: 12),
                Expanded(child: _buildSeekBar()),
                const SizedBox(width: 12),
                // 【修复】剩余时间同样使用监听
                ValueListenableBuilder<Duration>(
                  valueListenable: _positionNotifier,
                  builder: (context, pos, _) {
                    final displayPos = _isSeeking ? _seekPosition : pos;
                    final remaining = player.state.duration - displayPos;
                    return Text(
                      '-${_formatDuration(remaining.isNegative ? Duration.zero : remaining)}',
                      style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 13,
                          fontFeatures: [FontFeature.tabularFigures()]),
                    );
                  },
                ),
                const SizedBox(width: 4),
                IconButton(
                  icon: Icon(_isFullscreen ? Icons.fullscreen_exit : Icons.fullscreen,
                      color: Colors.white, size: 24),
                  onPressed: _toggleFullscreen,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                IconButton(
                  icon: Icon(
                      player.state.playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                      color: Colors.white,
                      size: 32),
                  onPressed: _togglePlayPause,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    physics: const BouncingScrollPhysics(),
                    child: Row(
                      children: [
                        if (widget.onCast != null) ...[
                          _buildPillButton(
                              icon: Icons.cast,
                              label: '投屏',
                              onTap: widget.onCast!),
                          const SizedBox(width: 8),
                        ],
                        if (widget.playlist != null && widget.playlist!.length > 1)
                          _buildPillButton(
                              icon: Icons.grid_view_rounded,
                              label: '选集',
                              onTap: _showPlaylist),
                        const SizedBox(width: 8),
                        _buildPillButton(
                            icon: Icons.speed_rounded,
                            label: '${player.state.rate}x',
                            onTap: _showSpeedMenu),
                        const SizedBox(width: 8),
                        _buildPillButton(
                            icon: Icons.graphic_eq_rounded,
                            label: '音效',
                            onTap: _showAudioEffectsPanel),
                        const SizedBox(width: 8),
                        _buildPillButton(
                            icon: Icons.hd_outlined,
                            label: _videoHeight > 0 ? '${_videoHeight}P' : '画质',
                            onTap: () => ToastHelper.info(
                                '当前分辨率: ${_videoWidth}x$_videoHeight')),
                        const SizedBox(width: 8),
                        _buildPillButton(
                            icon: Icons.subtitles_outlined,
                            label: '音轨',
                            onTap: _showTrackMenu),
                        const SizedBox(width: 8),
                        if (!_isDesktop) ...[
                          _buildPillButton(
                              icon: Icons.screen_rotation_rounded,
                              label: '旋转',
                              onTap: _toggleOrientation),
                          const SizedBox(width: 8),
                        ],
                        _buildPillButton(
                            icon: Icons.settings_rounded,
                            label: '设置',
                            onTap: _showSettingsPanel),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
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
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Colors.white12),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: Colors.white, size: 14),
            const SizedBox(width: 4),
            Text(label,
                style: const TextStyle(
                    color: Colors.white, fontSize: 13, fontWeight: FontWeight.w500)),
          ],
        ),
      ),
    );
  }

  Widget _buildSeekBar() {
    return StreamBuilder<Duration>(
      stream: player.stream.duration,
      initialData: player.state.duration,
      builder: (context, durSnapshot) {
        final duration = durSnapshot.data ?? Duration.zero;
        return ValueListenableBuilder<Duration>(
          valueListenable: _positionNotifier,
          builder: (context, pos, _) {
            final displayPos = _isSeeking ? _seekPosition : pos;
            final value = duration.inMilliseconds > 0
                ? displayPos.inMilliseconds / duration.inMilliseconds
                : 0.0;
            return SizedBox(
              height: 20,
              child: SliderTheme(
                data: SliderThemeData(
                  trackHeight: 3,
                  thumbShape: RoundSliderThumbShape(
                      enabledThumbRadius: _isSeeking ? 8 : 5),
                  overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
                  activeTrackColor: Colors.white,
                  inactiveTrackColor: Colors.white.withValues(alpha: 0.3),
                  thumbColor: Colors.white,
                  overlayColor: Colors.white.withValues(alpha: 0.2),
                ),
                child: Slider(
                  value: value.clamp(0.0, 1.0).toDouble(),
                  onChangeStart: (v) {
                    _hideTimer?.cancel();
                    _mouseHoverTimer?.cancel();
                    setState(() {
                      _isSeeking = true;
                      _seekPosition = Duration(milliseconds: (duration.inMilliseconds * v).round());
                    });
                  },
                  onChanged: (v) {
                    setState(() {
                      _seekPosition = Duration(milliseconds: (duration.inMilliseconds * v).round());
                    });
                  },
                  onChangeEnd: (v) {
                    final target = Duration(milliseconds: (duration.inMilliseconds * v).round());
                    player.seek(target);
                    // 同步更新本地 notifier，防止界面因等待流更新而产生回弹闪烁
                    _positionNotifier.value = target;
                    Future.delayed(const Duration(milliseconds: 300), () {
                      if (mounted && _isSeeking) {
                        setState(() => _isSeeking = false);
                      }
                    });
                    _startHideTimer();
                    if (_isDesktop) _startMouseHoverTimer();
                  },
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildShortcutsHint() {
    const shortcuts = [
      ('Space', '暂停/播放'),
      ('M', '静音'),
      ('Enter', '全屏'),
      ('Esc', '退出全屏'),
      ('←→', '快退/快进 5s'),
      ('↑↓', '音量 ±5'),
    ];
    return Align(
      alignment: Alignment.centerRight,
      child: Padding(
        padding: EdgeInsets.only(
            right: 12, top: MediaQuery.of(context).padding.top + 48),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: Colors.black38,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: shortcuts.map((s) {
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 1.5),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 42,
                      child: Text(s.$1,
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              fontFamily: 'monospace')),
                    ),
                    Text(s.$2,
                        style: const TextStyle(color: Colors.white70, fontSize: 10)),
                  ],
                ),
              );
            }).toList(),
          ),
        ),
      ),
    );
  }

  String _formatDuration(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return h > 0 ? '$h:$m:$s' : '$m:$s';
  }
}

// ================= 辅助组件 =================
enum _VerticalZone { none, brightness, volume }

enum _VideoOrientation { auto, portrait, landscape }

class _AdjustIndicator extends StatelessWidget {
  final IconData icon;
  final String label;
  final double fraction;

  const _AdjustIndicator({
    required this.icon,
    required this.label,
    required this.fraction,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 148,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: Colors.black54,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: Colors.white, size: 26),
          const SizedBox(height: 6),
          Text(label,
              style: const TextStyle(
                  color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          SizedBox(
            height: 64,
            child: Stack(
              alignment: Alignment.bottomCenter,
              children: [
                Container(
                  width: 5,
                  decoration: BoxDecoration(
                      color: Colors.white24, borderRadius: BorderRadius.circular(3)),
                ),
                FractionallySizedBox(
                  heightFactor: fraction.clamp(0.0, 1.0).toDouble(),
                  child: Container(
                    width: 5,
                    decoration: BoxDecoration(
                        color: const Color(0xFFA8C65A),
                        borderRadius: BorderRadius.circular(3)),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DragSeekBubble extends StatelessWidget {
  final String text;

  const _DragSeekBubble({required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.black54,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.schedule, color: Colors.white, size: 16),
          const SizedBox(width: 6),
          Text(text,
              style: const TextStyle(
                  color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}

class _PlayPauseFlash extends StatefulWidget {
  final bool isPlaying;

  const _PlayPauseFlash({super.key, required this.isPlaying});

  @override
  State<_PlayPauseFlash> createState() => _PlayPauseFlashState();
}

class _PlayPauseFlashState extends State<_PlayPauseFlash>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 620),
    )..forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final progress = CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic);
    return FadeTransition(
      opacity: Tween<double>(begin: 1, end: 0).animate(progress),
      child: ScaleTransition(
        scale: Tween<double>(begin: 0.72, end: 1.15).animate(progress),
        child: Container(
          width: 78,
          height: 78,
          decoration: const BoxDecoration(color: Colors.black45, shape: BoxShape.circle),
          child: Icon(
            widget.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
            color: Colors.white,
            size: 46,
          ),
        ),
      ),
    );
  }
}