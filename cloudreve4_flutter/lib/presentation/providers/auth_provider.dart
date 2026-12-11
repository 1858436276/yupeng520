import 'package:cloudreve4_flutter/presentation/widgets/toast_helper.dart';
import 'package:cloudreve4_flutter/presentation/widgets/user_avatar.dart';
import 'package:flutter/foundation.dart';
import '../../data/models/server_model.dart';
import '../../data/models/user_model.dart';
import '../../services/auth_service.dart';
import '../../services/server_service.dart';
import '../../services/storage_service.dart';
import '../../services/api_service.dart';
import '../../core/exceptions/app_exception.dart';
import '../../core/utils/app_logger.dart';
import '../../core/utils/user_friendly_error.dart';

/// 认证状态
enum AuthState { loading, authenticated, unauthenticated, error }

/// 认证Provider
class AuthProvider extends ChangeNotifier {
  AuthState _state = AuthState.unauthenticated;
  UserModel? _user;
  String? _errorMessage;
  bool _hasRefreshTokenExpired = false;

  AuthState get state => _state;
  UserModel? get user => _user;
  String? get errorMessage => _errorMessage;
  bool get isAuthenticated => _state == AuthState.authenticated;
  bool get isLoading => _state == AuthState.loading;
  bool get hasRefreshTokenExpired => _hasRefreshTokenExpired;
  bool get isAdmin {
    final name = _user?.group?.name.toLowerCase();
    return name == 'admin' || name == '管理员';
  }

  /// 当前选中的服务器
  ServerModel? get currentServer => ServerService.instance.currentServer;

  /// 获取当前用户的 token
  TokenModel? get token => _user?.token;

  /// 初始化
  Future<void> init() async {
    try {
      setState(AuthState.loading);

      await ServerService.instance.init();

      final server = ServerService.instance.currentServer;
      if (server == null) {
        setState(AuthState.unauthenticated);
        return;
      }

      await _setApiBaseUrl(server.baseUrl);
      _setupApiCallbacks();

      if (server.user != null && server.user!.token != null) {
        if (!server.user!.token!.isRefreshTokenExpired) {
          var user = server.user!;
          setUser(user);
          if (user.token!.isAccessTokenExpired) {
            try {
              final newToken = await AuthService.instance.refreshToken(
                user.token!.refreshToken,
              );
              user = user.copyWith(token: newToken);
              await ServerService.instance.updateCurrentServerLogin(user: user);
              setUser(user);
            } catch (e) {
              AppLogger.d('启动刷新 access token 失败: $e');
              await ServerService.instance.clearCurrentServerLogin();
              _user = null;
              setState(AuthState.unauthenticated);
              return;
            }
          }
          setState(AuthState.authenticated);
          return;
        } else {
          await ServerService.instance.clearCurrentServerLogin();
        }
      }

      _user = null;
      setState(AuthState.unauthenticated);
    } catch (e) {
      AppLogger.d('AuthProvider 初始化失败: $e');
      _user = null;
      setState(AuthState.unauthenticated);
    }
  }

  void _setupApiCallbacks() {
    ApiService.setAuthCallbacks(
      getToken: () async {
        return _user?.token?.accessToken;
      },
      refreshToken: () async {
        try {
          await refreshToken();
        } catch (e) {
          if (e is RefreshTokenExpiredException) {
            setRefreshTokenExpired();
          }
          rethrow;
        }
      },
      clearAuth: () async {
        await ServerService.instance.clearCurrentServerLogin();
        setRefreshTokenExpired();
      },
      onCredentialExpired: () {
        setRefreshTokenExpired();
      },
    );
  }

  Future<void> _setApiBaseUrl(String baseUrl) async {
    final storageService = StorageService.instance;
    await storageService.setCustomBaseUrl(baseUrl);
    await ApiService.instance.setBaseUrl(baseUrl);
  }

  /// 密码登录
  Future<bool> passwordLogin({
    required String email,
    required String password,
    bool rememberMe = false,
    String? captcha,
    String? ticket,
  }) async {
    try {
      setState(AuthState.loading);

      final server = ServerService.instance.currentServer;
      if (server == null) {
        _errorMessage = '请先选择服务器';
        _user = null;
        setState(AuthState.error);
        return false;
      }

      await _setApiBaseUrl(server.baseUrl);

      final response = await AuthService.instance.passwordLogin(
        email: email,
        password: password,
        captcha: captcha,
        ticket: ticket,
      );

      AppLogger.d('AuthProvider 登录成功: $response');

      await ServerService.instance.updateCurrentServerLogin(
        email: rememberMe ? email : null,
        password: rememberMe ? password : null,
        user: response.user,
        rememberMe: rememberMe,
      );

      setUser(response.user);
      setState(AuthState.authenticated);

      return true;
    } on TwoFactorRequiredException {
      setState(AuthState.unauthenticated);
      rethrow;
    } catch (e) {
      _errorMessage = UserFriendlyError.fromObject(
        e,
        action: 'login',
        fallback: '操作失败，请检查网络、服务器地址或账号信息后重试。',
      );
      _user = null;
      setState(AuthState.error);
      return false;
    }
  }

  /// 两步验证登录
  Future<bool> twoFactorLogin({
    required String otp,
    required String sessionId,
    required String email,
    required String password,
    bool rememberMe = false,
  }) async {
    try {
      setState(AuthState.loading);

      final response = await AuthService.instance.twoFactorLogin(
        otp: otp,
        sessionId: sessionId,
      );

      await ServerService.instance.updateCurrentServerLogin(
        email: rememberMe ? email : null,
        password: rememberMe ? password : null,
        user: response.user,
        rememberMe: rememberMe,
      );

      setUser(response.user);
      setState(AuthState.authenticated);
      return true;
    } catch (e) {
      _errorMessage = UserFriendlyError.fromObject(
        e,
        action: 'login',
        fallback: '操作失败，请检查网络、服务器地址或账号信息后重试。',
      );
      _user = null;
      setState(AuthState.unauthenticated);
      return false;
    }
  }

  /// 登出
  Future<void> logout() async {
    try {
      if (token?.refreshToken != null) {
        try {
          await AuthService.instance.logout();
        } catch (e) {
          AppLogger.d('登出 API 调用失败: $e');
        }
      }

      await ServerService.instance.clearCurrentServerLogin();

      _clearUserData();
      await UserAvatar.clearAllCache();
      setState(AuthState.unauthenticated);
    } catch (e) {
      _clearUserData();
      setState(AuthState.unauthenticated);
      _errorMessage = UserFriendlyError.fromObject(
        e,
        action: 'login',
        fallback: '操作失败，请检查网络、服务器地址或账号信息后重试。',
      );
    }
  }

  /// 刷新用户信息（会员组等）
  ///
  /// 关键：`AuthService.getCurrentUser()` 返回的 user 通常不带 token，
  /// 必须先保存旧 token，合并后再 setUser，否则会把 _user.token 覆盖成 null，
  /// 导致后续所有 API 请求丢失鉴权，且 ServerService 中的 token 也不再更新。
  Future<void> refreshUser() async {
    try {
      final currentToken = token; // ① 先保存旧 token
      final latest = await AuthService.instance.getCurrentUser();
      // ② 把旧 token 合并回去，保证 _user.token 不丢
      final merged = currentToken != null
          ? latest.copyWith(token: currentToken)
          : latest;
      setUser(merged);

      // ③ 同步到 ServerService（保留 token 持久化）
      final server = ServerService.instance.currentServer;
      if (server != null && currentToken != null) {
        await ServerService.instance.updateCurrentServerLogin(user: merged);
      }
    } catch (e) {
      _errorMessage = UserFriendlyError.fromObject(
        e,
        action: 'login',
        fallback: '刷新用户信息失败，请稍后重试。',
      );
      // 主动通知 UI，让设置页等订阅方知道失败了（但不改变认证状态，
      // 避免一次刷新失败就被踢回登录页）
      notifyListeners();
    }
  }

  /// 刷新 token
  Future<void> refreshToken() async {
    try {
      final currentToken = token;
      if (currentToken == null || currentToken.isRefreshTokenExpired) {
        ToastHelper.failure('已注销或Refresh token 已过期，需要重新登录');
        throw Exception('Refresh token 已过期，需要重新登录');
      }

      final newToken = await AuthService.instance
          .refreshToken(currentToken.refreshToken);

      final updatedUser = _user!.copyWith(token: newToken);

      await ServerService.instance.updateCurrentServerLogin(user: updatedUser);

      setUser(updatedUser);
    } catch (e) {
      ToastHelper.error('刷新 token 失败: $e');
      AppLogger.d('刷新 token 失败: $e');
      _user = null;
      _errorMessage = UserFriendlyError.fromObject(
        e,
        action: 'login',
        fallback: '操作失败，请检查网络、服务器地址或账号信息后重试。',
      );
      notifyListeners();
      rethrow;
    }
  }

  /// 设置用户
  void setUser(UserModel? user) {
    _user = user;
    notifyListeners();
  }

  /// 设置状态
  void setState(AuthState state) {
    _state = state;
    notifyListeners();
  }

  /// 清除错误
  void clearError() {
    _errorMessage = null;
    notifyListeners();
  }

  /// 清除用户数据
  void _clearUserData() {
    _user = null;
    _errorMessage = null;
    _hasRefreshTokenExpired = false;
    notifyListeners();
  }

  /// 处理 RefreshTokenExpiredException
  void setRefreshTokenExpired() {
    _hasRefreshTokenExpired = true;
    notifyListeners();
  }

  void clearRefreshTokenExpired() {
    _hasRefreshTokenExpired = false;
    notifyListeners();
  }

  /// 切换到当前站点下已保存的账号。
  Future<bool> switchToAccount(String accountKey) async {
    try {
      setState(AuthState.loading);

      await ServerService.instance.switchCurrentServerAccount(accountKey);
      final server = ServerService.instance.currentServer;
      if (server == null) {
        _user = null;
        setState(AuthState.unauthenticated);
        return false;
      }

      await _setApiBaseUrl(server.baseUrl);
      _setupApiCallbacks();

      final savedUser = server.user;
      if (savedUser != null &&
          savedUser.token != null &&
          !savedUser.token!.isRefreshTokenExpired) {
        setUser(savedUser);
        _hasRefreshTokenExpired = false;
        setState(AuthState.authenticated);
        return true;
      }

      _user = null;
      setState(AuthState.unauthenticated);
      return false;
    } catch (e) {
      _errorMessage = UserFriendlyError.fromObject(
        e,
        action: 'login',
        fallback: '操作失败，请检查网络、服务器地址或账号信息后重试。',
      );
      _user = null;
      setState(AuthState.error);
      return false;
    }
  }

  /// 兼容旧入口：切换服务器配置。
  Future<bool> switchToServerAccount(String label) async {
    try {
      setState(AuthState.loading);

      await ServerService.instance.selectServer(label);
      final server = ServerService.instance.currentServer;
      if (server == null) {
        _user = null;
        setState(AuthState.unauthenticated);
        return false;
      }

      await _setApiBaseUrl(server.baseUrl);
      _setupApiCallbacks();

      final savedUser = server.user;
      if (savedUser != null &&
          savedUser.token != null &&
          !savedUser.token!.isRefreshTokenExpired) {
        setUser(savedUser);
        _hasRefreshTokenExpired = false;
        setState(AuthState.authenticated);
        return true;
      }

      _user = null;
      setState(AuthState.unauthenticated);
      return false;
    } catch (e) {
      _errorMessage = UserFriendlyError.fromObject(
        e,
        action: 'login',
        fallback: '操作失败，请检查网络、服务器地址或账号信息后重试。',
      );
      _user = null;
      setState(AuthState.error);
      return false;
    }
  }

  /// 准备在当前站点添加另一个账号。
  Future<void> createAccountSlotForCurrentSite() async {
    final current = ServerService.instance.currentServer;
    if (current == null) {
      throw Exception('当前没有选中的站点');
    }

    await _setApiBaseUrl(current.baseUrl);
    _setupApiCallbacks();

    _errorMessage = null;
    _hasRefreshTokenExpired = false;
    notifyListeners();
  }

  /// 删除当前站点保存的账号。
  Future<bool> removeSavedAccount(String accountKey) async {
    try {
      final removingCurrent =
          _user != null && (_user!.id == accountKey || _user!.email == accountKey);

      await ServerService.instance.removeCurrentServerAccount(accountKey);

      if (removingCurrent) {
        _clearUserData();
        setState(AuthState.unauthenticated);
      } else {
        notifyListeners();
      }

      return removingCurrent;
    } catch (e) {
      _errorMessage = UserFriendlyError.fromObject(
        e,
        action: 'login',
        fallback: '操作失败，请检查网络、服务器地址或账号信息后重试。',
      );
      notifyListeners();
      rethrow;
    }
  }

  /// 获取上次登录的邮箱
  String? get rememberedEmail {
    final server = ServerService.instance.currentServer;
    return server?.email;
  }

  /// 获取上次登录的密码
  String? get rememberedPassword {
    final server = ServerService.instance.currentServer;
    return server?.password;
  }

  /// 是否记住密码
  bool get rememberMe {
    final server = ServerService.instance.currentServer;
    return server?.rememberMe ?? false;
  }
}