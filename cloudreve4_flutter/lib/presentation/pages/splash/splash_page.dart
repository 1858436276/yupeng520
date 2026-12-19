import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../mkw_packager/generated/mobile_splash_config.dart';
import '../../../router/app_router.dart';
import '../../../services/api_service.dart';
import '../../../services/mobile_startup_preload_service.dart';
import '../../../services/server_service.dart';
import '../../../services/storage_service.dart';
import '../../providers/auth_provider.dart';
import '../../providers/sync_provider.dart';

// ═══════════════ 浏览器请求头工具 ═══════════════

String _browserUserAgent() {
  if (defaultTargetPlatform == TargetPlatform.iOS) {
    return 'Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) '
        'AppleWebKit/605.1.15 (KHTML, like Gecko) '
        'Version/17.5 Mobile/15E148 Safari/604.1';
  }
  return 'Mozilla/5.0 (Linux; Android 14; Pixel 8) '
      'AppleWebKit/537.36 (KHTML, like Gecko) '
      'Chrome/124.0.0.0 Mobile Safari/537.36';
}

String _originFromUrl(String url) {
  final uri = Uri.tryParse(url.trim());
  if (uri == null || !uri.hasScheme || uri.host.isEmpty) return '';
  final port = uri.hasPort ? ':${uri.port}' : '';
  return '${uri.scheme}://${uri.host}$port/';
}

Map<String, String> _browserHeaders({
  required String accept,
  String? referer,
}) {
  final headers = <String, String>{
    'User-Agent': _browserUserAgent(),
    'Accept': accept,
    'Accept-Language': 'zh-CN,zh;q=0.9,en;q=0.8',
    'Cache-Control': 'no-cache',
    'Pragma': 'no-cache',
  };
  if (referer != null && referer.trim().isNotEmpty) {
    headers['Referer'] = referer.trim();
  }
  return headers;
}

String _imageAcceptHeader() {
  return 'image/avif,image/webp,image/apng,image/svg+xml,image/*,*/*;q=0.8';
}

String _videoAcceptHeader() {
  return 'video/webm,video/ogg,video/*;q=0.9,application/ogg;q=0.7,'
      'audio/*;q=0.6,*/*;q=0.5';
}

const String _jsonAcceptHeader = 'application/json, text/plain, */*';

class SplashPage extends StatefulWidget {
  const SplashPage({super.key});

  @override
  State<SplashPage> createState() => _SplashPageState();
}

class _SplashPageState extends State<SplashPage> {
  static const bool _forceShowMobileSplash = true;
  static const Duration _minimumSplashDuration = Duration(seconds: 4);
  static const Duration _exitAnimationDuration = Duration(milliseconds: 500);

  double _progress = 0.04;
  String _status = mkwMobileSplashLoadingText;
  String? _errorText;
  bool _initializing = false;
  bool _exiting = false;

  // ─── 开屏广告状态 ───────────────────────────────────────────

  _SplashAdData? _adData;
  bool _adVisible = false;
  bool _adSkippable = false;
  bool _adMediaReady = false;
  bool _adVideoCompleted = false;
  int _adRemainingSeconds = 0;
  Timer? _adTimer;
  Timer? _adAutoCloseTimer;
  Timer? _adMaxDurationTimer;
  Timer? _adRemoteCheckTimer;
  Completer<void>? _adDismissCompleter;
  Future<void>? _adLoadFuture;
  bool _adAbandoned = false;

  bool get _useMobileSplash {
    if (kIsWeb) return false;
    final isMobile = defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS;
    if (!isMobile) return false;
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
      if (mounted) _initApp();
    });
  }

  @override
  void dispose() {
    _resetAd();
    super.dispose();
  }

  Future<void> _initApp() async {
    if (_initializing) return;
    _initializing = true;

    final startedAt = DateTime.now();
    final navigator = Navigator.of(context);
    final authProvider = context.read<AuthProvider>();
    final syncProvider = context.read<SyncProvider>();

    _resetAd();

    if (mounted) {
      setState(() {
        _progress = 0.04;
        _status = mkwMobileSplashLoadingText;
        _errorText = null;
        _exiting = false;
      });
    }

    try {
      _startAdLoading();

      await _prepareMobileResources();

      await _setProgress(0.34, '正在初始化服务器');
      await ServerService.instance.init();

      final currentServer = ServerService.instance.currentServer;
      if (currentServer != null) {
        await _setApiBaseUrl(currentServer.baseUrl);
      }

      await _setProgress(0.52, '正在初始化网络服务');
      await ApiService.instance.init();

      if (!mounted) return;

      await _setProgress(0.70, '正在检查登录状态');
      await authProvider.init();

      if (!mounted) return;

      if (authProvider.isAuthenticated) {
        await _setProgress(0.86, '正在恢复同步状态');
        final token = authProvider.token;
        await syncProvider.autoResumeIfNeeded(
          currentAccessToken: token?.accessToken,
          currentRefreshToken: token?.refreshToken,
        );
      }

      await _setProgress(1.0, '加载完成，正在进入');

      await _waitForAdBeforeExit();

      await _waitForMinimumSplashDuration(
        startedAt,
        beforeExit: _exitAnimationDuration,
      );

      if (!mounted) return;

      setState(() => _exiting = true);
      await Future<void>.delayed(_exitAnimationDuration);

      if (!mounted) return;
      navigator.pushReplacementNamed(
        authProvider.isAuthenticated ? RouteNames.home : RouteNames.login,
      );
    } catch (error) {
      if (!mounted) return;
      _dismissAd();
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

  // ─── 广告加载与状态 ─────────────────────────────────────────

  void _resetAd() {
    _stopRemoteAdCheck();

    _adTimer?.cancel();
    _adTimer = null;
    _adAutoCloseTimer?.cancel();
    _adAutoCloseTimer = null;
    _adMaxDurationTimer?.cancel();
    _adMaxDurationTimer = null;

    if (_adDismissCompleter != null && !_adDismissCompleter!.isCompleted) {
      _adDismissCompleter!.complete();
    }

    _adDismissCompleter = null;
    _adData = null;
    _adVisible = false;
    _adSkippable = false;
    _adMediaReady = false;
    _adVideoCompleted = false;
    _adRemainingSeconds = 0;
    _adLoadFuture = null;
    _adAbandoned = false;
  }

  void _startAdLoading() {
    if (!_useMobileSplash) return;
    if (!mkwMobileSplashAdEnabled) return;
    _adAbandoned = false;
    _adLoadFuture = _loadSplashAd();
  }

  Future<void> _loadSplashAd() async {
    final apiUrl = mkwMobileSplashAdApiUrl.trim();
    final staticImage = mkwMobileSplashAdImageUrl.trim();
    final staticVideo = mkwMobileSplashAdVideoUrl.trim();

    if (apiUrl.isEmpty) {
      _showStaticAdIfAvailable(staticImage, staticVideo);
      return;
    }

    try {
      final timeoutMillis = mkwMobileSplashAdFetchTimeoutMillis > 0
          ? mkwMobileSplashAdFetchTimeoutMillis
          : 1500;

      final dio = Dio();
      final response = await dio
          .get<dynamic>(
            apiUrl,
            options: Options(
              responseType: ResponseType.json,
              receiveTimeout: Duration(milliseconds: timeoutMillis),
              sendTimeout: Duration(milliseconds: timeoutMillis),
              followRedirects: true,
              headers: _browserHeaders(
                accept: _jsonAcceptHeader,
                referer: _originFromUrl(apiUrl),
              ),
            ),
          )
          .timeout(Duration(milliseconds: timeoutMillis + 250));

      dynamic decoded = response.data;
      if (decoded is String && decoded.isNotEmpty) {
        decoded = jsonDecode(decoded);
      }

      if (decoded is Map) {
        final topMap = Map<String, dynamic>.from(decoded);
        final enabled = _parseBool(topMap, 'enabled');
        if (enabled == false) {
          return;
        }
      }

      final ads = _extractAds(decoded);
      if (ads.isNotEmpty) {
        _showAd(_pickWeightedAd(ads));
        return;
      }
    } catch (_) {}

    _showStaticAdIfAvailable(staticImage, staticVideo);
  }

  List<_SplashAdData> _extractAds(dynamic decoded) {
    final result = <_SplashAdData>[];

    void collect(dynamic node) {
      if (node == null) return;

      if (node is List) {
        for (final item in node) {
          collect(item);
        }
        return;
      }

      if (node is Map) {
        final map = Map<String, dynamic>.from(node);
        final ad = _parseAdMap(map);
        if (ad != null) {
          result.add(ad);
          return;
        }

        for (final key in const ['data', 'result', 'ads', 'items', 'list']) {
          final nested = map[key];
          if (nested is List || nested is Map) {
            collect(nested);
          }
        }
      }
    }

    collect(decoded);
    return result;
  }

  _SplashAdData? _parseAdMap(Map<String, dynamic> map) {
    final entryEnabled = _parseBool(map, 'enabled');
    if (entryEnabled == false) return null;

    final typeRaw = _firstString(map, const [
      'media_type',
      'mediaType',
      'type',
      'ad_type',
      'adType',
    ])?.toLowerCase();

    final imageUrl = _firstString(map, const [
      'image_url',
      'imageUrl',
      'image',
      'pic',
      'url',
      'img',
    ]);

    final videoUrl = _firstString(map, const [
      'video_url',
      'videoUrl',
      'video',
      'mp4',
      'media_url',
      'mediaUrl',
    ]);

    final targetUrl = _firstString(map, const [
          'target_url',
          'targetUrl',
          'link',
          'click_url',
          'clickUrl',
          'action',
          'redirect',
          'jump_url',
          'jumpUrl',
        ]) ??
        '';

    final skip = _firstInt(map, const [
          'skip_after',
          'skipAfter',
          'duration',
          'display_seconds',
          'seconds',
        ]) ??
        mkwMobileSplashAdSkipAfterSeconds;

    final weightRaw = _firstInt(map, const ['weight', 'priority', 'score']);
    final weight = (weightRaw == null || weightRaw <= 0) ? 1 : weightRaw;

    _SplashAdMediaType? mediaType;
    String? mediaUrl;

    if (typeRaw == 'video' || typeRaw == 'mp4') {
      if (videoUrl != null && videoUrl.startsWith('http')) {
        mediaType = _SplashAdMediaType.video;
        mediaUrl = videoUrl;
      } else if (imageUrl != null && imageUrl.startsWith('http')) {
        mediaType = _SplashAdMediaType.image;
        mediaUrl = imageUrl;
      }
    } else if (typeRaw == 'image' ||
        typeRaw == 'img' ||
        typeRaw == 'picture') {
      if (imageUrl != null && imageUrl.startsWith('http')) {
        mediaType = _SplashAdMediaType.image;
        mediaUrl = imageUrl;
      }
    } else {
      if (videoUrl != null && videoUrl.startsWith('http')) {
        mediaType = _SplashAdMediaType.video;
        mediaUrl = videoUrl;
      } else if (imageUrl != null && imageUrl.startsWith('http')) {
        mediaType = _isVideoUrl(imageUrl)
            ? _SplashAdMediaType.video
            : _SplashAdMediaType.image;
        mediaUrl = imageUrl;
      }
    }

    if (mediaType == null || mediaUrl == null) return null;

    return _SplashAdData(
      mediaType: mediaType,
      mediaUrl: mediaUrl,
      targetUrl: targetUrl,
      skipAfterSeconds: skip.clamp(1, 30).toInt(),
      weight: weight,
    );
  }

  _SplashAdData _pickWeightedAd(List<_SplashAdData> ads) {
    final total = ads.fold<int>(0, (sum, ad) => sum + ad.weight);
    if (total <= 0) return ads.first;

    final random = math.Random();
    var roll = random.nextInt(total);
    for (final ad in ads) {
      roll -= ad.weight;
      if (roll < 0) return ad;
    }
    return ads.last;
  }

  void _showStaticAdIfAvailable(String staticImage, String staticVideo) {
    if (staticImage.isNotEmpty && staticImage.startsWith('http')) {
      _showAd(
        _SplashAdData(
          mediaType: _isVideoUrl(staticImage)
              ? _SplashAdMediaType.video
              : _SplashAdMediaType.image,
          mediaUrl: staticImage,
          targetUrl: mkwMobileSplashAdTargetUrl.trim(),
          skipAfterSeconds: mkwMobileSplashAdSkipAfterSeconds,
        ),
      );
      return;
    }

    if (staticVideo.isNotEmpty && staticVideo.startsWith('http')) {
      _showAd(
        _SplashAdData(
          mediaType: _SplashAdMediaType.video,
          mediaUrl: staticVideo,
          targetUrl: mkwMobileSplashAdTargetUrl.trim(),
          skipAfterSeconds: mkwMobileSplashAdSkipAfterSeconds,
        ),
      );
    }
  }

  bool _isVideoUrl(String url) {
    final lower = url.toLowerCase().split('?').first;
    return lower.endsWith('.mp4') ||
        lower.endsWith('.mov') ||
        lower.endsWith('.webm') ||
        lower.endsWith('.m3u8') ||
        lower.endsWith('.mkv');
  }

  void _showAd(_SplashAdData ad) {
    if (!mounted || _adAbandoned) return;

    _adTimer?.cancel();
    _adTimer = null;
    _adAutoCloseTimer?.cancel();
    _adAutoCloseTimer = null;
    _adMaxDurationTimer?.cancel();
    _adMaxDurationTimer = null;

    if (_adDismissCompleter != null && !_adDismissCompleter!.isCompleted) {
      _adDismissCompleter!.complete();
    }

    _adDismissCompleter = Completer<void>();
    _adData = ad;
    _adSkippable = false;
    _adMediaReady = false;
    _adVideoCompleted = false;
    _adRemainingSeconds = ad.skipAfterSeconds;

    final maxMillis = mkwMobileSplashAdMaxDurationMillis;
    if (maxMillis > 0) {
      _adMaxDurationTimer = Timer(Duration(milliseconds: maxMillis), () {
        if (mounted && _adVisible) _dismissAd();
      });
    }

    setState(() => _adVisible = true);
    _startRemoteAdCheck();
  }

  void _onAdMediaReady() {
    if (!mounted || _adData == null || !_adVisible) return;
    if (_adMediaReady) return;

    _adMediaReady = true;
    if (_adTimer != null) return;

    _adTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }

      if (_adRemainingSeconds > 1) {
        setState(() => _adRemainingSeconds--);
        return;
      }

      timer.cancel();
      _adTimer = null;

      setState(() {
        _adRemainingSeconds = 0;
        _adSkippable = true;
      });

      final ad = _adData;
      if (ad == null) return;

      if (ad.mediaType == _SplashAdMediaType.video) {
        if (_adVideoCompleted) {
          _dismissAd();
        }
      } else {
        final autoClose = mkwMobileSplashAdAutoCloseAfterSkippableSeconds;
        if (autoClose <= 0) {
          _dismissAd();
        } else {
          _adAutoCloseTimer?.cancel();
          _adAutoCloseTimer = Timer(Duration(seconds: autoClose), () {
            if (mounted && _adVisible) _dismissAd();
          });
        }
      }
    });
  }

  void _onAdMediaError() {
    _dismissAd();
  }

  void _onAdVideoCompleted() {
    if (!mounted) return;
    _adVideoCompleted = true;

    if (_adSkippable) {
      _dismissAd();
    }
  }

  void _onSkipAdPressed() {
    if (!_adSkippable) return;
    _dismissAd();
  }

  void _dismissAd() {
    _stopRemoteAdCheck();

    _adTimer?.cancel();
    _adTimer = null;
    _adAutoCloseTimer?.cancel();
    _adAutoCloseTimer = null;
    _adMaxDurationTimer?.cancel();
    _adMaxDurationTimer = null;

    if (_adDismissCompleter != null && !_adDismissCompleter!.isCompleted) {
      _adDismissCompleter!.complete();
    }

    if (mounted && _adVisible) {
      setState(() {
        _adVisible = false;
        _adSkippable = false;
        _adRemainingSeconds = 0;
      });
    } else {
      _adVisible = false;
    }
  }

  Future<void> _waitForAdBeforeExit() async {
    if (!_useMobileSplash || !mkwMobileSplashAdEnabled) return;

    final adFuture = _adLoadFuture;
    if (adFuture == null) return;

    try {
      await adFuture.timeout(
        Duration(milliseconds: mkwMobileSplashAdFetchTimeoutMillis + 300),
      );
    } catch (_) {
      _adAbandoned = true;
      _dismissAd();
      return;
    }

    final completer = _adDismissCompleter;
    if (completer != null && !completer.isCompleted) {
      await completer.future;
    }
  }

  String? _firstString(Map<String, dynamic> data, List<String> keys) {
    for (final key in keys) {
      final value = data[key];
      if (value is String && value.trim().isNotEmpty) return value.trim();
      if (value != null && value is! Map && value is! List) {
        final text = value.toString().trim();
        if (text.isNotEmpty) return text;
      }
    }
    return null;
  }

  int? _firstInt(Map<String, dynamic> data, List<String> keys) {
    for (final key in keys) {
      final value = data[key];
      if (value is int) return value;
      if (value is num) return value.toInt();
      if (value is String) {
        final parsed = int.tryParse(value.trim());
        if (parsed != null) return parsed;
      }
    }
    return null;
  }

  bool? _parseBool(Map<String, dynamic> data, String key) {
    final v = data[key];
    if (v is bool) return v;
    if (v is String) {
      final s = v.toLowerCase().trim();
      if (s == 'true' || s == '1' || s == 'yes' || s == 'on') return true;
      if (s == 'false' || s == '0' || s == 'no' || s == 'off') return false;
    }
    if (v is num) return v != 0;
    return null;
  }

  void _startRemoteAdCheck() {
    if (!_useMobileSplash || !mkwMobileSplashAdEnabled) return;
    final apiUrl = mkwMobileSplashAdApiUrl.trim();
    if (apiUrl.isEmpty) return;

    final statusUrl = apiUrl.contains('?')
        ? '$apiUrl&action=status'
        : '$apiUrl?action=status';

    _adRemoteCheckTimer?.cancel();
    _adRemoteCheckTimer = Timer.periodic(
      const Duration(milliseconds: 1500),
      (_) async {
        try {
          final dio = Dio();
          final response = await dio.get<dynamic>(
            statusUrl,
            options: Options(
              responseType: ResponseType.json,
              receiveTimeout: const Duration(seconds: 2),
              sendTimeout: const Duration(seconds: 2),
              followRedirects: true,
              headers: _browserHeaders(
                accept: _jsonAcceptHeader,
                referer: _originFromUrl(statusUrl),
              ),
            ),
          );

          dynamic data = response.data;
          if (data is String && data.isNotEmpty) {
            data = jsonDecode(data);
          }
          if (data is Map) {
            final map = Map<String, dynamic>.from(data);
            final enabled = _parseBool(map, 'enabled');
            if (enabled == false && mounted && _adVisible) {
              _dismissAd();
            }
          }
        } catch (_) {}
      },
    );
  }

  void _stopRemoteAdCheck() {
    _adRemoteCheckTimer?.cancel();
    _adRemoteCheckTimer = null;
  }

  // ─── 原有启动资源准备 ───────────────────────────────────────

  Future<void> _prepareMobileResources() async {
    if (!_useMobileSplash) return;

    await _setProgress(
      0.12,
      _hasCustomSplashImage ? '正在加载开屏图' : '正在加载图标资源',
    );
    if (!mounted) return;

    await _precacheNetworkSplashImage();
    if (!mounted) return;

    await MobileStartupPreloadService.preloadForMobile(
      context,
      preloadAllAssets: mkwMobileSplashPreloadAllAssets,
      precacheImages: mkwMobileSplashPrecacheImages,
      onProgress: (progress) {
        if (!mounted) return;
        final value = 0.12 + (progress.value * 0.16);
        setState(() {
          _progress = value.clamp(0.12, 0.28);
          _status = _hasCustomSplashImage ? '正在加载开屏图' : '正在加载应用资源';
        });
      },
    );

    await _setProgress(0.28, '资源加载完成');
  }

  Future<void> _precacheNetworkSplashImage() async {
    if (!_useNetworkSplashImage) return;
    if (!mounted) return;

    final timeoutMillis = mkwMobileSplashNetworkTimeoutMillis > 0
        ? mkwMobileSplashNetworkTimeoutMillis
        : 2500;

    try {
      await precacheImage(
        NetworkImage(
          mkwMobileSplashImageUrl,
          headers: _browserHeaders(
            accept: _imageAcceptHeader(),
            referer: _originFromUrl(mkwMobileSplashImageUrl),
          ),
        ),
        context,
      ).timeout(Duration(milliseconds: timeoutMillis));
    } catch (_) {}
  }

  Future<void> _setProgress(double progress, String status) async {
    if (!mounted) return;
    setState(() {
      _progress = progress.clamp(0.0, 1.0);
      _status = status;
    });
    await Future<void>.delayed(const Duration(milliseconds: 45));
  }

  Future<void> _waitForMinimumSplashDuration(
    DateTime startedAt, {
    Duration beforeExit = Duration.zero,
  }) async {
    if (!_useMobileSplash) return;

    final configured = mkwMobileSplashMinMillis > 0
        ? Duration(milliseconds: mkwMobileSplashMinMillis)
        : Duration.zero;
    final minimum = configured > _minimumSplashDuration
        ? configured
        : _minimumSplashDuration;

    final elapsed = DateTime.now().difference(startedAt);
    final remaining = minimum - beforeExit - elapsed;
    if (!remaining.isNegative) {
      await Future<void>.delayed(remaining);
    }
  }

  Future<void> _setApiBaseUrl(String baseUrl) async {
    await StorageService.instance.setCustomBaseUrl(baseUrl);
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

    return Stack(
      fit: StackFit.expand,
      children: [
        _MobileSplashBody(
          progress: _progress,
          status: _status,
          errorText: _errorText,
          hasCustomSplashImage: _hasCustomSplashImage,
          exiting: _exiting,
          onRetry: _initApp,
        ),
        if (_adVisible && _adData != null)
          _SplashAdOverlay(
            key: ValueKey(
              'ad-${_adData!.mediaType}-${_adData!.mediaUrl}-${_adData!.targetUrl}',
            ),
            ad: _adData!,
            remainingSeconds: _adRemainingSeconds,
            skippable: _adSkippable,
            onMediaReady: _onAdMediaReady,
            onMediaError: _onAdMediaError,
            onVideoCompleted: _onAdVideoCompleted,
            onSkip: _onSkipAdPressed,
          ),
      ],
    );
  }
}

// ═══════════════ 开屏广告数据与覆盖层 ═══════════════

enum _SplashAdMediaType { image, video }

class _SplashAdData {
  final _SplashAdMediaType mediaType;
  final String mediaUrl;
  final String targetUrl;
  final int skipAfterSeconds;
  final int weight;

  const _SplashAdData({
    required this.mediaType,
    required this.mediaUrl,
    required this.targetUrl,
    required this.skipAfterSeconds,
    this.weight = 1,
  });
}

class _SplashAdOverlay extends StatefulWidget {
  const _SplashAdOverlay({
    super.key,
    required this.ad,
    required this.remainingSeconds,
    required this.skippable,
    required this.onMediaReady,
    required this.onMediaError,
    required this.onVideoCompleted,
    required this.onSkip,
  });

  final _SplashAdData ad;
  final int remainingSeconds;
  final bool skippable;
  final VoidCallback onMediaReady;
  final VoidCallback onMediaError;
  final VoidCallback onVideoCompleted;
  final VoidCallback onSkip;

  @override
  State<_SplashAdOverlay> createState() => _SplashAdOverlayState();
}

class _SplashAdOverlayState extends State<_SplashAdOverlay> {
  Player? _player;
  VideoController? _videoController;
  StreamSubscription<bool>? _completedSub;
  StreamSubscription<String>? _errorSub;
  StreamSubscription<bool>? _playingSub;

  bool _videoReady = false;
  bool _mediaReadyNotified = false;
  bool _mediaErrorNotified = false;
  bool _videoCompletedNotified = false;
  Timer? _loadTimeoutTimer;

  bool get _hasTarget => widget.ad.targetUrl.trim().isNotEmpty;

  @override
  void initState() {
    super.initState();
    _setupMedia();
  }

  @override
  void dispose() {
    _loadTimeoutTimer?.cancel();
    _disposeVideo();
    super.dispose();
  }

  void _disposeVideo() {
    _completedSub?.cancel();
    _errorSub?.cancel();
    _playingSub?.cancel();
    _completedSub = null;
    _errorSub = null;
    _playingSub = null;

    final player = _player;
    _player = null;
    _videoController = null;
    if (player != null) {
      player.dispose();
    }
    _videoReady = false;
  }

  void _setupMedia() {
    _loadTimeoutTimer?.cancel();

    final timeoutMillis = widget.ad.mediaType == _SplashAdMediaType.video
        ? mkwMobileSplashAdVideoLoadTimeoutMillis
        : mkwMobileSplashAdImageLoadTimeoutMillis;

    if (timeoutMillis > 0) {
      _loadTimeoutTimer = Timer(Duration(milliseconds: timeoutMillis), () {
        _notifyMediaError();
      });
    }

    if (widget.ad.mediaType == _SplashAdMediaType.video) {
      _setupVideo();
    }
  }

  void _setupVideo() {
    final url = widget.ad.mediaUrl.trim();
    if (url.isEmpty) {
      _notifyMediaError();
      return;
    }

    final player = Player();
    _player = player;
    _videoController = VideoController(player);

    _completedSub = player.stream.completed.listen((completed) {
      if (!mounted) return;
      if (completed && !_videoCompletedNotified) {
        _videoCompletedNotified = true;
        widget.onVideoCompleted();
      }
    });

    _errorSub = player.stream.error.listen((error) {
      if (!mounted) return;
      _notifyMediaError();
    });

    _playingSub = player.stream.playing.listen((playing) {
      if (!mounted) return;
      if (playing && !_videoReady) {
        _loadTimeoutTimer?.cancel();
        setState(() => _videoReady = true);
        _notifyMediaReady();
      }
    });

    player.setVolume(mkwMobileSplashAdVideoMuted ? 0 : 100);
    player.open(
      Media(
        url,
        httpHeaders: _browserHeaders(
          accept: _videoAcceptHeader(),
          referer: _originFromUrl(url),
        ),
      ),
      play: true,
    );
  }

  void _notifyMediaReady() {
    if (!mounted || _mediaReadyNotified || _mediaErrorNotified) return;
    _mediaReadyNotified = true;
    _loadTimeoutTimer?.cancel();
    widget.onMediaReady();
  }

  void _notifyMediaError() {
    if (!mounted || _mediaErrorNotified) return;
    _mediaErrorNotified = true;
    _loadTimeoutTimer?.cancel();
    widget.onMediaError();
  }

  Future<void> _handleTapAd() async {
    final raw = widget.ad.targetUrl.trim();
    if (raw.isEmpty) return;
    final uri = Uri.tryParse(raw);
    if (uri == null) return;
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _hasTarget ? _handleTapAd : null,
            child: _buildMedia(),
          ),
          SafeArea(
            child: Align(
              alignment: Alignment.topRight,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: GestureDetector(
                  onTap: widget.skippable ? widget.onSkip : null,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.55),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.25),
                      ),
                    ),
                    child: Text(
                      widget.skippable
                          ? '跳过'
                          : '跳过 ${widget.remainingSeconds}s',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (_hasTarget)
            Positioned(
              left: 0,
              right: 0,
              bottom: 44,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.28),
                    ),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.touch_app_rounded,
                        size: 16,
                        color: Colors.white,
                      ),
                      SizedBox(width: 6),
                      Text(
                        '点击跳转',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          Positioned(
            left: 12,
            bottom: 12,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.4),
                borderRadius: BorderRadius.circular(4),
              ),
              child: const Text(
                '广告',
                style: TextStyle(color: Colors.white70, fontSize: 10),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMedia() {
    if (widget.ad.mediaType == _SplashAdMediaType.video) {
      return _buildVideoLayer();
    }
    return _buildImageLayer();
  }

  Widget _buildImageLayer() {
    return Image.network(
      widget.ad.mediaUrl,
      fit: BoxFit.cover,
      width: double.infinity,
      height: double.infinity,
      gaplessPlayback: true,
      headers: _browserHeaders(
        accept: _imageAcceptHeader(),
        referer: _originFromUrl(widget.ad.mediaUrl),
      ),
      frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
        if (wasSynchronouslyLoaded || frame != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _notifyMediaReady();
          });
        }
        return child;
      },
      loadingBuilder: (context, child, loadingProgress) {
        if (loadingProgress == null) return child;
        final total = loadingProgress.expectedTotalBytes;
        final value = total != null && total > 0
            ? loadingProgress.cumulativeBytesLoaded / total
            : null;
        return Center(
          child: CircularProgressIndicator(
            value: value,
            strokeWidth: 2,
            color: Colors.white,
          ),
        );
      },
      errorBuilder: (context, error, stackTrace) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _notifyMediaError();
        });
        return const Center(
          child: Icon(
            Icons.broken_image_outlined,
            color: Colors.white54,
            size: 48,
          ),
        );
      },
    );
  }

  Widget _buildVideoLayer() {
    final controller = _videoController;
    if (controller == null || !_videoReady) {
      return const Center(
        child: CircularProgressIndicator(
          strokeWidth: 2,
          color: Colors.white,
        ),
      );
    }

    return SizedBox.expand(
      child: Video(
        controller: controller,
        fit: BoxFit.cover,
        controls: NoVideoControls,
      ),
    );
  }
}

// ═══════════════ 原有开屏主体 ═══════════════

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
    return Scaffold(
      backgroundColor: const Color(0xFF071126),
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (widget.hasCustomSplashImage) const _CustomSplashImageLayer(),
          _AnimatedDefaultSplashLayer(
            entrance: _entranceController,
            pulse: _pulseController,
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

        if (!showBackground) return content;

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

  double _breathing(double phase) {
    final t = (pulse.value + phase) % 1.0;
    return 0.5 - 0.5 * math.cos(t * 2 * math.pi);
  }
}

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
    if (_useNetwork) return _buildNetworkWithFallback();
    if (_hasLocal) return _buildLocalImage();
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
        if (_hasLocal) _buildLocalImage() else const _DefaultSplashLayer(),
        Image.network(
          mkwMobileSplashImageUrl,
          fit: _imageFit,
          width: double.infinity,
          height: double.infinity,
          gaplessPlayback: true,
          filterQuality: FilterQuality.high,
          headers: _browserHeaders(
            accept: _imageAcceptHeader(),
            referer: _originFromUrl(mkwMobileSplashImageUrl),
          ),
          frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
            if (wasSynchronouslyLoaded) return child;
            return AnimatedOpacity(
              opacity: frame == null ? 0 : 1,
              duration: const Duration(milliseconds: 320),
              curve: Curves.easeOut,
              child: child,
            );
          },
          errorBuilder: (context, error, stackTrace) => const SizedBox.shrink(),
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