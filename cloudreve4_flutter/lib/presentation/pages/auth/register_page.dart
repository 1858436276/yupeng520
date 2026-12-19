import 'dart:math' as math;

import 'package:cloudreve4_flutter/data/models/login_config_model.dart';
import 'package:cloudreve4_flutter/presentation/widgets/agreement_checkbox.dart';
import 'package:cloudreve4_flutter/presentation/widgets/desktop_constrained.dart';
import 'package:cloudreve4_flutter/services/captcha_service.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons/lucide_icons.dart';

import '../../../core/validators/string_validator.dart';
import '../../../services/auth_service.dart';
import '../../../services/server_service.dart';
import '../../widgets/toast_helper.dart';

class RegisterPage extends StatefulWidget {
  final LoginConfigModel loginConfig;

  const RegisterPage({super.key, this.loginConfig = const LoginConfigModel()});

  @override
  State<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends State<RegisterPage>
    with SingleTickerProviderStateMixin {
  static const Color _bg = Color(0xFF08080C);
  static const Color _panelBg = Color(0xFF0E0E14);
  static const Color _cardBg = Color(0xFF14141C);
  static const Color _themeGreen = Color(0xFFA8C65A);
  static const Color _themeBlue = Color(0xFF7A7CFF);

  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  bool _obscurePassword = true;
  bool _obscureConfirmPassword = true;
  bool _agreedToAgreements = false;
  bool _isLoading = false;
  String? _errorMessage;

  late final AnimationController _markController;

  @override
  void initState() {
    super.initState();
    _markController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 12),
    )..repeat();
    if (widget.loginConfig.regCaptcha) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final server = ServerService.instance.currentServer;
        if (server != null) {
          CaptchaService.instance.loadCaptcha(server.baseUrl).then((_) {
            if (mounted) setState(() {});
          });
        }
      });
    }
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    _markController.dispose();
    super.dispose();
  }

  Future<void> _register() async {
    if (!_agreedToAgreements) {
      setState(() => _errorMessage = '请先阅读并勾选同意用户协议和隐私协议');
      return;
    }
    if (!_formKey.currentState!.validate()) return;

    if (_passwordController.text != _confirmPasswordController.text) {
      setState(() => _errorMessage = '两次输入的密码不一致');
      return;
    }

    final captcha = CaptchaService.instance;
    if (widget.loginConfig.regCaptcha && !captcha.isWebCaptchaVerified) {
      ToastHelper.failure('请先完成人机验证');
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final captchaParams = widget.loginConfig.regCaptcha
          ? captcha.getCaptchaParams()
          : <String, String>{};

      final response = await AuthService.instance.signUp(
        email: _emailController.text.trim(),
        password: _passwordController.text,
        language: 'zh-CN',
        captcha: captchaParams['captcha'],
        ticket: captchaParams['ticket'],
      );

      if (mounted) {
        ToastHelper.success(
          response.requiresEmailActivation ? '注册成功，请查收邮箱进行验证' : '注册成功',
        );
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (mounted) {
        if (widget.loginConfig.regCaptcha) {
          await captcha.refreshCaptcha();
          setState(() {});
        }
        setState(() => _errorMessage = e.toString());
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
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
          vertical: compact ? 12 : 16,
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
    );
  }

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 760;
    final theme = _buildDarkTheme(compact: compact);

    return Theme(
      data: theme,
      child: Scaffold(
        backgroundColor: _bg,
        body: SafeArea(
          child: Container(
            color: _panelBg,
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
                child: DesktopConstrained(
                  maxContentWidth: 440,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildBrandMark(74),
                      const SizedBox(height: 8),
                      _buildBrandHeader(theme),
                      const SizedBox(height: 12),
                      _buildRegisterCard(theme, compact: compact),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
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

  Widget _buildBrandHeader(ThemeData theme) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '注册账号',
          textAlign: TextAlign.center,
          style: theme.textTheme.headlineMedium?.copyWith(
            fontSize: 26,
            fontWeight: FontWeight.w700,
            color: Colors.white,
            letterSpacing: -0.5,
            height: 1.15,
            shadows: [
              Shadow(
                color: _themeGreen.withValues(alpha: 0.22),
                blurRadius: 12,
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        AnimatedBuilder(
          animation: _markController,
          builder: (context, _) {
            final progress = (_markController.value * 2) % 1.0;
            return Container(
              width: 64,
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
                    width: 32,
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
        ),
      ],
    );
  }

  Widget _buildRegisterCard(ThemeData theme, {required bool compact}) {
    final captcha = CaptchaService.instance;
    return Container(
      padding: EdgeInsets.all(compact ? 16 : 24),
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
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 返回 + 说明
            Row(
              children: [
                IconButton(
                  onPressed: _isLoading
                      ? null
                      : () => Navigator.of(context).pop(),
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
                        '创建新账号',
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontSize: compact ? 18 : 20,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                          letterSpacing: -0.3,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '注册完成后即可继续登录你的云盘。',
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
            if (_errorMessage != null) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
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
                        _errorMessage!,
                        style: TextStyle(
                          color: theme.colorScheme.error,
                          fontSize: 12.5,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            SizedBox(height: compact ? 14 : 20),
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
            ),
            SizedBox(height: compact ? 10 : 14),
            TextFormField(
              controller: _passwordController,
              obscureText: _obscurePassword,
              textInputAction: TextInputAction.next,
              style: const TextStyle(color: Colors.white, fontSize: 15),
              validator: StringValidator.validatePassword,
              decoration: InputDecoration(
                labelText: '密码',
                hintText: '请输入密码（至少6位）',
                prefixIcon: const Icon(LucideIcons.lock, size: 18),
                suffixIcon: IconButton(
                  icon: Icon(
                    _obscurePassword ? LucideIcons.eye : LucideIcons.eyeOff,
                    size: 18,
                  ),
                  onPressed: () => setState(
                    () => _obscurePassword = !_obscurePassword,
                  ),
                ),
              ),
            ),
            SizedBox(height: compact ? 10 : 14),
            TextFormField(
              controller: _confirmPasswordController,
              obscureText: _obscureConfirmPassword,
              textInputAction: TextInputAction.done,
              style: const TextStyle(color: Colors.white, fontSize: 15),
              validator: (value) {
                if (value == null || value.isEmpty) return '请确认密码';
                if (value != _passwordController.text) return '两次输入的密码不一致';
                return null;
              },
              decoration: InputDecoration(
                labelText: '确认密码',
                hintText: '请再次输入密码',
                prefixIcon: const Icon(LucideIcons.lock, size: 18),
                suffixIcon: IconButton(
                  icon: Icon(
                    _obscureConfirmPassword
                        ? LucideIcons.eye
                        : LucideIcons.eyeOff,
                    size: 18,
                  ),
                  onPressed: () => setState(
                    () => _obscureConfirmPassword = !_obscureConfirmPassword,
                  ),
                ),
              ),
            ),
            if (widget.loginConfig.regCaptcha) ...[
              SizedBox(height: compact ? 10 : 14),
              captcha.buildCaptchaInput(context),
            ],
            SizedBox(height: compact ? 10 : 14),
            AgreementCheckbox(
              value: _agreedToAgreements,
              onChanged: (v) => setState(() => _agreedToAgreements = v),
              tosUrl: widget.loginConfig.tosUrl,
              privacyPolicyUrl: widget.loginConfig.privacyPolicyUrl,
            ),
            SizedBox(height: compact ? 14 : 20),
            _buildGradientButton(
              label: '注册',
              loading: _isLoading,
              height: compact ? 44 : 48,
              onPressed: _isLoading ? null : _register,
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
                onPressed:
                    _isLoading ? null : () => Navigator.of(context).pop(),
                child: const Text('已有账号？去登录'),
              ),
            ),
          ],
        ),
      ),
    );
  }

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

    canvas.drawCircle(
      center,
      baseRadius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1
        ..color = Colors.white.withValues(alpha: 0.09),
    );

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

    final coreRadius = baseRadius * 0.36;
    canvas.drawCircle(
      center,
      coreRadius * 1.45,
      Paint()
        ..color = const Color(0xFFA8C65A).withValues(alpha: 0.14 + 0.06 * pulse)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14),
    );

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