import 'dart:async';
import 'dart:math' as math;

import 'package:cloudreve4_flutter/data/models/login_config_model.dart';
import 'package:cloudreve4_flutter/presentation/widgets/agreement_checkbox.dart';
import 'package:cloudreve4_flutter/presentation/widgets/desktop_constrained.dart';
import 'package:cloudreve4_flutter/services/captcha_service.dart';
import 'package:cloudreve4_flutter/services/qr_login_service.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../config/brand_config.dart';
import '../../../core/exceptions/app_exception.dart';
import '../../../core/validators/string_validator.dart';
import '../../../core/utils/direct_http_client.dart';
import '../../../router/app_router.dart';
import '../../../services/api_service.dart';
import '../../../services/auth_service.dart';
import '../../../services/server_service.dart';
import '../../providers/auth_provider.dart';
import '../../widgets/toast_helper.dart';
import 'widgets/auth_server_sheets.dart';
import 'widgets/login_error_parser.dart';
import 'widgets/two_factor_dialog.dart';
import 'forgot_password_page.dart';
import 'register_page.dart';

enum _LoginMode { password, qr }

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage>
    with SingleTickerProviderStateMixin {
  static const Color _bg = Color(0xFF08080C);
  static const Color _panelBg = Color(0xFF0E0E14);
  static const Color _cardBg = Color(0xFF14141C);
  static const Color _themeGreen = Color(0xFFA8C65A);
  static const Color _themeBlue = Color(0xFF7A7CFF);

  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _focusNode = FocusNode();

  bool _obscurePassword = true;
  bool _rememberMe = false;
  bool _agreedToAgreements = false;
  bool _isLoading = false;

  LoginConfigModel _loginConfig = const LoginConfigModel();

  _LoginMode _loginMode = _LoginMode.password;
  QrLoginSession? _qrSession;
  Timer? _qrPollTimer;
  bool _isQrLoading = false;
  String? _qrError;
  bool _qrRelayUnavailable = false;
  String _qrStatus = '';

  String? _siteName;
  String? _siteDescription;
  int _siteBrandLoadId = 0;

  late final AnimationController _markController;

  static const double _desktopDualPanelBreakpoint = 760;
  static const double _mobileQrLoginMinWidth = 1000;

  bool get _showQrLogin {
    if (!BrandConfig.qrLoginEnabled) return false;
    final isMobilePlatform =
        defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS;
    if (!isMobilePlatform) return true;
    return MediaQuery.of(context).size.width >= _mobileQrLoginMinWidth;
  }

  bool get _showCaptcha => _loginConfig.loginCaptcha;

  @override
  void initState() {
    super.initState();
    _markController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 12),
    )..repeat();
    _loadRememberedInfo();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadLoginConfig();
      _loadSiteBrand();
    });
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _focusNode.dispose();
    _qrPollTimer?.cancel();
    _markController.dispose();
    super.dispose();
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
      }
      if (mounted) setState(() {});
    } catch (_) {}
  }

  Future<void> _loadSiteBrand() async {
    final server = ServerService.instance.currentServer;
    if (server == null) return;

    final loadId = ++_siteBrandLoadId;
    final fallbackName = server.label.trim().isEmpty
        ? '小白云盘'
        : server.label.trim();

    if (!mounted || loadId != _siteBrandLoadId) return;
    setState(() {
      _siteName = fallbackName;
      _siteDescription = null;
    });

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

    if (!mounted || loadId != _siteBrandLoadId) return;
    setState(() {
      _siteName = _cleanSiteText(siteName) ?? fallbackName;
      _siteDescription = _cleanSiteText(description);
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

  Future<_SiteHtmlBrand> _fetchSiteHtmlBrand(String baseUrl) async {
    final site = QrLoginService.cloudreveSiteBase(baseUrl);
    final dio = Dio();
    dio.httpClientAdapter = DirectHttpClientFactory.dioAdapter(
      connectionTimeout: const Duration(seconds: 8),
    );
    final response = await dio.get<String>(
      site,
      options: Options(
        responseType: ResponseType.plain,
        followRedirects: true,
        headers: {'Accept': 'text/html,application/xhtml+xml'},
        validateStatus: (status) => status != null && status < 500,
      ),
    );
    final html = response.data ?? '';
    return _SiteHtmlBrand(
      title: _extractHtmlTitle(html),
      description: _extractMetaContent(html, 'description'),
    );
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

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: _cardBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => Theme(
        data: _buildDarkTheme(),
        child: const ServerSelectorSheet(),
      ),
    );
    await _loadRememberedInfo();
    await _loadLoginConfig();
    await _loadSiteBrand();
  }

  Future<void> _showServerManagement() async {
    if (BrandConfig.hasFixedServer) return;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: _cardBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => Theme(
        data: _buildDarkTheme(),
        child: const ServerManagementSheet(),
      ),
    );
    await _loadRememberedInfo();
    await _loadLoginConfig();
    await _loadSiteBrand();
  }

  // ─── QR Login ──────────────────────────────────────────────

  Future<void> _startQrLogin() async {
    if (!_showQrLogin) return;
    if (!_agreedToAgreements) {
      ToastHelper.failure('请先阅读并勾选同意用户协议和隐私协议');
      return;
    }
    final server = ServerService.instance.currentServer;
    if (server == null) {
      ToastHelper.failure('请先选择服务器');
      return;
    }

    setState(() {
      _isQrLoading = true;
      _qrError = null;
      _qrRelayUnavailable = false;
      _qrStatus = 'pending';
    });

    _qrPollTimer?.cancel();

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
          _qrError = '当前二维码登录不可用，请检查二维码插件是否正常部署';
        });
        return;
      }

      final session = await QrLoginService.instance.createSession(
        cloudreveBaseUrl: server.baseUrl,
      );
      if (!mounted) return;

      setState(() {
        _qrSession = session;
        _isQrLoading = false;
        _qrStatus = 'pending';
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
        _qrError = _parseQrError(e.toString());
      });
    }
  }

  Future<void> _pollQrLoginResult() async {
    final session = _qrSession;
    if (session == null) return;

    try {
      final status = await QrLoginService.instance.getStatus(session);
      if (!mounted) return;

      final normalizedStatus = status.status.trim().toLowerCase();

      if (_isQrAuthorizedStatus(normalizedStatus)) {
        _qrPollTimer?.cancel();
        setState(() => _qrStatus = 'authorized');
        await _completeQrLogin();
      } else if (normalizedStatus == 'expired') {
        _qrPollTimer?.cancel();
        setState(() {
          _qrStatus = 'expired';
          _qrError = '二维码已过期，请重新获取';
        });
      }
    } catch (e) {
      // 网络错误，不立即终止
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

  Future<void> _completeQrLogin() async {
    final session = _qrSession;
    if (session == null) return;

    try {
      final payload = await QrLoginService.instance.getResult(session);
      if (!mounted) return;

      final authProvider = Provider.of<AuthProvider>(context, listen: false);

      await ServerService.instance.updateCurrentServerLogin(user: payload.user);

      authProvider.setUser(payload.user);
      authProvider.setState(AuthState.authenticated);

      ToastHelper.success('登录成功');
      await Future.delayed(const Duration(seconds: 1));
      if (mounted) Navigator.of(context).pushReplacementNamed(RouteNames.home);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _qrError = _parseQrError(e.toString());
        _qrStatus = 'expired';
      });
      ToastHelper.failure(_parseQrError(e.toString()));
    }
  }

  String _parseQrError(String error) {
    if (error.startsWith('Exception(') || error.startsWith('AppException(')) {
      final startIdx = error.indexOf('(');
      final endIdx = error.lastIndexOf(')');
      if (startIdx != -1 && endIdx != -1 && endIdx > startIdx) {
        return error.substring(startIdx + 1, endIdx).trim();
      }
    }
    return error.isEmpty ? '扫码登录失败' : error;
  }

  static const String _qrRelayPluginUrl =
      'https://github.com/LimoYuan/mkw_qr_relay_server';

  Future<void> _openQrRelayPluginPage() async {
    final uri = Uri.parse(_qrRelayPluginUrl);
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && mounted) {
      ToastHelper.failure('无法打开浏览器：$_qrRelayPluginUrl');
    }
  }

  // ─── Password Login ────────────────────────────────────────

  Future<void> _login() async {
    if (!_agreedToAgreements) {
      ToastHelper.failure('请先阅读并勾选同意用户协议和隐私协议');
      return;
    }
    if (!_formKey.currentState!.validate()) return;

    final captcha = CaptchaService.instance;

    if (_showCaptcha && !captcha.isWebCaptchaVerified) {
      ToastHelper.failure('请先完成人机验证');
      return;
    }

    final navigator = Navigator.of(context);
    final authProvider = Provider.of<AuthProvider>(context, listen: false);

    setState(() => _isLoading = true);

    try {
      final captchaParams = _showCaptcha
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
        if (mounted) navigator.pushReplacementNamed(RouteNames.home);
      } else if (mounted) {
        if (_showCaptcha) {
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
        if (_showCaptcha) {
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
      builder: (context) => TwoFactorDialog(
        sessionId: sessionId,
        email: _emailController.text.trim(),
        password: _passwordController.text,
        rememberMe: _rememberMe,
      ),
    );

    if (success != true || !mounted) return;

    _focusNode.unfocus();
    ToastHelper.success('登录成功');
    await Future.delayed(const Duration(seconds: 1));
    if (mounted) Navigator.of(context).pushReplacementNamed(RouteNames.home);
  }

  // ─── Theme ─────────────────────────────────────────────────

  ThemeData _buildDarkTheme() {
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
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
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

  // ─── Build ─────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;
    final isDesktopDual = screenWidth >= _desktopDualPanelBreakpoint;

    return Theme(
      data: _buildDarkTheme(),
      child: Scaffold(
        backgroundColor: _bg,
        body: SafeArea(
          child: isDesktopDual ? _buildDesktopLayout() : _buildMobileLayout(),
        ),
      ),
    );
  }

  // ─── Desktop Dual-Panel Layout ─────────────────────────────

  Widget _buildDesktopLayout() {
    return Row(
      children: [
        Expanded(
          flex: 11,
          child: _buildBrandPanel(),
        ),
        Expanded(
          flex: 9,
          child: Container(
            color: _panelBg,
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(48),
                child: DesktopConstrained(
                  maxContentWidth: 440,
                  child: _buildAuthCard(),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  // ─── Mobile Layout ─────────────────────────────────────────

  Widget _buildMobileLayout() {
    return Container(
      color: _panelBg,
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: DesktopConstrained(
            maxContentWidth: 440,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildBrandMark(104),
                const SizedBox(height: 20),
                _buildBrandHeader(),
                const SizedBox(height: 24),
                _buildAuthCard(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ─── Brand Panel ───────────────────────────────────────────

  Widget _buildBrandPanel() {
    return Stack(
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
        Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 48),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildBrandMark(148),
                const SizedBox(height: 28),
                _buildBrandHeader(),
              ],
            ),
          ),
        ),
      ],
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

  Widget _buildAnimatedDivider() {
    return AnimatedBuilder(
      animation: _markController,
      builder: (context, _) {
        final progress = (_markController.value * 2) % 1.0;
        return Container(
          width: 76,
          height: 3,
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
                width: 38,
                height: 3,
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

  Widget _buildBrandHeader() {
    final theme = Theme.of(context);
    final siteName = _siteName ?? '小白云盘';
    final siteDescription = _siteDescription;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Text(
            siteName,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.headlineMedium?.copyWith(
              fontSize: 34,
              fontWeight: FontWeight.w700,
              color: Colors.white,
              letterSpacing: -0.5,
              height: 1.15,
              shadows: [
                Shadow(
                  color: _themeGreen.withValues(alpha: 0.22),
                  blurRadius: 18,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        _buildAnimatedDivider(),
        if (siteDescription != null && siteDescription.isNotEmpty) ...[
          const SizedBox(height: 18),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 430),
            child: _buildSiteAnnouncement(siteDescription),
          ),
        ],
      ],
    );
  }

  Widget _buildSiteAnnouncement(String text) {
    return AnimatedBuilder(
      animation: _markController,
      builder: (context, _) {
        final phase = _markController.value;
        final pulse = 0.5 + 0.5 * math.sin(phase * 2 * math.pi * 2);
        final shimmerPos = (phase * 2) % 1.0;

        return Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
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
                blurRadius: 18,
                spreadRadius: -4,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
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
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: _themeGreen,
                              boxShadow: [
                                BoxShadow(
                                  color: _themeGreen.withValues(
                                    alpha: 0.45 + 0.35 * pulse,
                                  ),
                                  blurRadius: 8,
                                  spreadRadius: 1.5 * pulse,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 6),
                          Icon(
                            LucideIcons.megaphone,
                            size: 13,
                            color: _themeGreen.withValues(alpha: 0.92),
                          ),
                          const SizedBox(width: 5),
                          const Text(
                            '站点公告',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: _themeGreen,
                              letterSpacing: 0.6,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        text,
                        textAlign: TextAlign.center,
                        maxLines: 4,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          color: Colors.white.withValues(alpha: 0.74),
                          height: 1.55,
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

  // ─── Auth Card ─────────────────────────────────────────────

  Widget _buildAuthCard() {
    return Container(
      padding: const EdgeInsets.all(28),
      decoration: BoxDecoration(
        color: _cardBg,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.45),
            blurRadius: 48,
            offset: const Offset(0, 24),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!BrandConfig.hasFixedServer) ...[
            _ServerSelector(
              onTap: _showServerSelector,
              onManage: _showServerManagement,
            ),
            const SizedBox(height: 20),
          ],
          if (_showQrLogin) ...[
            _buildLoginModeToggle(),
            const SizedBox(height: 20),
          ],
          if (!_showQrLogin || _loginMode == _LoginMode.password)
            _buildPasswordPanel()
          else
            _buildQrLoginPanel(),
          const SizedBox(height: 16),
          AgreementCheckbox(
            value: _agreedToAgreements,
            onChanged: (v) => setState(() => _agreedToAgreements = v),
            tosUrl: _loginConfig.tosUrl,
            privacyPolicyUrl: _loginConfig.privacyPolicyUrl,
          ),
        ],
      ),
    );
  }

  // ─── Login Mode Toggle ─────────────────────────────────────

  Widget _buildLoginModeToggle() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
      ),
      child: Row(
        children: [
          Expanded(
            child: _buildModeTab(
              label: '密码登录',
              icon: LucideIcons.lock,
              selected: _loginMode == _LoginMode.password,
              onTap: () {
                _qrPollTimer?.cancel();
                setState(() => _loginMode = _LoginMode.password);
              },
            ),
          ),
          Expanded(
            child: _buildModeTab(
              label: '扫码登录',
              icon: LucideIcons.qrCode,
              selected: _loginMode == _LoginMode.qr,
              onTap: () {
                setState(() => _loginMode = _LoginMode.qr);
                if (_qrSession == null) {
                  _startQrLogin();
                }
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildModeTab({
    required String label,
    required IconData icon,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeInOut,
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: selected ? _themeGreen : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 15,
              color: selected
                  ? Colors.black
                  : Colors.white.withValues(alpha: 0.55),
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
                color: selected
                    ? Colors.black
                    : Colors.white.withValues(alpha: 0.55),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ─── Password Login Panel ──────────────────────────────────

  Widget _buildPasswordPanel() {
    final captcha = CaptchaService.instance;

    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            '欢迎回来',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: Colors.white,
              letterSpacing: -0.3,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '登录后继续管理你的云端文件。',
            style: TextStyle(
              fontSize: 13,
              color: Colors.white.withValues(alpha: 0.5),
            ),
          ),
          const SizedBox(height: 24),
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
          const SizedBox(height: 14),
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
                onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
              ),
            ),
            onFieldSubmitted: (_) => _login(),
          ),
          if (_showCaptcha) ...[
            const SizedBox(height: 14),
            captcha.buildCaptchaInput(context),
          ],
          const SizedBox(height: 14),
          Row(
            children: [
              InkWell(
                onTap: () => setState(() => _rememberMe = !_rememberMe),
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 20,
                        height: 20,
                        child: Checkbox(
                          value: _rememberMe,
                          onChanged: (v) => setState(() => _rememberMe = v ?? false),
                        ),
                      ),
                      const SizedBox(width: 8),
                      const Text(
                        '记住我',
                        style: TextStyle(color: Colors.white70, fontSize: 13),
                      ),
                    ],
                  ),
                ),
              ),
              const Spacer(),
              TextButton(
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (context) =>
                          ForgotPasswordPage(loginConfig: _loginConfig),
                    ),
                  );
                },
                child: const Text('忘记密码？'),
              ),
            ],
          ),
          const SizedBox(height: 6),
          _buildGradientButton(
            label: '登录',
            loading: _isLoading,
            onPressed: _isLoading ? null : _login,
          ),
          const SizedBox(height: 8),
          Center(
            child: TextButton(
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (context) =>
                        RegisterPage(loginConfig: _loginConfig),
                  ),
                );
              },
              child: const Text('没有账号？立即注册'),
            ),
          ),
        ],
      ),
    );
  }

  // ─── QR Login Panel ────────────────────────────────────────

  Widget _buildQrLoginPanel() {
    final theme = Theme.of(context);

    if (_isQrLoading) {
      return const SizedBox(
        height: 300,
        child: Center(child: CircularProgressIndicator()),
      );
    }

    if (_qrError != null && _qrSession == null) {
      return SizedBox(
        height: 300,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: theme.colorScheme.error.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  LucideIcons.wifiOff,
                  size: 24,
                  color: theme.colorScheme.error,
                ),
              ),
              const SizedBox(height: 16),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Text(
                  _qrError!,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.error,
                    fontSize: 13,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
              if (_qrRelayUnavailable) ...[
                const SizedBox(height: 10),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Text.rich(
                    TextSpan(
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: Colors.white.withValues(alpha: 0.5),
                        height: 1.4,
                      ),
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
                ),
              ],
              const SizedBox(height: 20),
              _buildGradientButton(
                label: '重试',
                icon: LucideIcons.refreshCw,
                onPressed: _startQrLogin,
              ),
            ],
          ),
        ),
      );
    }

    if (_qrSession == null) {
      return SizedBox(
        height: 300,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.05),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  LucideIcons.qrCode,
                  size: 26,
                  color: Colors.white.withValues(alpha: 0.6),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                '点击获取二维码',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: Colors.white.withValues(alpha: 0.55),
                  fontSize: 13,
                ),
              ),
              const SizedBox(height: 20),
              _buildGradientButton(
                label: '获取二维码',
                onPressed: _startQrLogin,
              ),
            ],
          ),
        ),
      );
    }

    final isExpired = _qrStatus == 'expired';
    final isAuthorized = _qrStatus == 'authorized';

    return Column(
      children: [
        Stack(
          alignment: Alignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(
                    color: _themeGreen.withValues(alpha: 0.15),
                    blurRadius: 40,
                    spreadRadius: -4,
                  ),
                ],
              ),
              child: QrImageView(
                data: _qrSession!.qrPayload,
                version: QrVersions.auto,
                size: 200,
                backgroundColor: Colors.white,
              ),
            ),
            if (isExpired)
              Container(
                width: 228,
                height: 228,
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.65),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: const Column(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      LucideIcons.refreshCw,
                      size: 30,
                      color: Colors.white,
                    ),
                    SizedBox(height: 8),
                    Text(
                      '二维码已过期',
                      style: TextStyle(color: Colors.white, fontSize: 13),
                    ),
                  ],
                ),
              ),
            if (isAuthorized)
              Container(
                width: 228,
                height: 228,
                decoration: BoxDecoration(
                  color: _themeGreen.withValues(alpha: 0.95),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: const Column(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      LucideIcons.check,
                      size: 36,
                      color: Colors.black,
                    ),
                    SizedBox(height: 8),
                    Text(
                      '扫码成功',
                      style: TextStyle(
                        color: Colors.black,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
        const SizedBox(height: 16),
        Text(
          isExpired
              ? '二维码已过期'
              : isAuthorized
              ? '正在登录...'
              : '请使用手机 App 扫描二维码登录',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: isExpired
                ? theme.colorScheme.error
                : isAuthorized
                ? _themeGreen
                : Colors.white.withValues(alpha: 0.55),
            fontSize: 13,
          ),
        ),
        if (isExpired) ...[
          const SizedBox(height: 16),
          _buildSecondaryButton(
            label: '刷新二维码',
            icon: LucideIcons.refreshCw,
            onPressed: _startQrLogin,
          ),
        ],
      ],
    );
  }

  // ─── Buttons ───────────────────────────────────────────────

  Widget _buildGradientButton({
    required String label,
    required VoidCallback? onPressed,
    bool loading = false,
    IconData? icon,
  }) {
    final enabled = onPressed != null && !loading;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      height: 48,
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
  }) {
    final enabled = onPressed != null;
    return Container(
      height: 44,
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
}

// ═══════════════ Brand Mark Painter ═══════════════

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

// ═══════════════ Helpers ═══════════════

class _SiteHtmlBrand {
  final String? title;
  final String? description;

  const _SiteHtmlBrand({this.title, this.description});
}

class _ServerSelector extends StatelessWidget {
  final VoidCallback onTap;
  final VoidCallback onManage;

  const _ServerSelector({required this.onTap, required this.onManage});

  @override
  Widget build(BuildContext context) {
    final currentServer = ServerService.instance.currentServer;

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
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (currentServer != null) ...[
                      const SizedBox(height: 1),
                      Text(
                        currentServer.baseUrl,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: Colors.white.withValues(alpha: 0.45),
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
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