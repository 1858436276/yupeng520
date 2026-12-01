import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../mkw_packager/generated/mobile_splash_config.dart';
import '../../../router/app_router.dart';
import '../../../services/api_service.dart';
import '../../../services/mobile_startup_preload_service.dart';
import '../../../services/server_service.dart';
import '../../../services/storage_service.dart';
import '../../providers/auth_provider.dart';
import '../../providers/sync_provider.dart';

/// Startup page.
///
/// Mobile behavior:
/// - If the packager selected a custom splash image, that image is shown as the
///   full-screen background. The same branded UI layer (logo, title, subtitle,
///   rings, status pill, studio signature) is drawn on top of it, so both
///   modes share an identical layout.
/// - Custom image can come from a network URL or a bundled asset, with a
///   graceful fallback chain: network -> asset -> default gradient.
/// - If no custom picture exists, a simple branded fallback is shown.
///
/// Desktop behavior stays compact and does not show the mobile splash artwork.
class SplashPage extends StatefulWidget {
  const SplashPage({super.key});

  @override
  State<SplashPage> createState() => _SplashPageState();
}

class _SplashPageState extends State<SplashPage> {
  /// 是否强制移动端每次启动都展示开屏页（忽略打包配置里的“启用开屏”开关）。
  static const bool _forceShowMobileSplash = true;

  /// 开屏保底时长（含退场动画），不小于 4 秒。
  static const Duration _minimumSplashDuration = Duration(seconds: 4);

  /// 退场动画时长，用于计算“保底时长 - 退场”后还给加载阶段留多少时间。
  static const Duration _exitAnimationDuration = Duration(milliseconds: 500);

  double _progress = 0.04;
  String _status = mkwMobileSplashLoadingText;
  String? _errorText;
  bool _initializing = false;
  bool _exiting = false;

  bool get _useMobileSplash {
    if (kIsWeb) {
      return false;
    }
    final isMobile = defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS;
    if (!isMobile) {
      return false;
    }
    return _forceShowMobileSplash || mkwMobileSplashEnabled;
  }

  bool get _hasLocalSplashImage {
    return mkwMobileSplashUseCustomImage &&
        mkwMobileSplashImageAsset.trim().isNotEmpty;
  }

  bool get _useNetworkSplashImage {
    return mkwMobileSplashUseCustomImage &&
        mkwMobileSplashUseNetworkImage &&
        mkwMobileSplashImageUrl.trim().isNotEmpty;
  }

  bool get _hasCustomSplashImage {
    return _hasLocalSplashImage || _useNetworkSplashImage;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _initApp();
      }
    });
  }

  Future<void> _initApp() async {
    if (_initializing) {
      return;
    }
    _initializing = true;

    final startedAt = DateTime.now();
    final navigator = Navigator.of(context);
    final authProvider = context.read<AuthProvider>();
    final syncProvider = context.read<SyncProvider>();

    if (mounted) {
      setState(() {
        _progress = 0.04;
        _status = mkwMobileSplashLoadingText;
        _errorText = null;
        _exiting = false;
      });
    }

    try {
      await _prepareMobileResources();

      await _setProgress(0.34, '正在初始化服务器');
      await ServerService.instance.init();

      final currentServer = ServerService.instance.currentServer;
      if (currentServer != null) {
        await _setApiBaseUrl(currentServer.baseUrl);
      }

      await _setProgress(0.52, '正在初始化网络服务');
      await ApiService.instance.init();

      if (!mounted) {
        return;
      }

      await _setProgress(0.70, '正在检查登录状态');
      await authProvider.init();

      if (!mounted) {
        return;
      }

      if (authProvider.isAuthenticated) {
        await _setProgress(0.86, '正在恢复同步状态');
        final token = authProvider.token;
        await syncProvider.autoResumeIfNeeded(
          currentAccessToken: token?.accessToken,
          currentRefreshToken: token?.refreshToken,
        );
      }

      await _setProgress(1.0, '加载完成，正在进入');
      await _waitForMinimumSplashDuration(
        startedAt,
        beforeExit: _exitAnimationDuration,
      );

      if (!mounted) {
        return;
      }

      // 触发退场动画，再跳转，避免硬切。
      setState(() => _exiting = true);
      await Future<void>.delayed(_exitAnimationDuration);

      if (!mounted) {
        return;
      }
      navigator.pushReplacementNamed(
        authProvider.isAuthenticated ? RouteNames.home : RouteNames.login,
      );
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _progress = 1.0;
        _status = '启动遇到问题';
        _errorText = _friendlyStartupError(error);
        _exiting = false;
      });
    } finally {
      _initializing = false;
    }
  }

  Future<void> _prepareMobileResources() async {
    if (!_useMobileSplash) {
      return;
    }

    await _setProgress(0.12, _hasCustomSplashImage ? '正在加载开屏图' : '正在加载图标资源');
    if (!mounted) {
      return;
    }

    // 网络开屏图提前预取，尽量在开屏动画期间就绪；失败/超时不阻塞启动。
    await _precacheNetworkSplashImage();

    if (!mounted) {
      return;
    }

    await MobileStartupPreloadService.preloadForMobile(
      context,
      preloadAllAssets: mkwMobileSplashPreloadAllAssets,
      precacheImages: mkwMobileSplashPrecacheImages,
      onProgress: (progress) {
        if (!mounted) {
          return;
        }
        final value = 0.12 + (progress.value * 0.16);
        setState(() {
          _progress = value.clamp(0.12, 0.28);
          _status = _hasCustomSplashImage ? '正在加载开屏图' : '正在加载应用资源';
        });
      },
    );

    await _setProgress(0.28, '资源加载完成');
  }

  /// 预取网络开屏图到 Flutter 图片缓存，带超时兜底。
  ///
  /// 注意：`Image.network` 使用的是内存级 [ImageCache]，同一次启动内有效；
  /// 冷启动首次仍会走网络。若需要跨启动磁盘缓存，见文件末尾说明。
  Future<void> _precacheNetworkSplashImage() async {
    if (!_useNetworkSplashImage) {
      return;
    }
    if (!mounted) {
      return;
    }

    final timeoutMillis = mkwMobileSplashNetworkTimeoutMillis > 0
        ? mkwMobileSplashNetworkTimeoutMillis
        : 2500;

    try {
      await precacheImage(
        NetworkImage(mkwMobileSplashImageUrl),
        context,
      ).timeout(Duration(milliseconds: timeoutMillis));
    } catch (_) {
      // 预取失败不阻塞启动，UI 层会自动回退到本地图/默认背景。
    }
  }

  Future<void> _setProgress(double progress, String status) async {
    if (!mounted) {
      return;
    }
    setState(() {
      _progress = progress.clamp(0.0, 1.0);
      _status = status;
    });
    await Future<void>.delayed(const Duration(milliseconds: 45));
  }

  /// 保证开屏总时长 ≥ 4 秒（含退场动画），若配置更大的最小值则以其为准。
  Future<void> _waitForMinimumSplashDuration(
    DateTime startedAt, {
    Duration beforeExit = Duration.zero,
  }) async {
    if (!_useMobileSplash) {
      return;
    }

    final configured = mkwMobileSplashMinMillis > 0
        ? Duration(milliseconds: mkwMobileSplashMinMillis)
        : Duration.zero;
    final minimum =
        configured > _minimumSplashDuration ? configured : _minimumSplashDuration;

    final elapsed = DateTime.now().difference(startedAt);
    final remaining = minimum - beforeExit - elapsed;
    if (!remaining.isNegative) {
      await Future<void>.delayed(remaining);
    }
  }

  Future<void> _setApiBaseUrl(String baseUrl) async {
    final storageService = StorageService.instance;
    await storageService.setCustomBaseUrl(baseUrl);
  }

  String _friendlyStartupError(Object error) {
    final text = error.toString().toLowerCase();
    if (text.contains('socket') ||
        text.contains('timeout') ||
        text.contains('network')) {
      return '网络连接异常，请检查网络后重试';
    }
    if (text.contains('server') ||
        text.contains('baseurl') ||
        text.contains('host')) {
      return '服务器配置异常，请检查服务器地址后重试';
    }
    return '应用启动失败，请重试';
  }

  @override
  Widget build(BuildContext context) {
    if (!_useMobileSplash) {
      return _DesktopStartupBody(
        status: _status,
        errorText: _errorText,
        onRetry: _initApp,
      );
    }

    return _MobileSplashBody(
      progress: _progress,
      status: _status,
      errorText: _errorText,
      hasCustomSplashImage: _hasCustomSplashImage,
      exiting: _exiting,
      onRetry: _initApp,
    );
  }
}

class _MobileSplashBody extends StatefulWidget {
  const _MobileSplashBody({
    required this.progress,
    required this.status,
    required this.errorText,
    required this.hasCustomSplashImage,
    required this.exiting,
    required this.onRetry,
  });

  final double progress;
  final String status;
  final String? errorText;
  final bool hasCustomSplashImage;
  final bool exiting;
  final VoidCallback onRetry;

  @override
  State<_MobileSplashBody> createState() => _MobileSplashBodyState();
}

class _MobileSplashBodyState extends State<_MobileSplashBody>
    with TickerProviderStateMixin {
  late final AnimationController _entranceController;
  late final AnimationController _pulseController;
  late final AnimationController _exitController;
  late final Animation<double> _exitAnimation;

  @override
  void initState() {
    super.initState();
    _entranceController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    )..forward();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3200),
    )..repeat();
    _exitController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 500),
    );
    _exitAnimation = CurvedAnimation(
      parent: _exitController,
      curve: Curves.easeInCubic,
    );
  }

  @override
  void didUpdateWidget(covariant _MobileSplashBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.exiting && !oldWidget.exiting) {
      _exitController.forward();
    } else if (!widget.exiting && oldWidget.exiting) {
      _exitController.reverse();
    }
  }

  @override
  void dispose() {
    _entranceController.dispose();
    _pulseController.dispose();
    _exitController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _exitAnimation,
      child: _buildContent(context),
      builder: (context, child) {
        final exitValue = _exitAnimation.value;
        return Opacity(
          opacity: (1.0 - exitValue * 0.9).clamp(0.0, 1.0),
          child: Transform.scale(
            scale: 1.0 + exitValue * 0.06,
            child: child,
          ),
        );
      },
    );
  }

  Widget _buildContent(BuildContext context) {
    // 无论是否有自定义开屏图，UI 层完全一致：
    // 背景层（自定义图或渐变） → 品牌动画层 → 遮罩 → 底部状态胶囊 + 签名。
    return Scaffold(
      backgroundColor: const Color(0xFF071126),
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (widget.hasCustomSplashImage)
            const _CustomSplashImageLayer(),
          _AnimatedDefaultSplashLayer(
            entrance: _entranceController,
            pulse: _pulseController,
            // 有自定义图时把背景交给图片层，动画层只叠加内容。
            showBackground: !widget.hasCustomSplashImage,
          ),
          const _SplashToneOverlay(),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
              child: Column(
                children: [
                  const Spacer(),
                  FadeTransition(
                    opacity: CurvedAnimation(
                      parent: _entranceController,
                      curve: const Interval(0.7, 1.0, curve: Curves.easeOut),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _BottomStatusPill(
                          progress: widget.progress,
                          status: widget.errorText != null
                              ? widget.errorText!
                              : widget.status,
                          hasError: widget.errorText != null,
                          onRetry: widget.onRetry,
                        ),
                        const SizedBox(height: 14),
                        const _StudioSignature(),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 开屏底部的工作室签名：细线 + 宽字距的小字，低调但有品牌感。
class _StudioSignature extends StatelessWidget {
  const _StudioSignature();

  static const String _label = '小白工作室';

  @override
  Widget build(BuildContext context) {
    final lineColor = Colors.white.withValues(alpha: 0.30);
    return Semantics(
      label: _label,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(width: 20, height: 1, color: lineColor),
          const SizedBox(width: 10),
          Text(
            _label,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.70),
              fontSize: 11,
              fontWeight: FontWeight.w500,
              letterSpacing: 3.0,
            ),
          ),
          const SizedBox(width: 10),
          Container(width: 20, height: 1, color: lineColor),
        ],
      ),
    );
  }
}

/// 品牌动画层：扩散圆环 + logo 弹性入场 + 标题/副标题错峰滑入 +
/// 背景光晕呼吸 + logo 微光脉冲。
///
/// [showBackground] 为 true 时自己绘制渐变背景（无自定义图模式）；
/// 为 false 时只渲染中心内容与圆环，背景由外层自定义图片负责。
class _AnimatedDefaultSplashLayer extends StatelessWidget {
  const _AnimatedDefaultSplashLayer({
    required this.entrance,
    required this.pulse,
    this.showBackground = true,
  });

  final AnimationController entrance;
  final AnimationController pulse;
  final bool showBackground;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([entrance, pulse]),
      builder: (context, _) {
        final logoScale = CurvedAnimation(
          parent: entrance,
          curve: const Interval(0.0, 0.6, curve: Curves.elasticOut),
        ).value;
        final logoFade = CurvedAnimation(
          parent: entrance,
          curve: const Interval(0.0, 0.4, curve: Curves.easeOut),
        ).value;
        final titleFade = CurvedAnimation(
          parent: entrance,
          curve: const Interval(0.35, 0.7, curve: Curves.easeOut),
        ).value;
        final titleSlide = CurvedAnimation(
          parent: entrance,
          curve: const Interval(0.35, 0.7, curve: Curves.easeOutCubic),
        ).value;
        final subtitleFade = CurvedAnimation(
          parent: entrance,
          curve: const Interval(0.5, 0.85, curve: Curves.easeOut),
        ).value;
        final subtitleSlide = CurvedAnimation(
          parent: entrance,
          curve: const Interval(0.5, 0.85, curve: Curves.easeOutCubic),
        ).value;

        final content = Stack(
          fit: StackFit.expand,
          children: [
            _DecorativeRings(pulse: pulse),
            Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 36),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _BreathingHalo(pulse: pulse),
                    Transform.scale(
                      scale: 0.55 + (0.45 * logoScale),
                      child: Opacity(
                        opacity: logoFade,
                        child: Container(
                          width: 100,
                          height: 100,
                          padding: const EdgeInsets.all(18),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.94),
                            borderRadius: BorderRadius.circular(32),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xFF1E88E5).withValues(
                                  alpha: 0.35 + 0.3 * _breathing(0.6),
                                ),
                                blurRadius: 36 + 18 * _breathing(0.4),
                                spreadRadius: 2,
                                offset: const Offset(0, 16),
                              ),
                            ],
                          ),
                          child: Image.asset(
                            mkwMobileSplashLogoAsset,
                            fit: BoxFit.contain,
                            errorBuilder: (context, error, stackTrace) =>
                                const Icon(
                              Icons.cloud_done_rounded,
                              color: Color(0xFF1E88E5),
                              size: 48,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                    Transform.translate(
                      offset: Offset(0, 28 * (1 - titleSlide)),
                      child: Opacity(
                        opacity: titleFade,
                        child: Text(
                          mkwMobileSplashTitle,
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 34,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.4,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Transform.translate(
                      offset: Offset(0, 22 * (1 - subtitleSlide)),
                      child: Opacity(
                        opacity: subtitleFade,
                        child: Text(
                          mkwMobileSplashSubtitle,
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.78),
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 2.4,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );

        if (!showBackground) {
          return content;
        }

        final bgSweep = _breathing(0.25);
        return DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Color.lerp(
                  const Color(0xFF071126),
                  const Color(0xFF0E2A4F),
                  bgSweep * 0.6,
                )!,
                const Color(0xFF0E2A4F),
                Color.lerp(
                  const Color(0xFF0B6B8C),
                  const Color(0xFF0E86A8),
                  bgSweep,
                )!,
              ],
            ),
          ),
          child: content,
        );
      },
    );
  }

  /// 0~1 之间平滑呼吸的进度，基于 pulse 动画二次波峰，避免突兀跳动。
  double _breathing(double phase) {
    final t = (pulse.value + phase) % 1.0;
    return 0.5 - 0.5 * math.cos(t * 2 * math.pi);
  }
}

/// 背景扩散圆环，随时间从中心向外扩散并淡出。
class _DecorativeRings extends StatelessWidget {
  const _DecorativeRings({required this.pulse});

  final AnimationController pulse;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: pulse,
        builder: (context, _) {
          return CustomPaint(
            painter: _RingPainter(progress: pulse.value),
            size: Size.infinite,
          );
        },
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({required this.progress});

  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final maxRadius = size.shortestSide * 0.75;

    for (var i = 0; i < 3; i++) {
      final phase = (progress + i / 3) % 1.0;
      final radius = maxRadius * (0.25 + phase * 0.75);
      final opacity = (1 - phase) * 0.10;
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = Colors.white.withValues(alpha: opacity);
      canvas.drawCircle(center, radius, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _RingPainter oldDelegate) {
    return oldDelegate.progress != progress;
  }
}

/// logo 背后的扩散光环，随 pulse 放大并淡出，形成呼吸涟漪效果。
class _BreathingHalo extends StatelessWidget {
  const _BreathingHalo({required this.pulse});

  final AnimationController pulse;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 120,
      height: 120,
      child: AnimatedBuilder(
        animation: pulse,
        builder: (context, _) {
          final t = (pulse.value * 2.0) % 1.0;
          return Center(
            child: Container(
              width: 120 + 36 * t,
              height: 120 + 36 * t,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.28 * (1 - t)),
                  width: 1.6,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// 自定义开屏背景层。
///
/// 优先级：网络图 > 本地 asset > 默认渐变。
/// 网络图加载中/失败时，底层回退背景始终可见，不会白屏。
class _CustomSplashImageLayer extends StatelessWidget {
  const _CustomSplashImageLayer();

  static bool get _useNetwork {
    return mkwMobileSplashUseCustomImage &&
        mkwMobileSplashUseNetworkImage &&
        mkwMobileSplashImageUrl.trim().isNotEmpty;
  }

  static bool get _hasLocal {
    return mkwMobileSplashUseCustomImage &&
        mkwMobileSplashImageAsset.trim().isNotEmpty;
  }

  @override
  Widget build(BuildContext context) {
    if (_useNetwork) {
      return _buildNetworkWithFallback();
    }
    if (_hasLocal) {
      return _buildLocalImage();
    }
    return const _DefaultSplashLayer();
  }

  Widget _buildLocalImage() {
    return Image.asset(
      mkwMobileSplashImageAsset,
      fit: _imageFit,
      width: double.infinity,
      height: double.infinity,
      gaplessPlayback: true,
      filterQuality: FilterQuality.high,
      errorBuilder: (context, error, stackTrace) => const _DefaultSplashLayer(),
    );
  }

  Widget _buildNetworkWithFallback() {
    return Stack(
      fit: StackFit.expand,
      children: [
        // 底层回退：本地图或默认渐变，网络图未就绪时可见。
        if (_hasLocal)
          _buildLocalImage()
        else
          const _DefaultSplashLayer(),
        // 顶层网络图：加载完成后淡入覆盖；失败时保持透明，露出底层回退。
        Image.network(
          mkwMobileSplashImageUrl,
          fit: _imageFit,
          width: double.infinity,
          height: double.infinity,
          gaplessPlayback: true,
          filterQuality: FilterQuality.high,
          frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
            if (wasSynchronouslyLoaded) {
              return child;
            }
            return AnimatedOpacity(
              opacity: frame == null ? 0 : 1,
              duration: const Duration(milliseconds: 320),
              curve: Curves.easeOut,
              child: child,
            );
          },
          errorBuilder: (context, error, stackTrace) =>
              const SizedBox.shrink(),
        ),
      ],
    );
  }

  static BoxFit get _imageFit {
    switch (mkwMobileSplashImageFit.trim().toLowerCase()) {
      case 'contain':
        return BoxFit.contain;
      case 'fill':
        return BoxFit.fill;
      case 'fitwidth':
      case 'fit_width':
        return BoxFit.fitWidth;
      case 'fitheight':
      case 'fit_height':
        return BoxFit.fitHeight;
      case 'none':
        return BoxFit.none;
      case 'scaledown':
      case 'scale_down':
        return BoxFit.scaleDown;
      case 'cover':
      default:
        return BoxFit.cover;
    }
  }
}

class _SplashToneOverlay extends StatelessWidget {
  const _SplashToneOverlay();

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.black.withValues(alpha: 0.10),
            Colors.black.withValues(alpha: 0.00),
            Colors.black.withValues(alpha: 0.48),
          ],
          stops: const [0.0, 0.48, 1.0],
        ),
      ),
    );
  }
}

class _DefaultSplashLayer extends StatelessWidget {
  const _DefaultSplashLayer();

  @override
  Widget build(BuildContext context) {
    return const DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFF071126),
            Color(0xFF0E2A4F),
            Color(0xFF0B6B8C),
          ],
        ),
      ),
    );
  }
}

class _BottomStatusPill extends StatelessWidget {
  const _BottomStatusPill({
    required this.progress,
    required this.status,
    required this.hasError,
    required this.onRetry,
  });

  final double progress;
  final String status;
  final bool hasError;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 240),
      constraints: const BoxConstraints(maxWidth: 380),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: hasError ? 0.55 : 0.38),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white.withValues(alpha: 0.20)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.22),
            blurRadius: 22,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: hasError ? _buildErrorContent() : _buildLoadingContent(),
    );
  }

  Widget _buildLoadingContent() {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _SmoothProgressRing(progress: progress),
        const SizedBox(width: 12),
        Flexible(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 260),
            child: Text(
              status,
              key: ValueKey<String>(status),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 14,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.2,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildErrorContent() {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.error_outline_rounded, color: Colors.white, size: 18),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            status,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        const SizedBox(width: 8),
        InkWell(
          borderRadius: BorderRadius.circular(999),
          onTap: onRetry,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(999),
            ),
            child: const Text(
              '重试',
              style: TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// 平滑过渡的圆形进度环，避免进度数值跳变导致的视觉抖动。
class _SmoothProgressRing extends StatelessWidget {
  const _SmoothProgressRing({required this.progress});

  final double progress;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: progress),
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeOutCubic,
      builder: (context, value, _) {
        return SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            value: value >= 0.98 ? null : value.clamp(0.04, 0.98),
            valueColor: const AlwaysStoppedAnimation<Color>(Colors.white),
            backgroundColor: Colors.white.withValues(alpha: 0.18),
          ),
        );
      },
    );
  }
}

class _DesktopStartupBody extends StatelessWidget {
  const _DesktopStartupBody({
    required this.status,
    required this.errorText,
    required this.onRetry,
  });

  final String status;
  final String? errorText;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final hasError = errorText != null;
    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (hasError)
                  const Icon(
                    Icons.error_outline_rounded,
                    color: Color(0xFFE5485D),
                    size: 44,
                  )
                else
                  const CircularProgressIndicator(),
                const SizedBox(height: 24),
                Text(
                  hasError ? errorText! : status,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 16,
                    color: Color(0xFF1E88E5),
                  ),
                ),
                if (hasError) ...[
                  const SizedBox(height: 18),
                  FilledButton(onPressed: onRetry, child: const Text('重试')),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}