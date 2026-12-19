import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:cloudreve4_flutter/data/models/login_config_model.dart';
import 'package:cloudreve4_flutter/main.dart' show isOnLoginPage;
import 'package:cloudreve4_flutter/mkw_packager/generated/qr_login_config.dart';
import 'package:cloudreve4_flutter/presentation/widgets/agreement_checkbox.dart';
import 'package:cloudreve4_flutter/services/captcha_service.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:window_manager/window_manager.dart';

import '../../../config/brand_config.dart';
import '../../../core/exceptions/app_exception.dart';
import '../../../core/validators/string_validator.dart';
import '../../../router/app_router.dart';
import '../../../services/api_service.dart';
import '../../../services/auth_service.dart';
import '../../../services/qr_login_service.dart';
import '../../../services/server_service.dart';
import '../../providers/auth_provider.dart';
import '../../widgets/toast_helper.dart';
import 'widgets/auth_server_sheets.dart';
import 'widgets/login_error_parser.dart';
import 'widgets/two_factor_dialog.dart';

class LoginDesktopPage extends StatefulWidget {
  final bool showBackButton;

  const LoginDesktopPage({
    super.key,
    this.showBackButton = false,
  });

  @override
  State<LoginDesktopPage> createState() => _LoginDesktopPageState();
}

enum _LoginMode { qr, password, forgot, register }

class _LoginDesktopPageState extends State<LoginDesktopPage>
    with TickerProviderStateMixin {
  static const Color _bg = Color(0xFF08080C);
  static const Color _panelBg = Color(0xFF0E0E14);
  static const Color _cardBg = Color(0xFF14141C);
  static const Color _themeGreen = Color(0xFFA8C65A);
  static const Color _themeBlue = Color(0xFF7A7CFF);

  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _focusNode = FocusNode();
  final _forgotEmailController = TextEditingController();
  final _registerEmailController = TextEditingController();
  final _registerPasswordController = TextEditingController();
  final _registerConfirmPasswordController = TextEditingController();
  final _forgotFormKey = GlobalKey<FormState>();
  final _registerFormKey = GlobalKey<FormState>();

  late final AnimationController _entranceController;
  late final AnimationController _markController;
  late final Animation<Offset> _loginSlideAnimation;
  late final Animation<double> _loginFadeAnimation;

  bool _obscurePassword = true;
  bool _obscureRegisterPassword = true;
  bool _obscureRegisterConfirmPassword = true;
  bool _rememberMe = false;
  bool _agreedToAgreements = false;
  bool _isLoading = false;
  String? _inlineAuthError;

  _LoginMode _loginMode =
      mkwQrLoginEnabled && BrandConfig.qrLoginEnabled
          ? _LoginMode.qr
          : _LoginMode.password;
  bool _isQrLoading = false;
  String? _qrError;
  bool _qrRelayUnavailable = false;
  QrLoginSession? _qrSession;
  Timer? _qrPollTimer;

  String? _siteName;
  String? _siteDescription;

  LoginConfigModel _loginConfig = const LoginConfigModel();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      isOnLoginPage.value = true;
    });
    _entranceController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1180),
    );
    _markController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 12),
    )..repeat();
    _loginSlideAnimation =
        Tween<Offset>(begin: const Offset(-0.28, 0), end: Offset.zero).animate(
          CurvedAnimation(
            parent: _entranceController,
            curve: const Interval(0.24, 1, curve: Curves.easeOutCubic),
          ),
        );
    _loginFadeAnimation = CurvedAnimation(
      parent: _entranceController,
      curve: const Interval(0.18, 0.86, curve: Curves.easeOut),
    );
    _entranceController.forward();

    _loadRememberedInfo();

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _loadLoginConfig();
      await _loadSiteBrand();
      if (mounted && mkwQrLoginEnabled) _startQrLogin();
    });
  }

  @override
  void dispose() {
    scheduleMicrotask(() {
      isOnLoginPage.value = false;
    });
    _qrPollTimer?.cancel();
    _entranceController.dispose();
    _markController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _forgotEmailController.dispose();
    _registerEmailController.dispose();
    _registerPasswordController.dispose();
    _registerConfirmPasswordController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _handleBackToPreviousPage() {
    _qrPollTimer?.cancel();
    _focusNode.unfocus();
    Navigator.of(context).pop(false);
  }

  Future<void> _loadRememberedInfo() async {
    final server = ServerService.instance.currentServer;
    if (server != null) {
      setState(() {
        if (server.email != null) {
          _emailController.text = server.email!;
        }
        if (server.password != null && server.rememberMe) {
          _passwordController.text = server.password!;
        }
        _rememberMe = server.rememberMe;
      });
    }
  }

  Future<void> _loadLoginConfig() async {
    final server = ServerService.instance.currentServer;
    if (server == null) return;

    try {
      await ApiService.instance.setBaseUrl(server.baseUrl);
      final config = await AuthService.instance.getLoginConfig().timeout(
        const Duration(seconds: 10),
      );

      if (!mounted) return;
      setState(() => _loginConfig = config);

      CaptchaService.instance.clearCaptcha();
      if (config.loginCaptcha) {
        await CaptchaService.instance.loadCaptcha(server.baseUrl);
        if (mounted) setState(() {});
      }
    } catch (_) {}
  }

  Future<void> _loadSiteBrand() async {
    final server = ServerService.instance.currentServer;
    if (server == null) return;

    final fallbackName = server.label.trim().isEmpty
        ? '小白云盘'
        : server.label.trim();
    final fallbackDescription = '登录后继续管理你的云端文件。';

    String? siteName;
    String? description;

    try {
      await ApiService.instance.setBaseUrl(server.baseUrl);
      final config = await AuthService.instance.getBasicSiteConfig().timeout(
        const Duration(seconds: 8),
      );

      siteName = _firstString(config, const [
        'title',
        'name',
        'site_name',
        'siteName',
        'site_title',
        'siteTitle',
        'app_name',
        'appName',
        'product_name',
      ]);
      description = _firstString(config, const [
        'description',
        'site_description',
        'siteDescription',
        'subtitle',
        'sub_title',
        'site_subtitle',
        'siteSubtitle',
        'site_notice',
        'notice',
      ]);
    } catch (_) {}

    try {
      final htmlBrand = await _fetchSiteHtmlBrand(
        server.baseUrl,
      ).timeout(const Duration(seconds: 8));
      siteName = htmlBrand.title ?? siteName;
      description = htmlBrand.description ?? description;
    } catch (_) {}

    if (!mounted) return;
    setState(() {
      _siteName = _cleanSiteText(siteName) ?? fallbackName;
      _siteDescription = _cleanSiteText(description) ?? fallbackDescription;
    });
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

    for (final entry in data.entries) {
      final value = entry.value;
      if (value is Map) {
        final found = _firstString(Map<String, dynamic>.from(value), keys);
        if (found != null) return found;
      }
    }
    return null;
  }

  String? _cleanSiteText(String? value) {
    if (value == null) return null;
    final text = value
        .replaceAll(RegExp(r'<[^>]+>'), '')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return text.isEmpty ? null : text;
  }

  Future<_SiteHtmlBrand> _fetchSiteHtmlBrand(String baseUrl) async {
    final site = QrLoginService.cloudreveSiteBase(baseUrl);
    final uri = Uri.parse(site);
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    try {
      final request = await client.getUrl(uri);
      request.headers.set(
        HttpHeaders.acceptHeader,
        'text/html,application/xhtml+xml',
      );
      final response = await request.close();
      final html = await utf8.decodeStream(response);
      return _SiteHtmlBrand(
        title: _extractHtmlTitle(html),
        description: _extractMetaContent(html, 'description'),
      );
    } finally {
      client.close(force: true);
    }
  }

  String? _extractHtmlTitle(String html) {
    final match = RegExp(
      r'<title[^>]*>(.*?)</title>',
      caseSensitive: false,
      dotAll: true,
    ).firstMatch(html);
    return _decodeHtmlText(match?.group(1));
  }

  String? _extractMetaContent(String html, String name) {
    final escaped = RegExp.escape(name);
    final patterns = [
      RegExp(
        '<meta[^>]+name=["\\\']$escaped["\\\'][^>]+content=["\\\']([^"\\\']+)["\\\'][^>]*>',
        caseSensitive: false,
        dotAll: true,
      ),
      RegExp(
        '<meta[^>]+content=["\\\']([^"\\\']+)["\\\'][^>]+name=["\\\']$escaped["\\\'][^>]*>',
        caseSensitive: false,
        dotAll: true,
      ),
    ];
    for (final pattern in patterns) {
      final match = pattern.firstMatch(html);
      final value = _decodeHtmlText(match?.group(1));
      if (value != null && value.isNotEmpty) return value;
    }
    return null;
  }

  String? _decodeHtmlText(String? value) {
    if (value == null) return null;
    final text = value
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .trim();
    return text.isEmpty ? null : text;
  }

  Future<void> _showServerSelector() async {
    if (BrandConfig.hasFixedServer) return;

    await showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        backgroundColor: _cardBg,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(28),
          side: const BorderSide(color: Colors.white12),
        ),
        child: Theme(
          data: _buildDarkTheme(),
          child: const SizedBox(
            width: 560,
            height: 520,
            child: ServerSelectorSheet(),
          ),
        ),
      ),
    );
    await _loadRememberedInfo();
    await _loadLoginConfig();
    await _loadSiteBrand();
    if (mounted && _loginMode == _LoginMode.qr) _startQrLogin();
  }

  Future<void> _showServerManagement() async {
    if (BrandConfig.hasFixedServer) return;

    await showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        backgroundColor: _cardBg,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(28),
          side: const BorderSide(color: Colors.white12),
        ),
        child: Theme(
          data: _buildDarkTheme(),
          child: const SizedBox(
            width: 620,
            height: 620,
            child: ServerManagementSheet(),
          ),
        ),
      ),
    );
    await _loadRememberedInfo();
    await _loadLoginConfig();
    await _loadSiteBrand();
    if (mounted && _loginMode == _LoginMode.qr) _startQrLogin();
  }

  Future<void> _login() async {
    if (!_agreedToAgreements) {
      ToastHelper.failure('请先阅读并勾选同意用户协议和隐私协议');
      return;
    }
    if (!_formKey.currentState!.validate()) return;

    final captcha = CaptchaService.instance;

    if (_loginConfig.loginCaptcha && !captcha.isWebCaptchaVerified) {
      ToastHelper.failure('请先完成人机验证');
      return;
    }

    final navigator = Navigator.of(context);
    final authProvider = Provider.of<AuthProvider>(context, listen: false);

    setState(() => _isLoading = true);

    try {
      final captchaParams = _loginConfig.loginCaptcha
          ? captcha.getCaptchaParams()
          : <String, String>{};

      final success = await authProvider
          .passwordLogin(
            email: _emailController.text.trim(),
            password: _passwordController.text,
            rememberMe: _rememberMe,
            captcha: captchaParams['captcha'],
            ticket: captchaParams['ticket'],
          )
          .timeout(
            const Duration(seconds: 15),
            onTimeout: () => throw Exception('请求超时'),
          );

      if (mounted) setState(() => _isLoading = false);

      if (success && mounted) {
        _focusNode.unfocus();
        ToastHelper.success('登录成功');
        await Future.delayed(const Duration(seconds: 1));
        if (mounted) {
          if (widget.showBackButton) {
            navigator.pushNamedAndRemoveUntil(RouteNames.home, (route) => false);
          } else {
            navigator.pushReplacementNamed(RouteNames.home);
          }
        }
      } else if (mounted) {
        if (_loginConfig.loginCaptcha) {
          await captcha.refreshCaptcha();
          setState(() {});
        }

        final errorMessage = authProvider.errorMessage;
        if (errorMessage != null && errorMessage.isNotEmpty) {
          final errorMsg = parseLoginErrorMessage(errorMessage);
          ToastHelper.failure(errorMsg);
        } else {
          ToastHelper.failure('登录失败');
        }
      }
    } on TwoFactorRequiredException catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        _showTwoFactorDialog(e.sessionId);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        if (_loginConfig.loginCaptcha) {
          await captcha.refreshCaptcha();
          setState(() {});
        }

        final errorMsg = parseLoginErrorMessage(e.toString());
        ToastHelper.failure(errorMsg);
      }
    }
  }

  Future<void> _showTwoFactorDialog(String sessionId) async {
    final success = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => Theme(
        data: _buildDarkTheme(),
        child: TwoFactorDialog(
          sessionId: sessionId,
          email: _emailController.text.trim(),
          password: _passwordController.text,
          rememberMe: _rememberMe,
        ),
      ),
    );

    if (success != true || !mounted) return;

    _focusNode.unfocus();
    ToastHelper.success('登录成功');
    await Future.delayed(const Duration(seconds: 1));
    if (mounted) {
      final navigator = Navigator.of(context);
      if (widget.showBackButton) {
        navigator.pushNamedAndRemoveUntil(RouteNames.home, (route) => false);
      } else {
        navigator.pushReplacementNamed(RouteNames.home);
      }
    }
  }

  Future<void> _switchLoginMode(_LoginMode mode) async {
    if (_loginMode == mode) return;
    _focusNode.unfocus();
    setState(() {
      _loginMode = mode;
      _qrError = null;
      _qrRelayUnavailable = false;
      _inlineAuthError = null;
    });
    if (mode == _LoginMode.qr) {
      _startQrLogin();
    } else {
      _qrPollTimer?.cancel();
      await _ensureCaptchaForMode(mode);
    }
  }

  bool _modeRequiresCaptcha(_LoginMode mode) {
    return switch (mode) {
      _LoginMode.password => _loginConfig.loginCaptcha,
      _LoginMode.forgot => _loginConfig.forgetCaptcha,
      _LoginMode.register => _loginConfig.regCaptcha,
      _LoginMode.qr => false,
    };
  }

  Future<void> _ensureCaptchaForMode(_LoginMode mode) async {
    if (!_modeRequiresCaptcha(mode)) return;
    final server = ServerService.instance.currentServer;
    if (server == null) return;
    CaptchaService.instance.clearCaptcha();
    await CaptchaService.instance.loadCaptcha(server.baseUrl);
    if (mounted) setState(() {});
  }

  Future<void> _refreshCaptchaAfterFailure(_LoginMode mode) async {
    if (!_modeRequiresCaptcha(mode)) return;
    await CaptchaService.instance.refreshCaptcha();
    if (mounted) setState(() {});
  }

  Future<void> _startQrLogin() async {
    if (!BrandConfig.qrLoginEnabled) {
      _qrPollTimer?.cancel();
      return;
    }
    if (!_agreedToAgreements) {
      ToastHelper.failure('请先阅读并勾选同意用户协议和隐私协议');
      return;
    }
    final server = ServerService.instance.currentServer;
    if (server == null) {
      setState(() {
        _qrSession = null;
        _qrError = '请先选择服务器';
      });
      return;
    }

    _qrPollTimer?.cancel();
    setState(() {
      _isQrLoading = true;
      _qrError = null;
      _qrRelayUnavailable = false;
      _qrSession = null;
    });

    try {
      final relayBaseUrl = QrLoginService.relayBaseForCloudreve(server.baseUrl);
      try {
        await QrLoginService.instance
            .healthCheck(relayBaseUrl)
            .timeout(const Duration(seconds: 6));
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _isQrLoading = false;
          _qrRelayUnavailable = true;
          _qrError =
              '健康检查失败, 扫描登录不可用, 请检查二维码插件是否正常部署\n($relayBaseUrl/api/health)';
        });
        return;
      }

      final session = await QrLoginService.instance
          .createSession(
            cloudreveBaseUrl: server.baseUrl,
            deviceName: 'Windows 客户端',
          )
          .timeout(const Duration(seconds: 12));
      if (!mounted) return;
      setState(() {
        _qrSession = session;
        _isQrLoading = false;
        _qrError = null;
        _qrRelayUnavailable = false;
      });
      _qrPollTimer = Timer.periodic(
        const Duration(milliseconds: 1500),
        (_) => _pollQrLoginResult(),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isQrLoading = false;
        _qrError =
            '无法连接扫码登录中转服务，请确认服务器已安装 /qr-login-relay。\n${parseLoginErrorMessage(e.toString())}';
      });
    }
  }

  Future<void> _pollQrLoginResult() async {
    final session = _qrSession;
    if (session == null || _isLoading) return;

    try {
      final status = await QrLoginService.instance.getStatus(session);
      if (!mounted) return;

      final normalizedStatus = status.status.trim().toLowerCase();

      if (_isQrAuthorizedStatus(normalizedStatus)) {
        _qrPollTimer?.cancel();
        setState(() => _isLoading = true);
        final payload = await QrLoginService.instance.getResult(session);
        if (!QrLoginService.isSameCloudreve(
          ServerService.instance.currentServer?.baseUrl ?? '',
          payload.cloudreveBaseUrl,
        )) {
          throw Exception('手机端授权站点与当前客户端站点不一致');
        }
        await _completeQrLogin(payload);
        return;
      }

      if (normalizedStatus == 'expired') {
        _qrPollTimer?.cancel();
        setState(() => _qrError = '二维码已过期，请重新生成');
        return;
      }

      if (normalizedStatus == 'scanned') {
        setState(() => _qrError = '手机已扫码，请在手机端确认登录');
        return;
      }

      if (status.message != null && status.message!.isNotEmpty) {
        setState(() => _qrError = status.message);
      }
    } catch (e, stackTrace) {
      debugPrint('[QR][desktop] poll failed: $e');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  bool _isQrAuthorizedStatus(String status) {
    return const {
      'authorized',
      'confirmed',
      'success',
      'completed',
      'done',
    }.contains(status);
  }

  Future<void> _completeQrLogin(QrLoginTokenPayload payload) async {
    try {
      final authProvider = Provider.of<AuthProvider>(context, listen: false);

      await ServerService.instance.updateCurrentServerLogin(user: payload.user);

      authProvider.setUser(payload.user);
      authProvider.setState(AuthState.authenticated);

      if (!mounted) return;
      setState(() => _isLoading = false);
      _focusNode.unfocus();
      ToastHelper.success('扫码登录成功');
      await Future.delayed(const Duration(milliseconds: 600));
      if (mounted) {
        final navigator = Navigator.of(context);
        if (widget.showBackButton) {
          navigator.pushNamedAndRemoveUntil(RouteNames.home, (route) => false);
        } else {
          navigator.pushReplacementNamed(RouteNames.home);
        }
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _qrError = parseLoginErrorMessage(e.toString());
      });
      ToastHelper.failure(_qrError ?? '扫码登录失败');
    }
  }

  ThemeData _buildDarkTheme({bool compact = false}) {
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: const ColorScheme.dark(
        primary: _themeGreen,
        onPrimary: Colors.black,
        secondary: _themeGreen,
        onSecondary: Colors.black,
        surface: _cardBg,
        onSurface: Colors.white,
        error: Color(0xFFFF6B6B),
        onError: Colors.white,
      ),
      scaffoldBackgroundColor: _bg,
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white.withValues(alpha: 0.04),
        labelStyle: TextStyle(color: Colors.white.withValues(alpha: 0.5)),
        hintStyle: TextStyle(color: Colors.white.withValues(alpha: 0.28)),
        prefixIconColor: Colors.white.withValues(alpha: 0.4),
        suffixIconColor: Colors.white.withValues(alpha: 0.4),
        contentPadding: EdgeInsets.symmetric(
          horizontal: 14,
          vertical: compact ? 13 : 16,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: _themeGreen, width: 1.5),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: _themeGreen,
          textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
        ),
      ),
      checkboxTheme: CheckboxThemeData(
        checkColor: WidgetStateProperty.all(Colors.black),
        fillColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return _themeGreen;
          return Colors.transparent;
        }),
        side: BorderSide(color: Colors.white.withValues(alpha: 0.25), width: 1.4),
      ),
      dialogTheme: const DialogThemeData(backgroundColor: _cardBg),
    );
  }

  double _compactBrandHeight(double viewportHeight) {
    return (viewportHeight * 0.29).clamp(180.0, 252.0).toDouble();
  }

  @override
  Widget build(BuildContext context) {
    final isCompactScreen = MediaQuery.sizeOf(context).width < 760;
    final theme = _buildDarkTheme(compact: isCompactScreen);
    return Theme(
      data: theme,
      child: Scaffold(
        backgroundColor: _bg,
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, viewport) {
              final compact = viewport.maxWidth < 760;
              return Stack(
                children: [
                  Positioned.fill(
                    child: compact
                        ? SingleChildScrollView(
                            padding: EdgeInsets.zero,
                            child: ConstrainedBox(
                              constraints: BoxConstraints(
                                minHeight: viewport.maxHeight,
                              ),
                              child: _buildLoginShell(
                                theme,
                                compact: true,
                                viewportHeight: viewport.maxHeight,
                              ),
                            ),
                          )
                        : _buildLoginShell(theme, compact: false),
                  ),
                  if (Platform.isWindows || Platform.isLinux)
                    const Positioned(
                      left: 0,
                      right: 132,
                      top: 0,
                      height: 58,
                      child: DragToMoveArea(child: SizedBox.expand()),
                    ),
                  if (widget.showBackButton)
                    Positioned(
                      top: 14,
                      left: 18,
                      child: _LoginGlassBackButton(
                        onTap: _handleBackToPreviousPage,
                      ),
                    ),
                  if (Platform.isWindows || Platform.isLinux)
                    const Positioned(
                      top: 14,
                      right: 18,
                      child: _LoginWindowControls(),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildLoginShell(
    ThemeData theme, {
    required bool compact,
    double? viewportHeight,
  }) {
    if (compact) {
      final vh = viewportHeight ?? MediaQuery.sizeOf(context).height;
      final brandHeight = _compactBrandHeight(vh);
      return ColoredBox(
        color: _panelBg,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildBrandPanel(
              theme,
              compact: true,
              fixedHeight: brandHeight,
              viewportHeight: vh,
            ),
            _buildLoginPanel(
              theme,
              compact: true,
              minHeight: math.max(0.0, vh - brandHeight),
            ),
          ],
        ),
      );
    }

    return SizedBox.expand(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            flex: 11,
            child: FadeTransition(
              opacity: CurvedAnimation(
                parent: _entranceController,
                curve: const Interval(0, 0.46, curve: Curves.easeOut),
              ),
              child: _buildBrandPanel(theme, compact: false),
            ),
          ),
          Expanded(
            flex: 9,
            child: FadeTransition(
              opacity: _loginFadeAnimation,
              child: SlideTransition(
                position: _loginSlideAnimation,
                child: _buildLoginPanel(theme, compact: false),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ═══════════════ 品牌区 ═══════════════

  Widget _buildBrandPanel(
    ThemeData theme, {
    required bool compact,
    double? fixedHeight,
    double? viewportHeight,
  }) {
    final server = ServerService.instance.currentServer;
    final siteName = _siteName ??
        (server?.label.trim().isNotEmpty == true
            ? server!.label.trim()
            : '小白云盘');
    final siteDescription = _siteDescription ?? '登录后继续管理你的云端文件。';

    return LayoutBuilder(
      builder: (context, constraints) {
        final vh = viewportHeight ??
            (constraints.maxHeight.isFinite ? constraints.maxHeight : 760.0);
        final panelHeight = fixedHeight ?? _compactBrandHeight(vh);

        final availableWidth = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : (compact ? 390.0 : 760.0);
        final availableHeight = compact
            ? panelHeight
            : (constraints.maxHeight.isFinite ? constraints.maxHeight : 720.0);

        final designWidth = compact ? 390.0 : 620.0;
        final designHeight = compact ? 220.0 : 560.0;
        final brandScale = math
            .min(availableWidth / designWidth, availableHeight / designHeight)
            .clamp(0.58, 1.0)
            .toDouble();

        final markSize = (compact ? 62.0 : 148.0) * brandScale;
        final titleSize = (compact ? 24.0 : 40.0) * brandScale;

        final brandContent = SizedBox(
          width: (compact ? 390.0 : 520.0) * brandScale,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _buildBrandMark(markSize),
              SizedBox(height: (compact ? 11.0 : 30.0) * brandScale),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: 460.0 * brandScale),
                child: Text(
                  siteName,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.headlineMedium?.copyWith(
                    fontSize: titleSize.clamp(compact ? 20.0 : 22.0, 40.0),
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                    letterSpacing: -0.5,
                    height: 1.15,
                    shadows: [
                      Shadow(
                        color: _themeGreen.withValues(alpha: 0.22),
                        blurRadius: 18 * brandScale,
                      ),
                    ],
                  ),
                ),
              ),
              SizedBox(height: (compact ? 7.0 : 12.0) * brandScale),
              _buildAnimatedDivider(brandScale),
              SizedBox(height: (compact ? 9.0 : 16.0) * brandScale),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: 420.0 * brandScale),
                child: _buildSiteAnnouncement(
                  siteDescription,
                  scale: brandScale.clamp(0.86, 1.0),
                  maxLines: compact ? 3 : 4,
                  compact: compact,
                ),
              ),
            ],
          ),
        );

        return SizedBox(
          width: double.infinity,
          height: compact ? panelHeight : double.infinity,
          child: ClipRect(
            child: Stack(
              fit: StackFit.expand,
              children: [
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        Color(0xFF101018),
                        Color(0xFF08080C),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  left: -180,
                  top: -180,
                  child: Container(
                    width: 560,
                    height: 560,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        colors: [
                          _themeGreen.withValues(alpha: 0.10),
                          Colors.transparent,
                        ],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  right: -140,
                  bottom: -140,
                  child: Container(
                    width: 460,
                    height: 460,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        colors: [
                          _themeBlue.withValues(alpha: 0.07),
                          Colors.transparent,
                        ],
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: compact ? 20 : 44,
                    vertical: compact ? 8 : 36,
                  ),
                  child: Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.center,
                      child: brandContent,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildBrandMark(double size) {
    return AnimatedBuilder(
      animation: _markController,
      builder: (context, _) {
        return CustomPaint(
          size: Size(size, size),
          painter: _BrandMarkPainter(animation: _markController.value),
        );
      },
    );
  }

  Widget _buildAnimatedDivider(double scale) {
    return AnimatedBuilder(
      animation: _markController,
      builder: (context, _) {
        final progress = (_markController.value * 2) % 1.0;
        return Container(
          width: 76.0 * scale,
          height: 3.0,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            color: Colors.white.withValues(alpha: 0.05),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.06),
              width: 0.8,
            ),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: Align(
              alignment: Alignment(-1.0 + progress * 2.0, 0),
              child: Container(
                width: 38.0 * scale,
                height: 3.0,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(999),
                  gradient: const LinearGradient(
                    colors: [_themeGreen, _themeBlue],
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: _themeGreen.withValues(alpha: 0.65),
                      blurRadius: 8,
                      spreadRadius: 0.5,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildSiteAnnouncement(
    String text, {
    double scale = 1.0,
    int maxLines = 4,
    bool compact = false,
  }) {
    return AnimatedBuilder(
      animation: _markController,
      builder: (context, _) {
        final phase = _markController.value;
        final pulse = 0.5 + 0.5 * math.sin(phase * 2 * math.pi * 2);
        final shimmerPos = (phase * 2) % 1.0;

        return Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16 * scale),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Colors.white.withValues(alpha: 0.055),
                Colors.white.withValues(alpha: 0.02),
              ],
            ),
            border: Border.all(
              color: _themeGreen.withValues(alpha: 0.14 + 0.10 * pulse),
              width: 1,
            ),
            boxShadow: [
              BoxShadow(
                color: _themeGreen.withValues(alpha: 0.05 + 0.04 * pulse),
                blurRadius: 18 * scale,
                spreadRadius: -4,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16 * scale),
            child: Stack(
              children: [
                Positioned.fill(
                  child: IgnorePointer(
                    child: FractionallySizedBox(
                      alignment: Alignment(-1.6 + shimmerPos * 3.2, 0),
                      widthFactor: 0.45,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              Colors.transparent,
                              Colors.white.withValues(alpha: 0.065),
                              Colors.transparent,
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: (compact ? 11 : 14) * scale,
                    vertical: (compact ? 7 : 12) * scale,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 7 * scale,
                            height: 7 * scale,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: _themeGreen,
                              boxShadow: [
                                BoxShadow(
                                  color: _themeGreen.withValues(
                                    alpha: 0.45 + 0.35 * pulse,
                                  ),
                                  blurRadius: 8 * scale,
                                  spreadRadius: 1.5 * pulse,
                                ),
                              ],
                            ),
                          ),
                          SizedBox(width: 6 * scale),
                          Icon(
                            LucideIcons.megaphone,
                            size: 13 * scale,
                            color: _themeGreen.withValues(alpha: 0.92),
                          ),
                          SizedBox(width: 5 * scale),
                          Text(
                            '站点公告',
                            style: TextStyle(
                              fontSize: (compact ? 10.5 : 11.5) * scale,
                              fontWeight: FontWeight.w600,
                              color: _themeGreen,
                              letterSpacing: 0.6,
                            ),
                          ),
                        ],
                      ),
                      SizedBox(height: (compact ? 5 : 8) * scale),
                      Text(
                        text,
                        textAlign: TextAlign.center,
                        maxLines: maxLines,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: (compact ? 11.5 : 13.0) * scale,
                          color: Colors.white.withValues(alpha: 0.74),
                          height: compact ? 1.4 : 1.55,
                          letterSpacing: 0.1,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  // ═══════════════ 登录区 ═══════════════

  Widget _buildLoginPanel(
    ThemeData theme, {
    required bool compact,
    double? minHeight,
  }) {
    final content = ConstrainedBox(
      constraints: BoxConstraints(maxWidth: compact ? 420 : 440),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!BrandConfig.hasFixedServer) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: _ServerSelector(onTap: _showServerSelector),
                ),
                const SizedBox(width: 10),
                _ManageServersButton(onTap: _showServerManagement),
              ],
            ),
            SizedBox(height: compact ? 12 : 20),
          ],
          _buildAuthCard(theme, compact: compact),
        ],
      ),
    );

    if (compact) {
      return Container(
        width: double.infinity,
        constraints: BoxConstraints(minHeight: minHeight ?? 0),
        color: _panelBg,
        padding: const EdgeInsets.fromLTRB(18, 2, 18, 14),
        alignment: Alignment.center,
        child: content,
      );
    }

    return Container(
      width: double.infinity,
      height: double.infinity,
      color: _panelBg,
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 56, vertical: 48),
          child: content,
        ),
      ),
    );
  }

  Widget _buildAuthCard(ThemeData theme, {required bool compact}) {
    return Container(
      padding: EdgeInsets.all(compact ? 18 : 32),
      decoration: BoxDecoration(
        color: _cardBg,
        borderRadius: BorderRadius.circular(compact ? 20 : 24),
        border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.45),
            blurRadius: 48,
            offset: const Offset(0, 24),
          ),
        ],
      ),
      child: ClipRect(
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 280),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder: (child, animation) {
            final slide = Tween<Offset>(
              begin: const Offset(-0.045, 0),
              end: Offset.zero,
            ).animate(animation);
            return FadeTransition(
              opacity: animation,
              child: SlideTransition(position: slide, child: child),
            );
          },
          child: switch (_loginMode) {
            _LoginMode.qr => mkwQrLoginEnabled
                ? _buildQrLoginPanel(theme, compact: compact)
                : _buildPasswordLoginPanel(theme, compact: compact),
            _LoginMode.password => _buildPasswordLoginPanel(theme, compact: compact),
            _LoginMode.forgot => _buildForgotPasswordPanel(theme, compact: compact),
            _LoginMode.register => _buildRegisterPanel(theme, compact: compact),
          },
        ),
      ),
    );
  }

  bool get _isQrExpired => (_qrError ?? '').contains('二维码已过期');

  Widget _buildQrLoginPanel(ThemeData theme, {required bool compact}) {
    final session = _qrSession;
    final showExpiredOverlay = _isQrExpired && session != null;
    final statusColor = _qrError != null && !_isQrExpired
        ? theme.colorScheme.error
        : Colors.white.withValues(alpha: 0.5);
    final qrBoxSize = compact ? 156.0 : 220.0;
    final qrPadding = compact ? 10.0 : 16.0;

    return Column(
      key: const ValueKey('qr-login'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '扫码登录',
          style: theme.textTheme.titleLarge?.copyWith(
            fontSize: compact ? 20 : 22,
            fontWeight: FontWeight.w700,
            color: Colors.white,
            letterSpacing: -0.3,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '使用手机端已登录账号扫码确认后，即可登录电脑端。',
          style: theme.textTheme.bodyMedium?.copyWith(
            fontSize: 12.5,
            color: Colors.white.withValues(alpha: 0.5),
            height: 1.45,
          ),
        ),
        SizedBox(height: compact ? 14 : 24),
        Center(
          child: Container(
            width: qrBoxSize,
            height: qrBoxSize,
            padding: EdgeInsets.all(qrPadding),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(compact ? 16 : 20),
              boxShadow: [
                BoxShadow(
                  color: _themeGreen.withValues(alpha: 0.15),
                  blurRadius: 40,
                  spreadRadius: -4,
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(compact ? 10 : 12),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (_isQrLoading)
                    const Center(child: CircularProgressIndicator())
                  else if (session == null)
                    Center(
                      child: Icon(
                        LucideIcons.qrCode,
                        size: compact ? 56 : 72,
                        color: Colors.black.withValues(alpha: 0.2),
                      ),
                    )
                  else
                    QrImageView(
                      data: session.qrPayload,
                      version: QrVersions.auto,
                      backgroundColor: Colors.white,
                      gapless: true,
                    ),
                  if (showExpiredOverlay)
                    Positioned.fill(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(compact ? 10 : 12),
                        child: BackdropFilter(
                          filter: ui.ImageFilter.blur(sigmaX: 8, sigmaY: 8),
                          child: Container(
                            color: Colors.black.withValues(alpha: 0.55),
                            alignment: Alignment.center,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 18,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.9),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.12),
                                ),
                              ),
                              child: Text(
                                '二维码过期',
                                style: theme.textTheme.titleSmall?.copyWith(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        SizedBox(height: compact ? 10 : 20),
        Center(child: _buildQrStatusContent(theme, statusColor)),
        SizedBox(height: compact ? 12 : 20),
        _buildGradientButton(
          label: session == null ? '生成二维码' : '重新生成二维码',
          icon: LucideIcons.refreshCw,
          loading: _isQrLoading,
          height: compact ? 44 : 48,
          onPressed: _isQrLoading ? null : _startQrLogin,
        ),
        SizedBox(height: compact ? 10 : 16),
        AgreementCheckbox(
          value: _agreedToAgreements,
          onChanged: (v) => setState(() => _agreedToAgreements = v),
          tosUrl: _loginConfig.tosUrl,
          privacyPolicyUrl: _loginConfig.privacyPolicyUrl,
        ),
        SizedBox(height: compact ? 10 : 16),
        _buildSecondaryButton(
          label: '使用账号密码登录',
          icon: LucideIcons.mail,
          height: compact ? 42 : 44,
          onPressed: () => _switchLoginMode(_LoginMode.password),
        ),
        const SizedBox(height: 4),
        _buildAuthLinkRow(compact: compact),
      ],
    );
  }

  String _qrStatusText() {
    if (_isQrExpired) {
      return '请打开手机端，点击概览页左上角扫码图标扫描二维码。';
    }
    if (_qrError != null) return _qrError!;
    if (_isQrLoading) return '正在连接扫码登录中转服务...';
    if (_qrSession == null) return '点击生成二维码后，用手机端扫码确认登录。';
    return '请打开手机端，点击概览页左上角扫码图标扫描二维码。';
  }

  static const String _qrRelayPluginUrl =
      'https://github.com/LimoYuan/mkw_qr_relay_server';

  Widget _buildQrStatusContent(ThemeData theme, Color statusColor) {
    final baseStyle = theme.textTheme.bodyMedium?.copyWith(
      color: statusColor,
      height: 1.45,
      fontSize: 12.5,
    );

    final statusText = Text(
      _qrStatusText(),
      textAlign: TextAlign.center,
      style: baseStyle,
    );

    if (!_qrRelayUnavailable) return statusText;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        statusText,
        const SizedBox(height: 6),
        Text.rich(
          TextSpan(
            style: baseStyle?.copyWith(fontSize: 12),
            children: [
              const TextSpan(text: '插件来自 @mkw3627-ui 部署方案，'),
              TextSpan(
                text: '点击浏览器访问',
                style: const TextStyle(
                  color: _themeGreen,
                  decoration: TextDecoration.underline,
                  decorationColor: _themeGreen,
                  fontWeight: FontWeight.w600,
                ),
                recognizer: TapGestureRecognizer()
                  ..onTap = _openQrRelayPluginPage,
              ),
            ],
          ),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }

  Future<void> _openQrRelayPluginPage() async {
    final uri = Uri.parse(_qrRelayPluginUrl);
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && mounted) {
      ToastHelper.failure('无法打开浏览器：$_qrRelayPluginUrl');
    }
  }

  Widget _buildPasswordLoginPanel(
    ThemeData theme, {
    required bool compact,
  }) {
    final captcha = CaptchaService.instance;
    return Form(
      key: _formKey,
      child: Column(
        key: const ValueKey('password-login'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '欢迎回来',
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontSize: compact ? 20 : 22,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                    letterSpacing: -0.3,
                  ),
                ),
              ),
              if (mkwQrLoginEnabled)
                TextButton.icon(
                  onPressed: () => _switchLoginMode(_LoginMode.qr),
                  icon: const Icon(LucideIcons.qrCode, size: 16),
                  label: const Text('扫码登录'),
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.white.withValues(alpha: 0.7),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '登录后继续管理你的云端文件。',
            style: theme.textTheme.bodyMedium?.copyWith(
              fontSize: 12.5,
              color: Colors.white.withValues(alpha: 0.5),
            ),
          ),
          SizedBox(height: compact ? 14 : 24),
          TextFormField(
            controller: _emailController,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.next,
            validator: StringValidator.validateEmail,
            style: const TextStyle(color: Colors.white, fontSize: 15),
            decoration: const InputDecoration(
              labelText: '邮箱',
              hintText: '请输入邮箱地址',
              prefixIcon: Icon(LucideIcons.mail, size: 18),
            ),
            onFieldSubmitted: (_) => _focusNode.requestFocus(),
          ),
          SizedBox(height: compact ? 10 : 14),
          TextFormField(
            controller: _passwordController,
            focusNode: _focusNode,
            obscureText: _obscurePassword,
            style: const TextStyle(color: Colors.white, fontSize: 15),
            validator: StringValidator.validatePassword,
            decoration: InputDecoration(
              labelText: '密码',
              hintText: '请输入密码',
              prefixIcon: const Icon(LucideIcons.lock, size: 18),
              suffixIcon: IconButton(
                icon: Icon(
                  _obscurePassword ? LucideIcons.eye : LucideIcons.eyeOff,
                  size: 18,
                ),
                onPressed: () =>
                    setState(() => _obscurePassword = !_obscurePassword),
              ),
            ),
            onFieldSubmitted: (_) => _login(),
          ),
          if (_loginConfig.loginCaptcha) ...[
            SizedBox(height: compact ? 10 : 14),
            captcha.buildCaptchaInput(context),
          ],
          SizedBox(height: compact ? 8 : 14),
          Row(
            children: [
              InkWell(
                onTap: () => setState(() => _rememberMe = !_rememberMe),
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: EdgeInsets.symmetric(vertical: compact ? 2 : 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 20,
                        height: 20,
                        child: Checkbox(
                          value: _rememberMe,
                          onChanged: (v) =>
                              setState(() => _rememberMe = v ?? false),
                        ),
                      ),
                      const SizedBox(width: 8),
                      const Text(
                        '记住我',
                        style: TextStyle(
                          color: Colors.white70,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const Spacer(),
              TextButton(
                style: compact
                    ? TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      )
                    : null,
                onPressed: () => _switchLoginMode(_LoginMode.forgot),
                child: const Text('忘记密码？'),
              ),
            ],
          ),
          SizedBox(height: compact ? 2 : 6),
          AgreementCheckbox(
            value: _agreedToAgreements,
            onChanged: (v) => setState(() => _agreedToAgreements = v),
            tosUrl: _loginConfig.tosUrl,
            privacyPolicyUrl: _loginConfig.privacyPolicyUrl,
          ),
          SizedBox(height: compact ? 14 : 20),
          _buildGradientButton(
            label: '登录',
            loading: _isLoading,
            height: compact ? 44 : 48,
            onPressed: _isLoading ? null : _login,
          ),
          SizedBox(height: compact ? 2 : 8),
          Center(
            child: TextButton(
              style: compact
                  ? TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      minimumSize: const Size(0, 32),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    )
                  : null,
              onPressed: () => _switchLoginMode(_LoginMode.register),
              child: const Text('没有账号？立即注册'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAuthLinkRow({bool compact = false}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        TextButton(
          style: compact
              ? TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                )
              : null,
          onPressed: () => _switchLoginMode(_LoginMode.forgot),
          child: const Text('忘记密码？'),
        ),
        TextButton(
          style: compact
              ? TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                )
              : null,
          onPressed: () => _switchLoginMode(_LoginMode.register),
          child: const Text('注册账号'),
        ),
      ],
    );
  }

  Widget _buildPanelBackButton(
    String title,
    String subtitle, {
    bool compact = false,
  }) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            IconButton(
              onPressed: _isLoading
                  ? null
                  : () => _switchLoginMode(_LoginMode.password),
              icon: const Icon(LucideIcons.arrowLeft, size: 18),
              style: IconButton.styleFrom(
                foregroundColor: Colors.white.withValues(alpha: 0.8),
                backgroundColor: Colors.white.withValues(alpha: 0.06),
                minimumSize: const Size(36, 36),
                padding: EdgeInsets.zero,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              tooltip: '返回登录',
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontSize: compact ? 18 : 20,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                      letterSpacing: -0.3,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontSize: 12.5,
                      color: Colors.white.withValues(alpha: 0.5),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        if (_inlineAuthError != null) ...[
          const SizedBox(height: 12),
          _buildInlineError(theme, _inlineAuthError!),
        ],
      ],
    );
  }

  Widget _buildInlineError(ThemeData theme, String message) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: theme.colorScheme.error.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: theme.colorScheme.error.withValues(alpha: 0.25),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            LucideIcons.alertCircle,
            size: 16,
            color: theme.colorScheme.error,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              parseLoginErrorMessage(message),
              style: TextStyle(
                color: theme.colorScheme.error,
                fontSize: 12.5,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildForgotPasswordPanel(
    ThemeData theme, {
    required bool compact,
  }) {
    final captcha = CaptchaService.instance;
    return Form(
      key: _forgotFormKey,
      child: Column(
        key: const ValueKey('forgot-password-inline'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildPanelBackButton(
            '找回密码',
            '输入账号邮箱后，我们会把重置链接发送到你的邮箱。',
            compact: compact,
          ),
          SizedBox(height: compact ? 16 : 24),
          TextFormField(
            controller: _forgotEmailController,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.done,
            validator: StringValidator.validateEmail,
            style: const TextStyle(color: Colors.white, fontSize: 15),
            decoration: const InputDecoration(
              labelText: '邮箱',
              hintText: '请输入邮箱地址',
              prefixIcon: Icon(LucideIcons.mail, size: 18),
            ),
            onFieldSubmitted: (_) => _sendResetEmailInline(),
          ),
          if (_loginConfig.forgetCaptcha) ...[
            SizedBox(height: compact ? 10 : 14),
            captcha.buildCaptchaInput(context),
          ],
          SizedBox(height: compact ? 16 : 20),
          _buildGradientButton(
            label: '发送重置邮件',
            loading: _isLoading,
            height: compact ? 44 : 48,
            onPressed: _isLoading ? null : _sendResetEmailInline,
          ),
          SizedBox(height: compact ? 2 : 8),
          Center(
            child: TextButton(
              style: compact
                  ? TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      minimumSize: const Size(0, 32),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    )
                  : null,
              onPressed: _isLoading
                  ? null
                  : () => _switchLoginMode(_LoginMode.password),
              child: const Text('想起来了，返回登录'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRegisterPanel(
    ThemeData theme, {
    required bool compact,
  }) {
    final captcha = CaptchaService.instance;
    return Form(
      key: _registerFormKey,
      child: Column(
        key: const ValueKey('register-inline'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildPanelBackButton(
            '注册账号',
            '创建新账号后即可在当前页面继续登录。',
            compact: compact,
          ),
          SizedBox(height: compact ? 14 : 20),
          TextFormField(
            controller: _registerEmailController,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.next,
            validator: StringValidator.validateEmail,
            style: const TextStyle(color: Colors.white, fontSize: 15),
            decoration: const InputDecoration(
              labelText: '邮箱',
              hintText: '请输入邮箱地址',
              prefixIcon: Icon(LucideIcons.mail, size: 18),
            ),
          ),
          SizedBox(height: compact ? 10 : 12),
          TextFormField(
            controller: _registerPasswordController,
            obscureText: _obscureRegisterPassword,
            style: const TextStyle(color: Colors.white, fontSize: 15),
            validator: StringValidator.validatePassword,
            decoration: InputDecoration(
              labelText: '密码',
              hintText: '请输入密码（至少6位）',
              prefixIcon: const Icon(LucideIcons.lock, size: 18),
              suffixIcon: IconButton(
                icon: Icon(
                  _obscureRegisterPassword
                      ? LucideIcons.eye
                      : LucideIcons.eyeOff,
                  size: 18,
                ),
                onPressed: () => setState(
                  () => _obscureRegisterPassword = !_obscureRegisterPassword,
                ),
              ),
            ),
          ),
          SizedBox(height: compact ? 10 : 12),
          TextFormField(
            controller: _registerConfirmPasswordController,
            obscureText: _obscureRegisterConfirmPassword,
            style: const TextStyle(color: Colors.white, fontSize: 15),
            validator: (value) {
              if (value == null || value.isEmpty) {
                return '请确认密码';
              }
              if (value != _registerPasswordController.text) {
                return '两次输入的密码不一致';
              }
              return null;
            },
            decoration: InputDecoration(
              labelText: '确认密码',
              hintText: '请再次输入密码',
              prefixIcon: const Icon(LucideIcons.lock, size: 18),
              suffixIcon: IconButton(
                icon: Icon(
                  _obscureRegisterConfirmPassword
                      ? LucideIcons.eye
                      : LucideIcons.eyeOff,
                  size: 18,
                ),
                onPressed: () => setState(
                  () => _obscureRegisterConfirmPassword =
                      !_obscureRegisterConfirmPassword,
                ),
              ),
            ),
          ),
          if (_loginConfig.regCaptcha) ...[
            SizedBox(height: compact ? 10 : 14),
            captcha.buildCaptchaInput(context),
          ],
          SizedBox(height: compact ? 10 : 16),
          AgreementCheckbox(
            value: _agreedToAgreements,
            onChanged: (v) => setState(() => _agreedToAgreements = v),
            tosUrl: _loginConfig.tosUrl,
            privacyPolicyUrl: _loginConfig.privacyPolicyUrl,
          ),
          SizedBox(height: compact ? 14 : 20),
          _buildGradientButton(
            label: '注册',
            loading: _isLoading,
            height: compact ? 44 : 48,
            onPressed: _isLoading ? null : _registerInline,
          ),
          SizedBox(height: compact ? 2 : 8),
          Center(
            child: TextButton(
              style: compact
                  ? TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      minimumSize: const Size(0, 32),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    )
                  : null,
              onPressed: _isLoading
                  ? null
                  : () => _switchLoginMode(_LoginMode.password),
              child: const Text('已有账号？返回登录'),
            ),
          ),
        ],
      ),
    );
  }

  // ═══════════════ 按钮 ═══════════════

  Widget _buildGradientButton({
    required String label,
    required VoidCallback? onPressed,
    bool loading = false,
    IconData? icon,
    double height = 48,
  }) {
    final enabled = onPressed != null && !loading;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      height: height,
      decoration: BoxDecoration(
        gradient: enabled
            ? const LinearGradient(
                colors: [_themeGreen, Color(0xFF8FB84D)],
              )
            : null,
        color: enabled ? null : Colors.white.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(12),
        boxShadow: enabled
            ? [
                BoxShadow(
                  color: _themeGreen.withValues(alpha: 0.28),
                  blurRadius: 20,
                  offset: const Offset(0, 8),
                ),
              ]
            : null,
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: enabled ? onPressed : null,
          borderRadius: BorderRadius.circular(12),
          child: Center(
            child: loading
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.black,
                    ),
                  )
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (icon != null) ...[
                        Icon(
                          icon,
                          size: 17,
                          color: enabled ? Colors.black : Colors.white38,
                        ),
                        const SizedBox(width: 8),
                      ],
                      Text(
                        label,
                        style: TextStyle(
                          color: enabled ? Colors.black : Colors.white38,
                          fontWeight: FontWeight.w600,
                          fontSize: 15,
                          letterSpacing: 0.2,
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }

  Widget _buildSecondaryButton({
    required String label,
    required VoidCallback? onPressed,
    IconData? icon,
    double height = 44,
  }) {
    final enabled = onPressed != null;
    return Container(
      height: height,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(12),
          child: Center(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Icon(
                    icon,
                    size: 16,
                    color: enabled
                        ? Colors.white.withValues(alpha: 0.8)
                        : Colors.white38,
                  ),
                  const SizedBox(width: 8),
                ],
                Text(
                  label,
                  style: TextStyle(
                    color: enabled
                        ? Colors.white.withValues(alpha: 0.85)
                        : Colors.white38,
                    fontWeight: FontWeight.w500,
                    fontSize: 14,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _sendResetEmailInline() async {
    if (!_forgotFormKey.currentState!.validate()) return;

    final captcha = CaptchaService.instance;
    if (_loginConfig.forgetCaptcha && !captcha.isWebCaptchaVerified) {
      ToastHelper.failure('请先完成人机验证');
      return;
    }

    setState(() {
      _isLoading = true;
      _inlineAuthError = null;
    });

    try {
      final captchaParams = _loginConfig.forgetCaptcha
          ? captcha.getCaptchaParams()
          : <String, String>{};

      await AuthService.instance.sendResetPasswordEmail(
        email: _forgotEmailController.text.trim(),
        captcha: captchaParams['captcha'],
        ticket: captchaParams['ticket'],
      );

      if (!mounted) return;
      ToastHelper.success('重置密码邮件已发送，请查收邮箱');
      _emailController.text = _forgotEmailController.text.trim();
      setState(() => _isLoading = false);
      await _switchLoginMode(_LoginMode.password);
    } catch (e) {
      if (!mounted) return;
      await _refreshCaptchaAfterFailure(_LoginMode.forgot);
      setState(() {
        _isLoading = false;
        _inlineAuthError = e.toString();
      });
    }
  }

  Future<void> _registerInline() async {
    if (!_agreedToAgreements) {
      setState(() => _inlineAuthError = '请先阅读并勾选同意用户协议和隐私协议');
      return;
    }
    if (!_registerFormKey.currentState!.validate()) return;

    if (_registerPasswordController.text !=
        _registerConfirmPasswordController.text) {
      setState(() => _inlineAuthError = '两次输入的密码不一致');
      return;
    }

    final captcha = CaptchaService.instance;
    if (_loginConfig.regCaptcha && !captcha.isWebCaptchaVerified) {
      ToastHelper.failure('请先完成人机验证');
      return;
    }

    setState(() {
      _isLoading = true;
      _inlineAuthError = null;
    });

    try {
      final captchaParams = _loginConfig.regCaptcha
          ? captcha.getCaptchaParams()
          : <String, String>{};

      final response = await AuthService.instance.signUp(
        email: _registerEmailController.text.trim(),
        password: _registerPasswordController.text,
        language: 'zh-CN',
        captcha: captchaParams['captcha'],
        ticket: captchaParams['ticket'],
      );

      if (!mounted) return;
      ToastHelper.success(
        response.requiresEmailActivation ? '注册成功，请查收邮箱进行验证' : '注册成功',
      );
      _emailController.text = _registerEmailController.text.trim();
      _passwordController.text = _registerPasswordController.text;
      setState(() => _isLoading = false);
      await _switchLoginMode(_LoginMode.password);
    } catch (e) {
      if (!mounted) return;
      await _refreshCaptchaAfterFailure(_LoginMode.register);
      setState(() {
        _isLoading = false;
        _inlineAuthError = e.toString();
      });
    }
  }
}

// ═══════════════ 品牌标志绘制 ═══════════════

class _BrandMarkPainter extends CustomPainter {
  final double animation;

  const _BrandMarkPainter({required this.animation});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final maxRadius = size.shortestSide / 2;
    final pulse = 0.5 + 0.5 * math.sin(animation * 2 * math.pi * 2);
    final baseRadius = maxRadius * 0.72;

    // 1. 柔和环境光晕
    canvas.drawCircle(
      center,
      maxRadius,
      Paint()
        ..shader = RadialGradient(
          colors: [
            const Color(0xFFA8C65A).withValues(alpha: 0.16 + 0.06 * pulse),
            const Color(0xFF7A7CFF).withValues(alpha: 0.08),
            Colors.transparent,
          ],
          stops: const [0.0, 0.48, 1.0],
        ).createShader(Rect.fromCircle(center: center, radius: maxRadius)),
    );

    // 2. 外层基础环
    canvas.drawCircle(
      center,
      baseRadius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1
        ..color = Colors.white.withValues(alpha: 0.09),
    );

    // 3. 外层旋转流光弧
    final outerRect = Rect.fromCircle(center: center, radius: baseRadius);
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(animation * 2 * math.pi);
    canvas.translate(-center.dx, -center.dy);
    canvas.drawArc(
      outerRect,
      -math.pi * 0.15,
      math.pi * 0.62,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round
        ..shader = const SweepGradient(
          colors: [
            Colors.transparent,
            Color(0xFFA8C65A),
            Color(0xFF7A7CFF),
            Colors.transparent,
          ],
          stops: [0.0, 0.35, 0.65, 1.0],
        ).createShader(outerRect),
    );
    canvas.restore();

    // 4. 内层虚线环
    final innerRadius = baseRadius * 0.68;
    _drawDashedCircle(
      canvas,
      center,
      innerRadius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = Colors.white.withValues(alpha: 0.10),
      dashCount: 24,
      rotation: -animation * 2 * math.pi * 0.5,
    );

    // 5. 反向内层微光弧
    final innerRect = Rect.fromCircle(center: center, radius: innerRadius);
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(-animation * 2 * math.pi * 1.2);
    canvas.translate(-center.dx, -center.dy);
    canvas.drawArc(
      innerRect,
      0,
      math.pi * 0.42,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round
        ..shader = const SweepGradient(
          colors: [
            Colors.transparent,
            Color(0xFF7A7CFF),
            Color(0xFFA8C65A),
            Colors.transparent,
          ],
        ).createShader(innerRect),
    );
    canvas.restore();

    // 6. 中心核心球体光晕
    final coreRadius = baseRadius * 0.36;
    canvas.drawCircle(
      center,
      coreRadius * 1.45,
      Paint()
        ..color = const Color(0xFFA8C65A).withValues(alpha: 0.14 + 0.06 * pulse)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14),
    );

    // 7. 中心渐变球体
    final coreRect = Rect.fromCircle(center: center, radius: coreRadius);
    canvas.drawCircle(
      center,
      coreRadius,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFFC6E078),
            Color(0xFFA8C65A),
            Color(0xFF7A7CFF),
          ],
          stops: [0.0, 0.5, 1.0],
        ).createShader(coreRect),
    );

    // 8. 球体顶部柔和高光
    canvas.save();
    canvas.clipPath(Path()..addOval(coreRect));
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(
          center.dx - coreRadius * 0.26,
          center.dy - coreRadius * 0.32,
        ),
        width: coreRadius * 0.72,
        height: coreRadius * 0.42,
      ),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.42)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );
    canvas.restore();

    // 9. 双轨道粒子与光晕
    final angle1 = animation * 2 * math.pi;
    final orbit1 = Offset(
      center.dx + math.cos(angle1) * baseRadius,
      center.dy + math.sin(angle1) * baseRadius,
    );
    canvas.drawCircle(
      orbit1,
      baseRadius * 0.10,
      Paint()
        ..color = const Color(0xFFA8C65A).withValues(alpha: 0.45)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7),
    );
    canvas.drawCircle(
      orbit1,
      baseRadius * 0.045,
      Paint()..color = Colors.white,
    );

    final angle2 = -animation * 2 * math.pi + math.pi * 0.8;
    final orbit2 = Offset(
      center.dx + math.cos(angle2) * innerRadius,
      center.dy + math.sin(angle2) * innerRadius,
    );
    canvas.drawCircle(
      orbit2,
      baseRadius * 0.075,
      Paint()
        ..color = const Color(0xFF7A7CFF).withValues(alpha: 0.5)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
    );
    canvas.drawCircle(
      orbit2,
      baseRadius * 0.035,
      Paint()..color = Colors.white.withValues(alpha: 0.92),
    );
  }

  void _drawDashedCircle(
    Canvas canvas,
    Offset center,
    double radius,
    Paint paint, {
    required int dashCount,
    double rotation = 0,
  }) {
    final step = (2 * math.pi) / dashCount;
    final dashSweep = step * 0.45;
    final rect = Rect.fromCircle(center: center, radius: radius);
    for (var i = 0; i < dashCount; i++) {
      final start = rotation + i * step;
      canvas.drawArc(rect, start, dashSweep, false, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _BrandMarkPainter oldDelegate) =>
      oldDelegate.animation != animation;
}

// ═══════════════ 窗口控件 ═══════════════

class _LoginGlassBackButton extends StatelessWidget {
  final VoidCallback onTap;

  const _LoginGlassBackButton({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return _WindowButton(
      tooltip: '返回账号切换',
      icon: LucideIcons.arrowLeft,
      onTap: onTap,
    );
  }
}

class _LoginWindowControls extends StatelessWidget {
  const _LoginWindowControls();

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.55),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.35),
                blurRadius: 14,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _WindowButton(
                tooltip: '最小化',
                icon: LucideIcons.minus,
                onTap: () => windowManager.minimize(),
              ),
              _WindowButton(
                tooltip: '最大化/还原',
                icon: LucideIcons.maximize2,
                onTap: () async {
                  if (await windowManager.isMaximized()) {
                    await windowManager.unmaximize();
                  } else {
                    await windowManager.maximize();
                  }
                },
              ),
              _WindowButton(
                tooltip: '关闭',
                icon: LucideIcons.x,
                isClose: true,
                onTap: () => windowManager.close(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WindowButton extends StatefulWidget {
  final String tooltip;
  final IconData icon;
  final VoidCallback onTap;
  final bool isClose;

  const _WindowButton({
    required this.tooltip,
    required this.icon,
    required this.onTap,
    this.isClose = false,
  });

  @override
  State<_WindowButton> createState() => _WindowButtonState();
}

class _WindowButtonState extends State<_WindowButton> {
  bool _hovering = false;

  @override
  Widget build(BuildContext context) {
    final iconColor = widget.isClose
        ? const Color(0xFFFF7A7A)
        : Colors.white.withValues(alpha: 0.85);

    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovering = true),
        onExit: (_) => setState(() => _hovering = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            curve: Curves.easeOut,
            width: 34,
            height: 34,
            margin: const EdgeInsets.symmetric(horizontal: 1),
            decoration: BoxDecoration(
              color: _hovering
                  ? Colors.white.withValues(alpha: 0.14)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: Colors.white.withValues(alpha: _hovering ? 0.24 : 0.08),
              ),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: BackdropFilter(
                filter: ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                child: Center(
                  child: Icon(widget.icon, size: 17, color: iconColor),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SiteHtmlBrand {
  final String? title;
  final String? description;

  const _SiteHtmlBrand({this.title, this.description});
}

class _ServerSelector extends StatelessWidget {
  final VoidCallback onTap;

  const _ServerSelector({required this.onTap});

  @override
  Widget build(BuildContext context) {
    final currentServer = ServerService.instance.currentServer;
    final theme = Theme.of(context);
    final displayUrl = currentServer?.baseUrl ?? '选择服务器';

    return Material(
      color: Colors.white.withValues(alpha: 0.04),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
          ),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(10),
                ),
                alignment: Alignment.center,
                child: Icon(
                  LucideIcons.server,
                  size: 17,
                  color: Colors.white.withValues(alpha: 0.6),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      currentServer?.label ?? '选择服务器',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 1),
                    Text(
                      displayUrl,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontSize: 11.5,
                        color: Colors.white.withValues(alpha: 0.45),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              Icon(
                LucideIcons.chevronDown,
                size: 16,
                color: Colors.white.withValues(alpha: 0.45),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ManageServersButton extends StatelessWidget {
  final VoidCallback onTap;

  const _ManageServersButton({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withValues(alpha: 0.04),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          width: 56,
          height: 56,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
          ),
          child: Icon(
            LucideIcons.slidersHorizontal,
            size: 18,
            color: Colors.white.withValues(alpha: 0.7),
          ),
        ),
      ),
    );
  }
}