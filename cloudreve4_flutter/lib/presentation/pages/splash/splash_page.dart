import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:provider/provider.dart';
import 'package:sensors_plus/sensors_plus.dart';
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

  // ─── 平台参数工具 ───────────────────────────────────────────

  String get _platformParam {
    if (defaultTargetPlatform == TargetPlatform.iOS) return 'ios';
    if (defaultTargetPlatform == TargetPlatform.android) return 'android';
    return '';
  }

  String _withQuery(String url, Map<String, String> params) {
    final uri = Uri.tryParse(url);
    if (uri == null) return url;
    final merged = Map<String, String>.from(uri.queryParameters);
    merged.addAll(params);
    return uri.replace(queryParameters: merged).toString();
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

      final platform = _platformParam;
      final requestUrl = platform.isEmpty
          ? apiUrl
          : _withQuery(apiUrl, {'platform': platform});

      final dio = Dio();
      final response = await dio
          .get<dynamic>(
            requestUrl,
            options: Options(
              responseType: ResponseType.json,
              receiveTimeout: Duration(milliseconds: timeoutMillis),
              sendTimeout: Duration(milliseconds: timeoutMillis),
              followRedirects: true,
              headers: _browserHeaders(
                accept: _jsonAcceptHeader,
                referer: _originFromUrl(requestUrl),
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

    final title = _firstString(map, const [
      'title',
      'ad_title',
      'adTitle',
      'name',
    ]);
    final description = _firstString(map, const [
      'description',
      'desc',
      'sub_title',
      'subTitle',
      'summary',
    ]);
    final brandName = _firstString(map, const [
      'brand_name',
      'brandName',
      'advertiser',
      'app_name',
      'appName',
    ]);
    final brandIconUrl = _firstString(map, const [
      'brand_icon',
      'brandIcon',
      'icon',
      'logo',
      'app_icon',
    ]);
    final ctaText = _firstString(map, const [
      'cta_text',
      'ctaText',
      'button_text',
      'buttonText',
      'action_text',
      'actionText',
    ]);
    final interactiveType = _firstString(map, const [
      'interactive_type',
      'interactiveType',
      'interaction_type',
      'interactionType',
      'action_type',
    ]);
    final cardImageUrl = _firstString(map, const [
      'card_image',
      'cardImage',
      'thumb',
      'thumbnail',
      'small_image',
    ]);
    final cornerTag = _firstString(map, const [
      'corner_tag',
      'cornerTag',
      'ad_tag',
      'adTag',
      'tag',
    ]);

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
      title: title,
      description: description,
      brandName: brandName,
      brandIconUrl: brandIconUrl,
      ctaText: ctaText,
      interactiveType: interactiveType,
      cardImageUrl: cardImageUrl,
      cornerTag: cornerTag,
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

    final platform = _platformParam;
    final statusUrl = _withQuery(apiUrl, {
      'action': 'status',
      if (platform.isNotEmpty) 'platform': platform,
    });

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

  final String? title;
  final String? description;
  final String? brandName;
  final String? brandIconUrl;
  final String? ctaText;
  final String? interactiveType;
  final String? cardImageUrl;
  final String? cornerTag;

  const _SplashAdData({
    required this.mediaType,
    required this.mediaUrl,
    required this.targetUrl,
    required this.skipAfterSeconds,
    this.weight = 1,
    this.title,
    this.description,
    this.brandName,
    this.brandIconUrl,
    this.ctaText,
    this.interactiveType,
    this.cardImageUrl,
    this.cornerTag,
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

class _SplashAdOverlayState extends State<_SplashAdOverlay>
    with TickerProviderStateMixin {
  Player? _player;
  VideoController? _videoController;
  StreamSubscription<bool>? _completedSub;
  StreamSubscription<String>? _errorSub;
  StreamSubscription<bool>? _playingSub;

  bool _videoReady = false;
  bool _mediaReadyNotified = false;
  bool _mediaErrorNotified = false;
  bool _videoCompletedNotified = false;
  bool _cardVisible = true;
  Timer? _loadTimeoutTimer;

  // ─── 音频静音状态 ───────────────────────────────────────
  bool _muted = mkwMobileSplashAdVideoMuted;

  late final AnimationController _kenBurnsController;
  late final AnimationController _hintController;

  // ─── 传感器状态（摇一摇 / 翻转）────────────────────────

  StreamSubscription<AccelerometerEvent>? _accelerometerSub;
  bool _interactionTriggered = false;
  bool _sensorReady = false;
  int _shakeCount = 0;
  DateTime? _lastShakeTime;
  Timer? _flipConfirmTimer;
  Timer? _sensorInitTimer;
  bool? _initialIsPortrait;

  static const double _shakeThresholdG = 1.8;
  static const int _shakeRequiredCount = 3;
  static const Duration _shakeCooldown = Duration(milliseconds: 500);

  static const double _orientationAxisThreshold = 7.0;
  static const double _orientationRatio = 1.3;
  static const Duration _flipConfirmDuration = Duration(milliseconds: 300);

  static const Duration _sensorWarmupDuration = Duration(milliseconds: 800);

  bool get _hasTarget => widget.ad.targetUrl.trim().isNotEmpty;

  bool get _isVideoAd => widget.ad.mediaType == _SplashAdMediaType.video;

  bool get _showPromoCard {
    if (!_cardVisible) return false;
    final hasTitle = widget.ad.title?.trim().isNotEmpty ?? false;
    final hasDesc = widget.ad.description?.trim().isNotEmpty ?? false;
    final hasBrand = widget.ad.brandName?.trim().isNotEmpty ?? false;
    final hasCardImage = widget.ad.cardImageUrl?.trim().isNotEmpty ?? false;
    return _hasTarget || hasTitle || hasDesc || hasBrand || hasCardImage;
  }

  bool get _isInteractiveAd {
    final type = widget.ad.interactiveType?.trim().toLowerCase() ?? '';
    return type.isNotEmpty && type != 'click' && type != 'tap';
  }

  String get _interactionMode {
    final raw = (widget.ad.interactiveType ?? '').trim().toLowerCase();
    if (raw == 'flip' ||
        raw == 'rotate' ||
        raw == 'turn' ||
        raw == 'flip_phone') {
      return 'flip';
    }
    if (raw == 'shake' || raw == 'shake_phone') {
      return 'shake';
    }
    if (raw == 'slide' ||
        raw == 'swipe' ||
        raw == 'up' ||
        raw == 'slide_up') {
      return 'slide';
    }
    return 'click';
  }

  String get _hintTitle {
    switch (_interactionMode) {
      case 'flip':
        return '翻转手机';
      case 'shake':
        return '摇一摇手机';
      case 'slide':
        return '上滑查看详情';
      case 'click':
      default:
        final cta = widget.ad.ctaText?.trim();
        if (cta != null && cta.isNotEmpty) return cta;
        return '点击查看详情';
    }
  }

  String get _hintSubtitle {
    final desc = widget.ad.description?.trim();
    if (desc != null && desc.isNotEmpty) return desc;
    switch (_interactionMode) {
      case 'flip':
      case 'shake':
      case 'slide':
        return '跳转详情页或第三方应用';
      case 'click':
      default:
        final title = widget.ad.title?.trim();
        if (title != null && title.isNotEmpty) return title;
        return '跳转详情页或第三方应用';
    }
  }

  double get _skipProgress {
    final total = widget.ad.skipAfterSeconds;
    if (total <= 0) return 1.0;
    final remain = widget.remainingSeconds.clamp(0, total);
    return ((total - remain) / total).clamp(0.0, 1.0);
  }

  @override
  void initState() {
    super.initState();
    _kenBurnsController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 12),
    );
    _hintController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    )..repeat();
    _setupMedia();
    _startSensorDetection();
  }

  @override
  void dispose() {
    _loadTimeoutTimer?.cancel();
    _stopSensorDetection();
    _kenBurnsController.dispose();
    _hintController.dispose();
    _disposeVideo();
    super.dispose();
  }

  // ─── 静音控制 ──────────────────────────────────────────

  void _toggleMute() {
    final player = _player;
    if (player == null) return;
    setState(() => _muted = !_muted);
    try {
      player.setVolume(_muted ? 0 : 100);
    } catch (_) {}
  }

  // ─── 传感器检测（摇一摇 / 翻转）────────────────────────

  void _startSensorDetection() {
    if (_sensorReady || _interactionTriggered) return;
    if (!_hasTarget) return;

    final mode = _interactionMode;
    if (mode != 'flip' && mode != 'shake') return;

    _sensorInitTimer?.cancel();
    _sensorInitTimer = Timer(_sensorWarmupDuration, () {
      if (!mounted || _interactionTriggered) return;
      _sensorReady = true;
      try {
        _accelerometerSub = accelerometerEventStream(
          samplingPeriod: SensorInterval.gameInterval,
        ).listen(
          _onAccelerometerEvent,
          onError: (_) {},
          cancelOnError: false,
        );
      } catch (_) {}
    });
  }

  void _stopSensorDetection() {
    _sensorInitTimer?.cancel();
    _sensorInitTimer = null;
    _flipConfirmTimer?.cancel();
    _flipConfirmTimer = null;
    _accelerometerSub?.cancel();
    _accelerometerSub = null;
    _sensorReady = false;
  }

  void _onAccelerometerEvent(AccelerometerEvent event) {
    if (!mounted || _interactionTriggered || !_sensorReady) return;
    switch (_interactionMode) {
      case 'shake':
        _handleShakeEvent(event);
        break;
      case 'flip':
        _handleFlipEvent(event);
        break;
    }
  }

  void _handleShakeEvent(AccelerometerEvent event) {
    final gX = event.x / 9.80665;
    final gY = event.y / 9.80665;
    final gZ = event.z / 9.80665;
    final gForce = math.sqrt(gX * gX + gY * gY + gZ * gZ);

    if (gForce < _shakeThresholdG) return;

    final now = DateTime.now();
    if (_lastShakeTime != null &&
        now.difference(_lastShakeTime!) < _shakeCooldown) {
      return;
    }

    _shakeCount++;
    _lastShakeTime = now;

    if (_shakeCount >= _shakeRequiredCount) {
      _triggerSensorInteraction();
    }
  }

  void _handleFlipEvent(AccelerometerEvent event) {
    final absX = event.x.abs();
    final absY = event.y.abs();

    final isPortrait =
        absY > _orientationAxisThreshold && absY > absX * _orientationRatio;
    final isLandscape =
        absX > _orientationAxisThreshold && absX > absY * _orientationRatio;

    if (_initialIsPortrait == null) {
      if (isPortrait || isLandscape) {
        _initialIsPortrait = isPortrait;
      }
      return;
    }

    if (_initialIsPortrait == true && isLandscape) {
      _flipConfirmTimer ??= Timer(_flipConfirmDuration, () {
        if (mounted && !_interactionTriggered) {
          _triggerSensorInteraction();
        }
      });
    } else if (!isLandscape) {
      _flipConfirmTimer?.cancel();
      _flipConfirmTimer = null;
    }
  }

  void _triggerSensorInteraction() {
    if (_interactionTriggered) return;
    _interactionTriggered = true;
    _stopSensorDetection();
    _handleTapAd();
  }

  // ─── 媒体加载 ──────────────────────────────────────────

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
    _kenBurnsController.reset();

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

    // 用 _muted 状态初始化音量
    player.setVolume(_muted ? 0 : 100);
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
    if (!_kenBurnsController.isAnimating) {
      _kenBurnsController.forward(from: 0);
    }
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
    _stopSensorDetection();
    try {
      await _player?.pause();
    } catch (_) {}
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  void _showAdInfoSheet() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF121A2A),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        final brand = widget.ad.brandName?.trim();
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Text(
                      '广告信息',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      onPressed: () => Navigator.of(ctx).pop(),
                      icon: const Icon(
                        Icons.close_rounded,
                        color: Colors.white70,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  '广告主：${brand?.isNotEmpty == true ? brand! : '合作品牌'}',
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  '展示类型：开屏广告',
                  style: TextStyle(color: Colors.white70, fontSize: 13),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: widget.skippable
                      ? OutlinedButton(
                          onPressed: () {
                            Navigator.of(ctx).pop();
                            widget.onSkip();
                          },
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.white,
                            side: BorderSide(
                              color: Colors.white.withValues(alpha: 0.25),
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: const Text('关闭广告'),
                        )
                      : FilledButton(
                          onPressed: () => Navigator.of(ctx).pop(),
                          style: FilledButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: const Color(0xFF0B1F3A),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: const Text('我知道了'),
                        ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  // ─── 构建 ────────────────────────────────────────────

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
            onVerticalDragEnd: (details) {
              if (_hasTarget && (details.primaryVelocity ?? 0) < -280) {
                _handleTapAd();
              }
            },
            child: _buildMediaWithKenBurns(),
          ),
          _buildTopGradient(),
          _buildBottomGradient(),
          _buildTopBar(),
          _buildBottomHint(),
          if (_showPromoCard) _buildPromoCardPositioned(),
          _buildAdBadgePositioned(),
        ],
      ),
    );
  }

  Widget _buildMediaWithKenBurns() {
    return AnimatedBuilder(
      animation: _kenBurnsController,
      builder: (context, child) {
        final t = Curves.easeOutCubic.transform(_kenBurnsController.value);
        return Transform.scale(
          scale: 1.0 + 0.045 * t,
          alignment: Alignment.center,
          child: child,
        );
      },
      child: _buildMedia(),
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

  // ─── 大厂风格广告 UI ───────────────────────────────────

  Widget _buildTopGradient() {
    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.black.withValues(alpha: 0.55),
              Colors.black.withValues(alpha: 0.12),
              Colors.transparent,
            ],
            stops: const [0.0, 0.16, 0.32],
          ),
        ),
      ),
    );
  }

  Widget _buildBottomGradient() {
    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.transparent,
              Colors.black.withValues(alpha: 0.16),
              Colors.black.withValues(alpha: 0.80),
            ],
            stops: const [0.0, 0.45, 1.0],
          ),
        ),
      ),
    );
  }

  Widget _buildTopBar() {
    return Positioned(
      left: 0,
      right: 0,
      top: 0,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: _buildTopLeftBrand(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_isInteractiveAd) ...[
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.38),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.16),
                            ),
                          ),
                          child: const Text(
                            '互动广告',
                            style: TextStyle(
                              color: Colors.white70,
                              fontSize: 11,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                      ],
                      _buildSkipButton(),
                    ],
                  ),
                ],
              ),
              // 视频广告：喇叭按钮（跳过按钮下方）
              if (_isVideoAd) ...[
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: _buildMuteButton(),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMuteButton() {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _toggleMute,
      child: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.42),
          shape: BoxShape.circle,
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.22),
          ),
        ),
        child: Icon(
          _muted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
          color: Colors.white,
          size: 20,
        ),
      ),
    );
  }

  Widget _buildTopLeftBrand() {
    final brandName = widget.ad.brandName?.trim();
    final iconUrl = widget.ad.brandIconUrl?.trim();
    final tag = widget.ad.cornerTag?.trim();
    final hasBrand = (brandName != null && brandName.isNotEmpty) ||
        (iconUrl != null && iconUrl.startsWith('http'));
    if (!hasBrand && (tag == null || tag.isEmpty)) {
      return const SizedBox.shrink();
    }

    return Container(
      constraints: const BoxConstraints(maxWidth: 160),
      padding: const EdgeInsets.fromLTRB(6, 5, 12, 5),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.38),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (iconUrl != null && iconUrl.startsWith('http'))
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.network(
                iconUrl,
                width: 22,
                height: 22,
                fit: BoxFit.cover,
                headers: _browserHeaders(
                  accept: _imageAcceptHeader(),
                  referer: _originFromUrl(iconUrl),
                ),
                errorBuilder: (_, __, ___) => const Icon(
                  Icons.play_circle_fill_rounded,
                  color: Colors.white,
                  size: 22,
                ),
              ),
            )
          else
            const Icon(
              Icons.play_circle_fill_rounded,
              color: Colors.white,
              size: 22,
            ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              brandName?.isNotEmpty == true
                  ? brandName!
                  : (tag?.isNotEmpty == true ? tag! : '品牌广告'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.2,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSkipButton() {
    final skippable = widget.skippable;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: skippable ? widget.onSkip : null,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        constraints: const BoxConstraints(minWidth: 64, minHeight: 34),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: skippable ? 0.58 : 0.42),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: Colors.white.withValues(alpha: skippable ? 0.38 : 0.22),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.18),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!skippable) ...[
              SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(
                  strokeWidth: 1.8,
                  value: _skipProgress,
                  color: Colors.white,
                  backgroundColor: Colors.white.withValues(alpha: 0.2),
                ),
              ),
              const SizedBox(width: 6),
            ],
            Text(
              skippable ? '跳过' : '${widget.remainingSeconds}s',
              style: TextStyle(
                color: Colors.white.withValues(alpha: skippable ? 1.0 : 0.9),
                fontSize: 13,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.3,
              ),
            ),
            if (skippable) ...[
              const SizedBox(width: 2),
              const Icon(
                Icons.arrow_forward_ios_rounded,
                size: 11,
                color: Colors.white,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildBottomHint() {
    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            0,
            _showPromoCard ? 132 : 20,
            22,
          ),
          child: Align(
            alignment: Alignment.bottomCenter,
            child: _buildInteractiveHint(),
          ),
        ),
      ),
    );
  }

  Widget _buildInteractiveHint() {
    switch (_interactionMode) {
      case 'flip':
        return _buildFlipHint();
      case 'shake':
        return _buildShakeHint();
      case 'slide':
        return _buildSlideHint();
      case 'click':
      default:
        return _buildClickHint();
    }
  }

  Widget _buildFlipHint() {
    return AnimatedBuilder(
      animation: _hintController,
      builder: (context, _) {
        final t = _hintController.value;
        final wave = math.sin(t * math.pi * 2);
        final flipAngle = wave * 0.22;
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: 58,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Opacity(
                    opacity: 0.65 + 0.35 * wave.abs(),
                    child: Transform.translate(
                      offset: Offset(-4 * wave, 0),
                      child: const Icon(
                        Icons.arrow_back_rounded,
                        color: Colors.white70,
                        size: 24,
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Transform(
                    alignment: Alignment.center,
                    transform: Matrix4.identity()
                      ..setEntry(3, 2, 0.0015)
                      ..rotateY(flipAngle),
                    child: Container(
                      width: 38,
                      height: 58,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.white, width: 2.2),
                        color: Colors.white.withValues(alpha: 0.08),
                      ),
                      alignment: Alignment.center,
                      child: Container(
                        width: 10,
                        height: 2,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.9),
                          borderRadius: BorderRadius.circular(1),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Opacity(
                    opacity: 0.65 + 0.35 * (1 - wave.abs()),
                    child: Transform.translate(
                      offset: Offset(4 * wave, 0),
                      child: const Icon(
                        Icons.arrow_forward_rounded,
                        color: Colors.white70,
                        size: 24,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Text(
              _hintTitle,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 17,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.6,
                shadows: [
                  Shadow(
                    color: Colors.black54,
                    blurRadius: 8,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Text(
              _hintSubtitle,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.82),
                fontSize: 13,
                fontWeight: FontWeight.w500,
                letterSpacing: 0.3,
                shadows: const [
                  Shadow(
                    color: Colors.black54,
                    blurRadius: 6,
                    offset: Offset(0, 1),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildSlideHint() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedBuilder(
          animation: _hintController,
          builder: (context, _) {
            final t = _hintController.value;
            final offsetY = -5 + 5 * math.sin(t * math.pi * 2);
            return Transform.translate(
              offset: Offset(0, offsetY),
              child: Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: 0.14),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.35),
                  ),
                ),
                child: const Icon(
                  Icons.keyboard_arrow_up_rounded,
                  color: Colors.white,
                  size: 30,
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 10),
        Text(
          _hintTitle,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 16,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.5,
            shadows: [
              Shadow(
                color: Colors.black54,
                blurRadius: 8,
                offset: Offset(0, 2),
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Text(
          _hintSubtitle,
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.82),
            fontSize: 13,
            fontWeight: FontWeight.w500,
            shadows: const [
              Shadow(
                color: Colors.black54,
                blurRadius: 6,
                offset: Offset(0, 1),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildShakeHint() {
    return AnimatedBuilder(
      animation: _hintController,
      builder: (context, _) {
        final t = _hintController.value;
        final angle = math.sin(t * math.pi * 4) * 0.14;
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Transform.rotate(
              angle: angle,
              alignment: Alignment.center,
              child: Container(
                width: 44,
                height: 58,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(color: Colors.white, width: 2.2),
                  color: Colors.white.withValues(alpha: 0.08),
                ),
                alignment: Alignment.center,
                child: const Icon(
                  Icons.vibration_rounded,
                  color: Colors.white,
                  size: 22,
                ),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              _hintTitle,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.5,
                shadows: [
                  Shadow(
                    color: Colors.black54,
                    blurRadius: 8,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Text(
              _hintSubtitle,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.82),
                fontSize: 13,
                fontWeight: FontWeight.w500,
                shadows: const [
                  Shadow(
                    color: Colors.black54,
                    blurRadius: 6,
                    offset: Offset(0, 1),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildClickHint() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _hasTarget ? _handleTapAd : null,
          child: AnimatedBuilder(
            animation: _hintController,
            builder: (context, _) {
              final t = _hintController.value;
              final pulse = 0.5 - 0.5 * math.cos(t * math.pi * 2);
              return Transform.scale(
                scale: 1.0 + 0.03 * pulse,
                child: Opacity(
                  opacity: _hasTarget ? 1.0 : 0.55,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 22,
                      vertical: 11,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.94),
                      borderRadius: BorderRadius.circular(999),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.25),
                          blurRadius: 18,
                          offset: const Offset(0, 8),
                        ),
                        BoxShadow(
                          color: Colors.white.withValues(alpha: 0.18 * pulse),
                          blurRadius: 24,
                          spreadRadius: 2,
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _hintTitle,
                          style: const TextStyle(
                            color: Color(0xFF0B1F3A),
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.3,
                          ),
                        ),
                        const SizedBox(width: 5),
                        const Icon(
                          Icons.arrow_forward_rounded,
                          size: 17,
                          color: Color(0xFF0B1F3A),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 10),
        Text(
          _hintSubtitle,
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.82),
            fontSize: 12.5,
            fontWeight: FontWeight.w500,
            shadows: const [
              Shadow(
                color: Colors.black54,
                blurRadius: 6,
                offset: Offset(0, 1),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPromoCardPositioned() {
    final bottomInset = MediaQuery.of(context).padding.bottom;
    return Positioned(
      right: 12,
      bottom: bottomInset + 86,
      child: _buildPromoCard(),
    );
  }

  Widget _buildPromoCard() {
    final cardTitle = (widget.ad.title?.trim().isNotEmpty == true)
        ? widget.ad.title!.trim()
        : (widget.ad.ctaText?.trim().isNotEmpty == true
            ? widget.ad.ctaText!.trim()
            : '查看详情');
    final imageUrl = widget.ad.cardImageUrl?.trim();
    final hasImage = imageUrl != null && imageUrl.startsWith('http');

    return GestureDetector(
      onTap: _hasTarget ? _handleTapAd : null,
      child: SizedBox(
        width: 104,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.28),
                  width: 1,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.35),
                    blurRadius: 16,
                    offset: const Offset(0, 8),
                  ),
                ],
                color: const Color(0xFF1A2438),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AspectRatio(
                    aspectRatio: 1.0,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (hasImage)
                          Image.network(
                            imageUrl,
                            fit: BoxFit.cover,
                            headers: _browserHeaders(
                              accept: _imageAcceptHeader(),
                              referer: _originFromUrl(imageUrl),
                            ),
                            errorBuilder: (_, __, ___) =>
                                _defaultCardPlaceholder(),
                          )
                        else
                          _defaultCardPlaceholder(),
                        DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Colors.transparent,
                                Colors.black.withValues(alpha: 0.55),
                              ],
                              stops: const [0.55, 1.0],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 6,
                    ),
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0xFF3A2A14), Color(0xFF24180B)],
                      ),
                    ),
                    child: Text(
                      cardTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xFFFFD98A),
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.2,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Positioned(
              right: -6,
              top: -6,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(() => _cardVisible = false),
                child: Container(
                  width: 20,
                  height: 20,
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.62),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.25),
                    ),
                  ),
                  child: const Icon(
                    Icons.close_rounded,
                    size: 13,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _defaultCardPlaceholder() {
    final iconUrl = widget.ad.brandIconUrl?.trim();
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF1E88E5), Color(0xFF0D47A1)],
        ),
      ),
      alignment: Alignment.center,
      child: (iconUrl != null && iconUrl.startsWith('http'))
          ? ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.network(
                iconUrl,
                width: 40,
                height: 40,
                fit: BoxFit.cover,
                headers: _browserHeaders(
                  accept: _imageAcceptHeader(),
                  referer: _originFromUrl(iconUrl),
                ),
              ),
            )
          : const Icon(
              Icons.touch_app_rounded,
              color: Colors.white,
              size: 34,
            ),
    );
  }

  Widget _buildAdBadgePositioned() {
    final bottomInset = MediaQuery.of(context).padding.bottom;
    return Positioned(
      left: 12,
      bottom: bottomInset + 12,
      child: _buildAdBadge(),
    );
  }

  Widget _buildAdBadge() {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _showAdInfoSheet,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.42),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.18),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              '广告',
              style: TextStyle(
                color: Colors.white70,
                fontSize: 10,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(width: 3),
            Icon(
              Icons.info_outline_rounded,
              size: 11,
              color: Colors.white.withValues(alpha: 0.7),
            ),
          ],
        ),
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