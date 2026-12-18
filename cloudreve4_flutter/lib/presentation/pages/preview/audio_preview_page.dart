import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import '../../../data/models/file_model.dart';
import '../../../services/music_player_controller.dart';
import '../../widgets/thumbnail_image.dart';
import '../../widgets/toast_helper.dart';

/// 音频预览页面：播放器由全局 MusicPlayerController 管理，
/// 退出本页后音乐继续播放并弹出悬浮播放球。
class AudioPreviewPage extends StatefulWidget {
  final FileModel file;
  final String? entityId;
  final String? contextHint;

  final List<FileModel>? files;
  final int initialIndex;

  final bool resume;

  const AudioPreviewPage({
    super.key,
    required this.file,
    this.entityId,
    this.contextHint,
    this.files,
    this.initialIndex = 0,
    this.resume = false,
  });

  @override
  State<AudioPreviewPage> createState() => _AudioPreviewPageState();
}

class _AudioPreviewPageState extends State<AudioPreviewPage> {
  static const Color _bg = Color(0xFF0D0D16);

  @override
  void initState() {
    super.initState();
    MusicPlayerController.instance.setAudioPageVisible(true);
    if (widget.resume) return;
    final files = (widget.files != null && widget.files!.isNotEmpty)
        ? widget.files!
        : [widget.file];
    final index = widget.initialIndex.clamp(0, files.length - 1);
    MusicPlayerController.instance.play(
      files,
      index,
      entityId: widget.entityId,
      contextHint: widget.contextHint,
    );
  }

  @override
  void dispose() {
    MusicPlayerController.instance.setAudioPageVisible(false);
    super.dispose();
  }

  void _retry() {
    final files = (widget.files != null && widget.files!.isNotEmpty)
        ? widget.files!
        : [widget.file];
    final current = MusicPlayerController.instance.current ?? widget.file;
    var index = files.indexWhere((f) => f.id == current.id);
    if (index < 0) index = widget.initialIndex.clamp(0, files.length - 1);
    MusicPlayerController.instance.play(
      files,
      index,
      entityId: widget.entityId,
      contextHint: widget.contextHint,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        toolbarHeight: 62,
        systemOverlayStyle: SystemUiOverlayStyle.light,
        leading: Padding(
          padding: const EdgeInsets.only(left: 6),
          child: IconButton(
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 30),
            color: Colors.white,
            tooltip: '收起',
          ),
        ),
        title: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '正在播放',
              style: TextStyle(
                fontSize: 11,
                letterSpacing: 3,
                fontWeight: FontWeight.w500,
                color: Colors.white.withValues(alpha: 0.5),
              ),
            ),
            const SizedBox(height: 3),
            ListenableBuilder(
              listenable: MusicPlayerController.instance,
              builder: (context, _) {
                final name =
                    MusicPlayerController.instance.current?.name ??
                        widget.file.name;
                return Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                    letterSpacing: 0.3,
                  ),
                );
              },
            ),
          ],
        ),
      ),
      body: ListenableBuilder(
        listenable: MusicPlayerController.instance,
        builder: (context, _) {
          final controller = MusicPlayerController.instance;
          final player = controller.player;

          if (player == null) {
            return const _PreviewBackdrop(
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

          if (controller.error != null && controller.error!.isNotEmpty) {
            return _PreviewBackdrop(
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
                        Icons.music_off_rounded,
                        size: 44,
                        color: Colors.white54,
                      ),
                    ),
                    const SizedBox(height: 22),
                    Text(
                      controller.error!,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        height: 1.5,
                        color: Colors.white.withValues(alpha: 0.7),
                      ),
                    ),
                    const SizedBox(height: 26),
                    FilledButton.icon(
                      onPressed: _retry,
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                      label: const Text('重试'),
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFFA8C65A),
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

          return AudioPlayerWidget(
            player: player,
            initialFile: controller.current ?? widget.file,
            playlist: (widget.files != null && widget.files!.isNotEmpty)
                ? widget.files!
                : controller.playlist.isNotEmpty
                    ? controller.playlist
                    : [widget.file],
            initialIndex: widget.initialIndex,
            entityId: widget.entityId,
            contextHint: widget.contextHint,
          );
        },
      ),
    );
  }
}

/// 加载 / 错误态的深色渐变背景
class _PreviewBackdrop extends StatelessWidget {
  final Widget child;

  const _PreviewBackdrop({required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF14142A), Color(0xFF0D0D16)],
        ),
      ),
      child: Center(child: child),
    );
  }
}

/// 音频播放器组件（融合视频大厂风格）
class AudioPlayerWidget extends StatefulWidget {
  final Player player;
  final FileModel initialFile;
  final List<FileModel> playlist;
  final int initialIndex;
  final String? entityId;
  final String? contextHint;

  const AudioPlayerWidget({
    super.key,
    required this.player,
    required this.initialFile,
    required this.playlist,
    this.initialIndex = 0,
    this.entityId,
    this.contextHint,
  });

  @override
  State<AudioPlayerWidget> createState() => _AudioPlayerWidgetState();
}

class _AudioPlayerWidgetState extends State<AudioPlayerWidget> {
  static const Color _themeGreen = Color(0xFFA8C65A);

  Player get _player => widget.player;

  late int _currentIndex;
  late FileModel _currentFile;
  bool _isLoading = false;

  /// 用户主动切歌后、Controller 尚未追上的目标 index。
  int? _pendingIndex;

  /// 切歌开始时旧歌的播放状态快照。
  bool _pendingPlayingSnapshot = false;

  /// 背景图使用的文件（滞后于封面）
  FileModel? _backdropFile;
  Timer? _backdropTimer;

  /// 进度条拖动状态
  bool _dragging = false;
  double _dragPositionMs = 0;

  /// 封面滑动切换状态
  bool _artDragging = false;
  double _artDragOffset = 0;

  /// 封面模式：true 为黑胶旋转模式，false 为圆角卡片模式
  bool _isVinylMode = true;

  // --- 音效状态 ---
  String _currentSoundEffect = '原声';

  // --- 定时关闭状态 ---
  Timer? _sleepTimer;

  @override
  void initState() {
    super.initState();
    _currentFile = widget.initialFile;
    _currentIndex = widget.initialIndex;
    _backdropFile = widget.initialFile;
    MusicPlayerController.instance.addListener(_onControllerChanged);
  }

  @override
  void dispose() {
    MusicPlayerController.instance.removeListener(_onControllerChanged);
    _backdropTimer?.cancel();
    _sleepTimer?.cancel();
    super.dispose();
  }

  // ───────────────────────── 切歌控制 ─────────────────────────

  void _switchTo(int index) {
    if (index < 0 || index >= widget.playlist.length) return;
    if (index == _currentIndex) return;

    final target = widget.playlist[index];
    setState(() {
      _currentIndex = index;
      _currentFile = target;
      _pendingIndex = index;
      _pendingPlayingSnapshot = _player.state.playing;
      _isLoading = true;
      _dragging = false;
      _dragPositionMs = 0;
      _artDragOffset = 0;
    });

    // 直接调用，无需 unawaited 包装（因为该方法本身返回 void）
    MusicPlayerController.instance.play(
      widget.playlist,
      index,
      entityId: widget.entityId,
      contextHint: widget.contextHint,
    );
  }

  void _handleNext() {
    if (_currentIndex >= widget.playlist.length - 1) return;
    _switchTo(_currentIndex + 1);
  }

  void _handlePrev() {
    if (_currentIndex <= 0) return;
    _switchTo(_currentIndex - 1);
  }

  void _handlePlayPlaylist(int index) => _switchTo(index);

  void _onControllerChanged() {
    if (!mounted) return;
    final controller = MusicPlayerController.instance;
    final current = controller.current;
    _isLoading = controller.loading;

    if (current == null) return;

    if (current.id == _currentFile.id) {
      if (_pendingIndex != null) {
        setState(() {
          _pendingIndex = null;
          _pendingPlayingSnapshot = false;
        });
        _backdropTimer?.cancel();
        _backdropTimer = Timer(const Duration(milliseconds: 350), () {
          if (mounted && _backdropFile?.id != _currentFile.id) {
            setState(() => _backdropFile = _currentFile);
          }
        });
      }
      return;
    }

    if (_pendingIndex != null) return;

    final idx = widget.playlist.indexWhere((f) => f.id == current.id);
    setState(() {
      if (idx != -1) _currentIndex = idx;
      _currentFile = current;
    });
  }

  // ───────────────────────── 构建 ─────────────────────────

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        _buildBackdrop(),
        SafeArea(
          top: false,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final topInset =
                  kToolbarHeight + MediaQuery.paddingOf(context).top + 8;
              final availableHeight =
                  math.max(0.0, constraints.maxHeight - topInset);
              final coverSize = math
                  .min(
                    constraints.maxWidth * 0.75,
                    math.max(150.0, availableHeight * 0.42),
                  )
                  .clamp(160.0, 320.0)
                  .toDouble();

              return SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                padding: EdgeInsets.fromLTRB(24, topInset, 24, 24),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: math.max(0.0, availableHeight - 24),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      _buildArtwork(coverSize),
                      const SizedBox(height: 34),
                      _buildTitle(),
                      const Spacer(),
                      _buildBottomBar(),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  // ───────────────────────── 背景 ─────────────────────────

  Widget _buildBackdrop() {
    return Stack(
      fit: StackFit.expand,
      children: [
        Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Color(0xFF14142A),
                Color(0xFF0D0D16),
                Color(0xFF1B0F1E),
              ],
              stops: [0.0, 0.55, 1.0],
            ),
          ),
        ),
        RepaintBoundary(
          child: ImageFiltered(
            imageFilter: ImageFilter.blur(
              sigmaX: 16,
              sigmaY: 16,
              tileMode: TileMode.decal,
            ),
            child: Transform.scale(
              scale: 1.12,
              child: Opacity(
                opacity: 0.45,
                child: ThumbnailImage(
                  file: _backdropFile ?? _currentFile,
                  contextHint: widget.contextHint,
                  borderRadius: 0,
                  fit: BoxFit.cover,
                ),
              ),
            ),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                const Color(0xFF0D0D16).withValues(alpha: 0.55),
                const Color(0xFF0D0D16).withValues(alpha: 0.85),
                const Color(0xFF0D0D16).withValues(alpha: 0.97),
              ],
              stops: const [0.0, 0.5, 1.0],
            ),
          ),
        ),
      ],
    );
  }

  // ───────────────────────── 封面 ─────────────────────────

  Widget _buildArtwork(double size) {
    final canPrev = _currentIndex > 0;
    final canNext = _currentIndex < widget.playlist.length - 1;

    return StreamBuilder<bool>(
      stream: _player.stream.playing,
      initialData: _player.state.playing,
      builder: (context, snapshot) {
        final raw = snapshot.data ?? false;
        final playing =
            (_pendingIndex != null) ? _pendingPlayingSnapshot : raw;

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => _isVinylMode = !_isVinylMode),
          onHorizontalDragStart: (_) => setState(() => _artDragging = true),
          onHorizontalDragUpdate: (details) {
            var next = _artDragOffset + details.delta.dx;
            if ((next < 0 && !canNext) || (next > 0 && !canPrev)) {
              next *= 0.22;
            }
            final limit = size * 0.9;
            setState(() {
              _artDragOffset = next.clamp(-limit, limit).toDouble();
            });
          },
          onHorizontalDragEnd: (_) => _endArtDrag(canPrev, canNext),
          onHorizontalDragCancel: () => _endArtDrag(canPrev, canNext),
          child: TweenAnimationBuilder<double>(
            tween: Tween<double>(begin: 0, end: _artDragOffset),
            duration: _artDragging
                ? Duration.zero
                : const Duration(milliseconds: 300),
            curve: Curves.easeOutCubic,
            builder: (context, value, child) {
              final progress = (value.abs() / size).clamp(0.0, 1.0);
              return Transform.translate(
                offset: Offset(value * 0.35, 0),
                child: Transform.scale(
                  scale: 1.0 - progress * 0.05,
                  child: Opacity(
                    opacity: 1.0 - progress * 0.2,
                    child: child,
                  ),
                ),
              );
            },
            child: Stack(
              alignment: Alignment.center,
              children: [
                IgnorePointer(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 350),
                    width: size * 1.3,
                    height: size * 1.3,
                    decoration: BoxDecoration(
                      shape:
                          _isVinylMode ? BoxShape.circle : BoxShape.rectangle,
                      borderRadius:
                          _isVinylMode ? null : BorderRadius.circular(40),
                      gradient: RadialGradient(
                        colors: [
                          _themeGreen.withValues(alpha: 0.25),
                          _themeGreen.withValues(alpha: 0.05),
                          Colors.transparent,
                        ],
                        stops: const [0.0, 0.5, 1.0],
                      ),
                    ),
                  ),
                ),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 350),
                  curve: Curves.easeInOutCubic,
                  width: size,
                  height: size,
                  decoration: BoxDecoration(
                    shape:
                        _isVinylMode ? BoxShape.circle : BoxShape.rectangle,
                    borderRadius:
                        _isVinylMode ? null : BorderRadius.circular(24),
                    color: Colors.white.withValues(alpha: 0.05),
                    border: Border.all(
                      color: Colors.white.withValues(
                        alpha: _isVinylMode ? 0.08 : 0.15,
                      ),
                      width: 1,
                    ),
                    boxShadow: _isVinylMode
                        ? [
                            BoxShadow(
                              color: _themeGreen.withValues(alpha: 0.2),
                              blurRadius: size * 0.24,
                              spreadRadius: -size * 0.06,
                              offset: Offset(0, size * 0.05),
                            ),
                          ]
                        : [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.45),
                              blurRadius: 32,
                              spreadRadius: 0,
                              offset: const Offset(0, 16),
                            ),
                          ],
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: _ArtworkContent(
                    isVinylMode: _isVinylMode,
                    playing: playing,
                    size: size,
                    file: _currentFile,
                    contextHint: widget.contextHint,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _endArtDrag(bool canPrev, bool canNext) {
    final offset = _artDragOffset;
    setState(() {
      _artDragging = false;
      _artDragOffset = 0;
    });

    const threshold = 56.0;
    if (offset < -threshold && canNext) {
      _handleNext();
    } else if (offset > threshold && canPrev) {
      _handlePrev();
    }
  }

  // ───────────────────────── 标题 ─────────────────────────

  Widget _buildTitle() {
    final hint = widget.contextHint?.trim() ?? '';
    final subtitle = hint.isEmpty ? '音频文件' : '音频文件 · $hint';

    return Column(
      children: [
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 220),
          child: Text(
            _currentFile.name,
            key: ValueKey(_currentFile.id),
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 21,
              height: 1.32,
              fontWeight: FontWeight.w600,
              color: Colors.white,
              letterSpacing: 0.2,
            ),
          ),
        ),
        const SizedBox(height: 10),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.graphic_eq_rounded,
                size: 14,
                color: Colors.white.withValues(alpha: 0.45),
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    letterSpacing: 0.4,
                    color: Colors.white.withValues(alpha: 0.45),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ───────────────────────── 底栏 ─────────────────────────

  Widget _buildBottomBar() {
    return Container(
      margin: const EdgeInsets.only(top: 20, bottom: 8),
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
          StreamBuilder<Duration>(
            stream: _player.stream.position,
            initialData: _player.state.position,
            builder: (context, posSnapshot) {
              final position = posSnapshot.data ?? Duration.zero;
              return StreamBuilder<Duration>(
                stream: _player.stream.duration,
                initialData: _player.state.duration,
                builder: (context, durSnapshot) {
                  final duration = durSnapshot.data ?? Duration.zero;
                  return Row(
                    children: [
                      _timeLabel(_formatDuration(Duration(
                        milliseconds: _dragging
                            ? _dragPositionMs.round()
                            : position.inMilliseconds,
                      ))),
                      const SizedBox(width: 12),
                      Expanded(child: _buildProgress(position, duration)),
                      const SizedBox(width: 12),
                      _timeLabel(_formatDuration(duration)),
                    ],
                  );
                },
              );
            },
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    icon: Icon(
                      Icons.skip_previous_rounded,
                      color:
                          _currentIndex > 0 ? Colors.white : Colors.white24,
                      size: 30,
                    ),
                    onPressed: _currentIndex > 0 ? _handlePrev : null,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                    tooltip: '上一首',
                  ),
                  const SizedBox(width: 12),
                  StreamBuilder<bool>(
                    stream: _player.stream.playing,
                    initialData: _player.state.playing,
                    builder: (context, snapshot) {
                      final raw = snapshot.data ?? false;
                      final playing = (_pendingIndex != null)
                          ? _pendingPlayingSnapshot
                          : raw;
                      return IconButton(
                        icon: Icon(
                          playing
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          color: Colors.white,
                          size: 36,
                        ),
                        onPressed: MusicPlayerController.instance.toggle,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                        tooltip: playing ? '暂停' : '播放',
                      );
                    },
                  ),
                  const SizedBox(width: 12),
                  IconButton(
                    icon: Icon(
                      Icons.skip_next_rounded,
                      color: _currentIndex < widget.playlist.length - 1
                          ? Colors.white
                          : Colors.white24,
                      size: 30,
                    ),
                    onPressed: _currentIndex < widget.playlist.length - 1
                        ? _handleNext
                        : null,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                    tooltip: '下一首',
                  ),
                ],
              ),
              const SizedBox(width: 12),
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  physics: const BouncingScrollPhysics(),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      if (widget.playlist.length > 1)
                        _buildPillButton(
                          icon: Icons.grid_view_rounded,
                          label: '选集',
                          onTap: _showPlaylist,
                        ),
                      if (widget.playlist.length > 1) const SizedBox(width: 8),

                      _buildPillButton(
                        icon: Icons.graphic_eq_rounded,
                        label: '音效',
                        onTap: _showAudioEffectsPanel,
                      ),
                      const SizedBox(width: 8),
                      _buildPillButton(
                        icon: Icons.speed_rounded,
                        label: '${_player.state.rate}x',
                        onTap: _showSpeedMenu,
                      ),
                      const SizedBox(width: 8),
                      _buildPillButton(
                        icon: Icons.settings_rounded,
                        label: '设置',
                        onTap: _showSettingsPanel,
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

  Widget _timeLabel(String text) {
    return Text(
      text,
      style: TextStyle(
        fontSize: 13,
        letterSpacing: 0.5,
        fontWeight: FontWeight.w400,
        color: Colors.white.withValues(alpha: 0.5),
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }

  Widget _buildProgress(Duration position, Duration duration) {
    final maxMs = duration.inMilliseconds.toDouble();
    final hasDuration = maxMs > 0;

    final rawMs =
        _dragging ? _dragPositionMs : position.inMilliseconds.toDouble();
    final currentMs = rawMs.clamp(0.0, hasDuration ? maxMs : 0.0).toDouble();

    return SizedBox(
      height: 20,
      child: SliderTheme(
        data: SliderThemeData(
          trackHeight: 3,
          activeTrackColor: _themeGreen,
          inactiveTrackColor: Colors.white.withValues(alpha: 0.3),
          thumbColor: Colors.white,
          overlayColor: _themeGreen.withValues(alpha: 0.2),
          thumbShape:
              RoundSliderThumbShape(enabledThumbRadius: _dragging ? 8 : 5),
          overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
        ),
        child: Slider(
          value: hasDuration ? currentMs : 0.0,
          max: hasDuration ? maxMs : 1.0,
          onChangeStart: hasDuration
              ? (value) {
                  setState(() {
                    _dragging = true;
                    _dragPositionMs = value;
                  });
                }
              : null,
          onChanged: hasDuration
              ? (value) => setState(() => _dragPositionMs = value)
              : null,
          onChangeEnd: hasDuration
              ? (value) {
                  _player.seek(Duration(milliseconds: value.round()));
                  setState(() => _dragging = false);
                }
              : null,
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

  // ───────────────────────── 音效与均衡器面板 ─────────────────────────

  String _filterForEffect(String effect) {
    switch (effect) {
      case '低音增强':
        return "firequalizer=gain_entry='entry(32,6);entry(64,5);entry(125,3);entry(250,1);entry(500,0);entry(1000,0);entry(2000,0);entry(4000,0);entry(8000,0);entry(16000,0)'";
      case '人声增强':
        return "firequalizer=gain_entry='entry(32,-4);entry(64,-2);entry(125,0);entry(250,2);entry(500,4);entry(1000,5);entry(2000,4);entry(4000,2);entry(8000,0);entry(16000,-2)'";
      case '流行':
        return "firequalizer=gain_entry='entry(32,-2);entry(64,0);entry(125,2);entry(250,4);entry(500,2);entry(1000,0);entry(2000,2);entry(4000,4);entry(8000,2);entry(16000,0)'";
      case '摇滚':
        return "firequalizer=gain_entry='entry(32,5);entry(64,4);entry(125,2);entry(250,0);entry(500,-2);entry(1000,-2);entry(2000,0);entry(4000,2);entry(8000,4);entry(16000,5)'";
      case '原声':
      default:
        return '';
    }
  }

  void _applySoundEffect(String effect) {
    try {
      final platform = _player.platform;
      if (platform == null) return;
      (platform as dynamic).setProperty('af', _filterForEffect(effect));
    } catch (e) {
      debugPrint('设置音效失败，当前平台不支持滤镜: $e');
    }
  }

  void _setSoundEffect(String effect) {
    setState(() => _currentSoundEffect = effect);
    _applySoundEffect(effect);
  }

  void _showAudioEffectsPanel() {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1E1E1E),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            final currentMode = _player.state.playlistMode;
            double vol = _player.state.volume;

            return SafeArea(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      '音效与播放设置',
                      style: Theme.of(context)
                          .textTheme
                          .titleMedium
                          ?.copyWith(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                  ),
                  const Divider(height: 1, color: Colors.white12),
                  const SizedBox(height: 16),
                  _buildSectionTitle('音效均衡器'),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children:
                          ['原声', '流行', '摇滚', '低音增强', '人声增强']
                              .map((effect) {
                        return _buildChip(
                          effect,
                          _currentSoundEffect == effect,
                          () {
                            _setSoundEffect(effect);
                            setModalState(() {});
                          },
                        );
                      }).toList(),
                    ),
                  ),
                  const SizedBox(height: 24),
                  const Divider(height: 1, color: Colors.white12),
                  const SizedBox(height: 20),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Row(
                      children: [
                        Icon(
                          vol == 0
                              ? Icons.volume_mute_rounded
                              : Icons.volume_up_rounded,
                          color: Colors.white70,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: SliderTheme(
                            data: SliderThemeData(
                              activeTrackColor: _themeGreen,
                              inactiveTrackColor: Colors.white24,
                              thumbColor: Colors.white,
                              overlayColor:
                                  _themeGreen.withValues(alpha: 0.2),
                            ),
                            child: Slider(
                              value: vol,
                              min: 0.0,
                              max: 100.0,
                              onChanged: (v) {
                                _player.setVolume(v);
                                setModalState(() {});
                              },
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Text(
                          '${vol.toInt()}%',
                          style: const TextStyle(color: Colors.white70),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  const Divider(height: 1, color: Colors.white12),
                  const SizedBox(height: 20),
                  _buildSectionTitle('播放模式'),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        _buildModeChip(
                          icon: Icons.repeat_rounded,
                          label: '列表循环',
                          selected: currentMode == PlaylistMode.loop,
                          onTap: () {
                            _player.setPlaylistMode(PlaylistMode.loop);
                            setModalState(() {});
                          },
                        ),
                        _buildModeChip(
                          icon: Icons.repeat_one_rounded,
                          label: '单曲循环',
                          selected: currentMode == PlaylistMode.single,
                          onTap: () {
                            _player.setPlaylistMode(PlaylistMode.single);
                            setModalState(() {});
                          },
                        ),
                        _buildModeChip(
                          icon: Icons.playlist_play_rounded,
                          label: '顺序播放',
                          selected: currentMode == PlaylistMode.none,
                          onTap: () {
                            _player.setPlaylistMode(PlaylistMode.none);
                            setModalState(() {});
                          },
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 40),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildSectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Center(
        child: Text(
          title,
          style: const TextStyle(
            color: Colors.white54,
            fontSize: 13,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
    );
  }

  Widget _buildChip(String label, bool selected, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: selected
              ? _themeGreen.withValues(alpha: 0.2)
              : Colors.white.withValues(alpha: 0.08),
          border: Border.all(
            color: selected ? _themeGreen : Colors.transparent,
            width: 1,
          ),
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

  Widget _buildModeChip({
    required IconData icon,
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: selected
              ? _themeGreen.withValues(alpha: 0.2)
              : Colors.white.withValues(alpha: 0.08),
          border: Border.all(
            color: selected ? _themeGreen : Colors.transparent,
            width: 1,
          ),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              color: selected ? _themeGreen : Colors.white70,
              size: 22,
            ),
            const SizedBox(height: 6),
            Text(
              label,
              style: TextStyle(
                color: selected ? _themeGreen : Colors.white70,
                fontSize: 13,
                fontWeight: selected ? FontWeight.bold : FontWeight.normal,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ───────────────────────── 其它弹窗菜单 ─────────────────────────

  void _showSpeedMenu() {
    final rates = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0, 2.5, 3.0];
    final currentRate = _player.state.rate;

    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1E1E1E),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                '倍速播放',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
              ),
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
                        fontWeight:
                            selected ? FontWeight.bold : FontWeight.normal,
                        fontSize: 15,
                      ),
                    ),
                    onTap: () {
                      _player.setRate(rate);
                      setState(() {});
                      Navigator.of(ctx).pop();
                    },
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }

  void _showPlaylist() {
    final playlist = widget.playlist;
    if (playlist.isEmpty) return;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF1E1E1E),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        final maxListHeight = MediaQuery.of(ctx).size.height * 0.6;

        return SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  '播放列表 (${_currentIndex + 1}/${playlist.length})',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                      ),
                ),
              ),
              const Divider(height: 1, color: Colors.white12),
              Flexible(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: maxListHeight,
                  ),
                  child: ListView.builder(
                    shrinkWrap: true,
                    physics: const BouncingScrollPhysics(),
                    padding: const EdgeInsets.only(top: 6, bottom: 88),
                    itemCount: playlist.length,
                    itemBuilder: (context, i) {
                      final file = playlist[i];
                      final selected = i == _currentIndex;
                      return ListTile(
                        leading: Icon(
                          selected
                              ? Icons.play_circle_fill
                              : Icons.play_circle_outline,
                          color: selected ? _themeGreen : Colors.white54,
                        ),
                        title: Text(
                          file.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: selected ? _themeGreen : Colors.white70,
                            fontWeight: selected
                                ? FontWeight.bold
                                : FontWeight.normal,
                            fontSize: 14,
                          ),
                        ),
                        onTap: () {
                          Navigator.of(ctx).pop();
                          _handlePlayPlaylist(i);
                        },
                      );
                    },
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  void _setSleepTimer(Duration? duration) {
    _sleepTimer?.cancel();
    if (duration == null) return;

    _sleepTimer = Timer(duration, () {
      if (mounted) {
        _player.pause();
        ToastHelper.info('定时时间到，已暂停播放');
      }
    });
    ToastHelper.success('已设置 ${duration.inMinutes} 分钟后关闭');
  }

  void _showSettingsPanel() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return DraggableScrollableSheet(
          initialChildSize: 0.6,
          minChildSize: 0.4,
          maxChildSize: 0.9,
          expand: false,
          builder: (context, scrollController) {
            return ClipRRect(
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(24)),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 30, sigmaY: 30),
                child: Container(
                  color: Colors.black.withValues(alpha: 0.75),
                  child: Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(
                          top: 20,
                          bottom: 16,
                          left: 20,
                          right: 20,
                        ),
                        child: Row(
                          children: [
                            const Text(
                              '更多设置',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 20,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const Spacer(),
                            Container(
                              width: 36,
                              height: 4,
                              decoration: BoxDecoration(
                                color: Colors.white24,
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: ListView(
                          controller: scrollController,
                          padding: const EdgeInsets.symmetric(horizontal: 20),
                          children: [
                            _buildSectionTitleLeft('封面模式'),
                            Wrap(
                              spacing: 12,
                              runSpacing: 12,
                              children: [
                                _buildChip('黑胶唱片', _isVinylMode, () {
                                  setState(() => _isVinylMode = true);
                                  Navigator.of(ctx).pop();
                                }),
                                _buildChip('圆角卡片', !_isVinylMode, () {
                                  setState(() => _isVinylMode = false);
                                  Navigator.of(ctx).pop();
                                }),
                              ],
                            ),
                            const SizedBox(height: 28),
                            _buildSectionTitleLeft('定时关闭'),
                            Wrap(
                              spacing: 12,
                              runSpacing: 12,
                              children: [
                                _buildChip('关闭', _sleepTimer == null, () {
                                  _setSleepTimer(null);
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
                            _buildSectionTitleLeft('快捷操作'),
                            Wrap(
                              spacing: 12,
                              runSpacing: 12,
                              children: [
                                _buildActionButton(Icons.copy, '复制文件名', () {
                                  Clipboard.setData(
                                    ClipboardData(text: _currentFile.name),
                                  );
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
    );
  }

  Widget _buildSectionTitleLeft(String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Text(
        title,
        style: const TextStyle(
          color: Colors.white70,
          fontSize: 14,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }

  Widget _buildActionButton(
    IconData icon,
    String label,
    VoidCallback onTap,
  ) {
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
            Text(
              label,
              style: const TextStyle(color: Colors.white70, fontSize: 14),
            ),
          ],
        ),
      ),
    );
  }

  String _formatDuration(Duration duration) {
    final hours = duration.inHours;
    final minutes =
        duration.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds =
        duration.inSeconds.remainder(60).toString().padLeft(2, '0');
    return hours > 0 ? '$hours:$minutes:$seconds' : '$minutes:$seconds';
  }
}

// ═══════════════════════ 封面内容（控制旋转与纹理） ═══════════════════════

class _ArtworkContent extends StatefulWidget {
  final bool isVinylMode;
  final bool playing;
  final double size;
  final FileModel file;
  final String? contextHint;

  const _ArtworkContent({
    required this.isVinylMode,
    required this.playing,
    required this.size,
    required this.file,
    this.contextHint,
  });

  @override
  State<_ArtworkContent> createState() => _ArtworkContentState();
}

class _ArtworkContentState extends State<_ArtworkContent>
    with SingleTickerProviderStateMixin {
  late final AnimationController _rotation = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 26),
  );

  @override
  void initState() {
    super.initState();
    if (widget.playing && widget.isVinylMode) _rotation.repeat();
  }

  @override
  void didUpdateWidget(covariant _ArtworkContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.playing && widget.isVinylMode && !_rotation.isAnimating) {
      _rotation.repeat();
    } else if ((!widget.playing || !widget.isVinylMode) &&
        _rotation.isAnimating) {
      _rotation.stop();
    }
  }

  @override
  void dispose() {
    _rotation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _rotation,
      builder: (context, child) {
        final angle = widget.isVinylMode ? _rotation.value * 2 * math.pi : 0.0;
        return Transform.rotate(
          angle: angle,
          child: child,
        );
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFFA8C65A), Color(0xFF533483)],
              ),
            ),
          ),
          Center(
            child: Icon(
              Icons.music_note_rounded,
              size: widget.size * 0.3,
              color: Colors.white.withValues(alpha: 0.9),
            ),
          ),
          ThumbnailImage(
            file: widget.file,
            contextHint: widget.contextHint,
            borderRadius: 0,
            fit: BoxFit.cover,
          ),
          if (widget.isVinylMode)
            const IgnorePointer(
              child: CustomPaint(painter: _VinylGroovesPainter()),
            ),
        ],
      ),
    );
  }
}

class _VinylGroovesPainter extends CustomPainter {
  const _VinylGroovesPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2;

    final groovePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = Colors.black.withValues(alpha: 0.07);
    for (double r = radius * 0.56; r < radius; r += 6) {
      canvas.drawCircle(center, r, groovePaint);
    }

    final innerShadow = Paint()
      ..shader = RadialGradient(
        colors: [
          Colors.transparent,
          Colors.black.withValues(alpha: 0.32),
        ],
        stops: const [0.78, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: radius));
    canvas.drawCircle(center, radius, innerShadow);
  }

  @override
  bool shouldRepaint(covariant _VinylGroovesPainter oldDelegate) => false;
}