import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui';
import 'package:cloudreve4_flutter/core/utils/app_logger.dart';
import 'package:logger/logger.dart' show Level;
import 'package:cloudreve4_flutter/presentation/widgets/desktop_title_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_single_instance/flutter_single_instance.dart';
import 'package:provider/provider.dart';
import 'package:media_kit/media_kit.dart';
import 'package:oktoast/oktoast.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:window_manager/window_manager.dart';
import 'config/app_config.dart';
import 'core/constants/storage_keys.dart';
import 'services/storage_service.dart';
import 'presentation/providers/auth_provider.dart';
import 'presentation/providers/file_manager_provider.dart';
import 'presentation/providers/navigation_provider.dart';
import 'presentation/providers/upload_manager_provider.dart';
import 'presentation/providers/download_manager_provider.dart';
import 'presentation/providers/user_setting_provider.dart';
import 'presentation/providers/admin_provider.dart';
import 'presentation/providers/quick_access_provider.dart';
import 'presentation/providers/sync_provider.dart';
import 'presentation/providers/theme_provider.dart';
import 'services/upload_service.dart';
import 'services/upload_foreground_service.dart';
import 'services/android_compat_service.dart';
import 'services/task_database.dart';
import 'data/models/upload_task_model.dart';
import 'data/models/download_task_model.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:audio_service/audio_service.dart';
import 'services/api_service.dart';
import 'services/server_service.dart';
import 'services/cache_manager_service.dart';
import 'services/avatar_cache_service.dart';
import 'services/site_brand_cache_service.dart';
import 'services/music_audio_handler.dart';
import 'services/music_player_controller.dart';
import 'core/utils/video_fullscreen.dart';
import 'services/desktop_service.dart';
import 'services/global_shortcuts_service.dart';
import 'router/app_router.dart';
import 'services/app_update_service.dart';
import 'presentation/widgets/toast_helper.dart';
import 'presentation/widgets/mini_music_player_overlay.dart';
import 'presentation/widgets/mini_video_window.dart';
import 'src/rust/frb_generated.dart' show RustSyncApi;

class _CloudreveDirectHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final client = super.createHttpClient(context);
    client.findProxy = (_) => 'DIRECT';
    return client;
  }
}

final RouteObserver<PageRoute> routeObserver = RouteObserver<PageRoute>();

/// 全局标记：当前是否处于登录页，登录页不显示自定义标题栏
final ValueNotifier<bool> isOnLoginPage = ValueNotifier(false);

Level _parseLogLevel(String level) {
  return switch (level) {
    'error' => Level.error,
    'warning' => Level.warning,
    'info' => Level.info,
    'debug' => Level.debug,
    'trace' => Level.trace,
    _ => Level.info,
  };
}

/// 迁移旧版上传/下载任务（SharedPreferences JSON -> drift SQLite）
Future<void> _migrateLegacyTasks() async {
  try {
    final prefs = await SharedPreferences.getInstance();

    // ===== 上传任务迁移 =====
    final uploadJson = prefs.getString(StorageKeys.uploadTasks);
    if (uploadJson != null && uploadJson.isNotEmpty) {
      try {
        final list = jsonDecode(uploadJson) as List<dynamic>;
        final companions = <UploadTasksCompanion>[];
        for (final item in list) {
          try {
            final task = UploadTaskModel.fromJson(
              item as Map<String, dynamic>,
            );
            if (!task.hidden) {
              companions.add(task.toCompanion());
            }
          } catch (_) {}
        }
        if (companions.isNotEmpty) {
          await TaskDatabase.instance.batchUpsertUploadTasks(companions);
          AppLogger.i('迁移 ${companions.length} 个上传任务到 drift');
        }
        await prefs.remove(StorageKeys.uploadTasks);
      } catch (e) {
        AppLogger.e('迁移上传任务失败: $e');
      }
    }

    // ===== 下载任务迁移 =====
    final downloadJson = prefs.getString(StorageKeys.downloadTasks);
    if (downloadJson != null && downloadJson.isNotEmpty) {
      try {
        final list = jsonDecode(downloadJson) as List<dynamic>;
        final companions = <DownloadTasksCompanion>[];
        for (final item in list) {
          try {
            final task = DownloadTaskModel.fromJson(
              item as Map<String, dynamic>,
            );
            if (task.status == DownloadStatus.cancelled) continue;
            companions.add(task.toCompanion());
          } catch (_) {}
        }
        if (companions.isNotEmpty) {
          await TaskDatabase.instance.batchUpsertDownloadTasks(companions);
          AppLogger.i('迁移 ${companions.length} 个下载任务到 drift');
        }
        await prefs.remove(StorageKeys.downloadTasks);
      } catch (e) {
        AppLogger.e('迁移下载任务失败: $e');
      }
    }
  } catch (e) {
    AppLogger.e('迁移旧任务数据失败: $e');
  }
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = _CloudreveDirectHttpOverrides();

  // 初始化日志
  await AppLogger.init();
  final savedLevel = await StorageService.instance.getString(
    StorageKeys.logLevel,
  );
  if (savedLevel != null) {
    final level = _parseLogLevel(savedLevel);
    AppLogger.setLevel(level);
  }
  AppLogger.i("应用启动，日志系统就绪");

  unawaited(SiteBrandCacheService.instance.migrateAllLegacy());

  UploadForegroundService.initCommunicationPort();

  // 初始化 Flutter Rust Bridge
  if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
    try {
      await RustSyncApi.init();
      AppLogger.i("RustSyncApi 初始化成功");
    } catch (e) {
      AppLogger.e("RustSyncApi 初始化失败: $e");
    }
  } else {
    AppLogger.i("移动端同步核心按需初始化，启动阶段跳过 RustSyncApi 初始化");
  }

  FlutterError.onError = (details) {
    final msg = details.exceptionAsString();
    if (msg.contains('PathAccessException') || msg.contains('errno = 32')) {
      return; // Windows 文件占用，忽略
    }
    FlutterError.presentError(details);
  };

  PlatformDispatcher.instance.onError = (error, stack) {
    if (error is PathAccessException) {
      return true;
    }
    return false;
  };

  // 桌面端初始化窗口管理和系统托盘
  if (Platform.isWindows || Platform.isLinux) {
    final singleInstance = FlutterSingleInstance();
    final addr = FlutterSingleInstance.address as InternetAddress;
    final bool isFirstInstance = await singleInstance.isFirstInstance();
    if (!isFirstInstance) {
      AppLogger.i("程序已经在运行, 尝试唤醒...");
      await singleInstance.focus({"action": "bring_to_front_showWindow"});
      exit(0);
    }

    final String processName =
        await singleInstance.getProcessName(pid) ?? "Unknown";
    final File? pidFile = await singleInstance.getPidFile(processName);
    int port = FlutterSingleInstance.port;
    if (await pidFile!.exists()) {
      try {
        final content = await pidFile.readAsString();
        final Map<String, dynamic> data = jsonDecode(content);
        port = data['port'] ?? 0;
      } catch (e) {
        AppLogger.e(
          "Get FlutterSingleInstance port has error: ${e.toString()}",
        );
      }
    }

    AppLogger.i(
      "processName: $processName \npid: $pid \npidFile: ${pidFile.path.toString()} \nSingleInstance RPC address:port: ${addr.address}:$port",
    );

    FlutterSingleInstance.onFocus = (metadata) async {
      AppLogger.i("收到唤醒信号: $metadata");
      await DesktopService.instance.showWindow();
    };

    await DesktopService.instance.initialize();

    // 新增：桌面端窗口透明与隐藏系统标题栏配置（透出壁纸的关键）
    await windowManager.waitUntilReadyToShow(
      const WindowOptions(
        backgroundColor: Colors.transparent,
        skipTaskbar: false,
        titleBarStyle: TitleBarStyle.hidden,
      ),
      () async {
        await windowManager.show();
        await windowManager.focus();
      },
    );

    GlobalShortcutsService.instance.init();
  }

  MediaKit.ensureInitialized();
  await ServerService.instance.init();
  await ApiService.instance.init();
  await CacheManagerService.instance.initialize();
  await AvatarCacheService.instance.init();
  await AndroidCompatService.initialize();

  if (Platform.isAndroid || Platform.isIOS) {
    unawaited(_initAudioService());
  }
  await UploadForegroundService.initialize();
  await _migrateLegacyTasks();

  if (Platform.isAndroid) {
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }
  if (Platform.isAndroid || Platform.isIOS) {
    await SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
    ]);
  }

  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarIconBrightness: Brightness.dark,
      systemNavigationBarDividerColor: Colors.transparent,
      systemNavigationBarContrastEnforced: false,
    ),
  );

  runApp(const CloudreveApp());
}

Future<void> _initAudioService() async {
  try {
    await AudioService.init(
      builder: () => MusicPlayerAudioHandler(MusicPlayerController.instance),
      config: const AudioServiceConfig(
        androidNotificationChannelId: 'com.qyupeng.cloudreve.music',
        androidNotificationChannelName: '音乐播放',
        androidNotificationOngoing: true,
        androidStopForegroundOnPause: true,
      ),
    );
    AppLogger.i('AudioService.init 成功，通知栏播放器已就绪');
  } catch (e) {
    AppLogger.e('AudioService.init 失败，通知栏播放器不可用: $e');
  }
}

class CloudreveApp extends StatelessWidget {
  const CloudreveApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => ThemeProvider()..init()),
        ChangeNotifierProvider(create: (_) => AuthProvider()..init()),
        ChangeNotifierProvider(create: (_) => FileManagerProvider()),
        ChangeNotifierProvider(create: (_) => NavigationProvider()),
        ChangeNotifierProvider(create: (_) => UploadService()),
        ChangeNotifierProvider(
          create: (_) => UploadManagerProvider()..initialize(),
        ),
        ChangeNotifierProvider(
          create: (_) => DownloadManagerProvider()..initialize(),
        ),
        ChangeNotifierProvider(create: (_) => UserSettingProvider()),
        ChangeNotifierProvider(create: (_) => AdminProvider()),
        ChangeNotifierProvider(create: (_) => QuickAccessProvider()..load()),
        ChangeNotifierProvider(create: (_) => SyncProvider()),
      ],
      child: const AppView(),
    );
  }
}

class AppView extends StatelessWidget {
  const AppView({super.key});

  @override
  Widget build(BuildContext context) {
    final themeProvider = context.watch<ThemeProvider>();
    final flutterThemeMode = switch (themeProvider.themeMode) {
      AppThemeMode.light => ThemeMode.light,
      AppThemeMode.dark => ThemeMode.dark,
      AppThemeMode.system => ThemeMode.system,
    };

    final lightAppBarTheme = AppBarTheme(
      systemOverlayStyle: SystemUiOverlayStyle.dark,
      backgroundColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: true,
    );
    final darkAppBarTheme = AppBarTheme(
      systemOverlayStyle: SystemUiOverlayStyle.light,
      backgroundColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: true,
    );

    return OKToast(
      child: MaterialApp(
        title: AppConfig.appName,
        debugShowCheckedModeBanner: false,
        navigatorKey: AppUpdateService.navigatorKey,
        theme: themeProvider.buildLightTheme().copyWith(
          appBarTheme: lightAppBarTheme,
        ),
        darkTheme: themeProvider.buildDarkTheme().copyWith(
          appBarTheme: darkAppBarTheme,
        ),
        themeMode: flutterThemeMode,
        onGenerateRoute: AppRouter.generateRoute,
        initialRoute: RouteNames.splash,
        navigatorObservers: [routeObserver],
        builder: (context, child) {
          if (child == null) return const SizedBox.shrink();
          Widget currentWidget = child;

          if (Platform.isWindows || Platform.isLinux) {
            // 新增：桌面端全局液态玻璃包裹，实现全局磨砂与透出壁纸
            currentWidget = ClipRRect(
              borderRadius: BorderRadius.circular(12), // 窗口圆角
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20), // 液态玻璃磨砂感
                child: Material(
                  color: themeProvider.isDark
                      ? Colors.black.withValues(alpha: 0.4) // 深色模式偏冷蓝、更透
                      : Colors.white.withValues(alpha: 0.6), // 浅色模式更透
                  child: ListenableBuilder(
                    listenable: Listenable.merge([
                      videoFullscreenNotifier,
                      isOnLoginPage,
                    ]),
                    builder: (context, child) {
                      if (videoFullscreenNotifier.value || isOnLoginPage.value) {
                        return child!;
                      }
                      return Column(
                        children: [
                          const SizedBox(
                            height: 32,
                            child: DragToMoveArea(child: DesktopTitleBar()),
                          ),
                          Expanded(child: child!),
                        ],
                      );
                    },
                    child: currentWidget,
                  ),
                ),
              ),
            );
          }

          currentWidget = FilterQualityWidget(child: currentWidget);

          final wrapped = Platform.isAndroid
              ? WithForegroundTask(child: ErrorHandler(child: currentWidget))
              : ErrorHandler(child: currentWidget);

          final currentTheme = themeProvider.isDark
              ? themeProvider.buildDarkTheme()
              : themeProvider.buildLightTheme();

          final systemNavColor = currentTheme.colorScheme.surface;
          final overlayStyle = SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            systemNavigationBarColor: systemNavColor,
            systemStatusBarContrastEnforced: false,
            systemNavigationBarContrastEnforced: false,
            statusBarIconBrightness: themeProvider.isDark
                ? Brightness.light
                : Brightness.dark,
            statusBarBrightness: themeProvider.isDark
                ? Brightness.dark
                : Brightness.light,
            systemNavigationBarIconBrightness: themeProvider.isDark
                ? Brightness.light
                : Brightness.dark,
            systemNavigationBarDividerColor: Colors.transparent,
          );

          return AnnotatedRegion<SystemUiOverlayStyle>(
            value: overlayStyle,
            child: Stack(
              fit: StackFit.expand,
              children: [
                wrapped,
                const MiniMusicPlayerOverlay(),
                const MiniVideoWindow(),
              ],
            ),
          );
        },
      ),
    );
  }
}

class FilterQualityWidget extends StatelessWidget {
  final Widget child;
  const FilterQualityWidget({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return ImageFiltered(
      imageFilter: ColorFilter.mode(Colors.transparent, BlendMode.multiply),
      child: child,
    );
  }
}

class ErrorHandler extends StatelessWidget {
  final Widget child;
  const ErrorHandler({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return Consumer<AuthProvider>(
      builder: (context, authProvider, child) {
        if (authProvider.hasRefreshTokenExpired) {
          WidgetsBinding.instance.addPostFrameCallback((_) async {
            final navigator = Navigator.of(context);
            ToastHelper.failure('登录已过期，请重新登录');
            navigator.pushNamedAndRemoveUntil(
              RouteNames.login,
              (route) => false,
            );
            authProvider.clearRefreshTokenExpired();
          });
        }
        return child!;
      },
      child: child,
    );
  }
}