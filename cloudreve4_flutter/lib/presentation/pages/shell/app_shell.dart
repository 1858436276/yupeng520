import 'dart:io';
import 'dart:ui'; // 新增：用于 ImageFilter 实现磨砂玻璃

import 'package:cloudreve4_flutter/presentation/providers/admin_provider.dart';
import 'package:cloudreve4_flutter/presentation/providers/auth_provider.dart';
import 'package:cloudreve4_flutter/presentation/providers/download_manager_provider.dart';
import 'package:cloudreve4_flutter/presentation/providers/file_manager_provider.dart';
import 'package:cloudreve4_flutter/presentation/providers/navigation_provider.dart';
import 'package:cloudreve4_flutter/presentation/providers/sync_provider.dart';
import 'package:cloudreve4_flutter/presentation/providers/upload_manager_provider.dart';
import 'package:cloudreve4_flutter/presentation/providers/user_setting_provider.dart';
import 'package:cloudreve4_flutter/data/models/download_task_model.dart';
import 'package:cloudreve4_flutter/data/models/file_model.dart';
import 'package:cloudreve4_flutter/presentation/widgets/file_operation_dialogs.dart';
import 'package:cloudreve4_flutter/presentation/widgets/file_menu_helper.dart' show fileMenuBottomBoundaryKey;
import 'package:cloudreve4_flutter/presentation/widgets/selection_toolbar.dart';
import 'package:cloudreve4_flutter/presentation/widgets/toast_helper.dart';
import 'package:cloudreve4_flutter/services/file_service.dart';
import 'package:cloudreve4_flutter/presentation/widgets/announcement_dialog.dart';
import 'package:cloudreve4_flutter/presentation/widgets/gesture_handler_mixin.dart';
import 'package:cloudreve4_flutter/presentation/widgets/share_clipboard_watcher.dart';
import 'package:cloudreve4_flutter/presentation/widgets/user_avatar.dart';
import 'package:cloudreve4_flutter/services/announcement_service.dart';
import 'package:cloudreve4_flutter/services/dialog_queue_service.dart';
import 'package:cloudreve4_flutter/services/app_update_service.dart';
import 'package:cloudreve4_flutter/presentation/widgets/app_update_dialog.dart';
import 'package:cloudreve4_flutter/services/floating_upload_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:provider/provider.dart';
import '../../../router/app_router.dart';
import '../files/files_page.dart';
import '../overview/overview_page.dart';
import '../sync/sync_page.dart';
import '../tasks/tasks_page.dart';
import '../store/store_page.dart';
import '../profile/profile_page.dart';
import 'package:cloudreve4_flutter/mkw_packager/generated/update_config.dart' as mkw_update;

/// 桌面端侧边栏入场动画：从左侧滑入 + 淡入
class _DesktopSidebarIntro extends StatefulWidget {
  final Widget child;
  final bool skipAnimation;
  const _DesktopSidebarIntro({required this.child, this.skipAnimation = false});

  @override
  State<_DesktopSidebarIntro> createState() => _DesktopSidebarIntroState();
}

class _DesktopSidebarIntroState extends State<_DesktopSidebarIntro> {
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    if (widget.skipAnimation) {
      _visible = true;
    } else {
      Future.delayed(const Duration(milliseconds: 40), () {
        if (mounted) setState(() => _visible = true);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedOpacity(
      opacity: _visible ? 1 : 0,
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOut,
      child: AnimatedSlide(
        offset: _visible ? Offset.zero : const Offset(-0.72, 0),
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeOutCubic,
        child: widget.child,
      ),
    );
  }
}

/// NavigationRail 图标交错入场动画：缩放弹入 + 淡入
class _RailIconIntro extends StatefulWidget {
  final Widget child;
  final int order;
  final bool skipAnimation;
  const _RailIconIntro({
    required this.child,
    required this.order,
    this.skipAnimation = false,
  });

  @override
  State<_RailIconIntro> createState() => _RailIconIntroState();
}

class _RailIconIntroState extends State<_RailIconIntro> {
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    if (widget.skipAnimation) {
      _visible = true;
    } else {
      final delay = Duration(milliseconds: 250 + widget.order * 58);
      Future.delayed(delay, () {
        if (mounted) setState(() => _visible = true);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedScale(
      scale: _visible ? 1.0 : 0.18,
      duration: const Duration(milliseconds: 560),
      curve: Curves.elasticOut,
      child: AnimatedOpacity(
        opacity: _visible ? 1 : 0,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
  }
}

class _ShellPageSlot extends StatefulWidget {
  final Widget child;
  const _ShellPageSlot({required this.child});

  @override
  State<_ShellPageSlot> createState() => _ShellPageSlotState();
}

class _ShellPageSlotState extends State<_ShellPageSlot>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}

/// Tab 切换过渡动画
class _TabSwitchTransition extends StatefulWidget {
  final int index;
  final Widget child;
  const _TabSwitchTransition({required this.index, required this.child});

  @override
  State<_TabSwitchTransition> createState() => _TabSwitchTransitionState();
}

class _TabSwitchTransitionState extends State<_TabSwitchTransition>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _fade;
  late Animation<Offset> _slide;
  int _lastIndex = 0;

  @override
  void initState() {
    super.initState();
    _lastIndex = widget.index;
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 320),
      value: 1.0,
    );
    _fade = CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic);
    _slide = Tween<Offset>(
      begin: const Offset(0.04, 0),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic));
  }

  @override
  void didUpdateWidget(covariant _TabSwitchTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.index != oldWidget.index) {
      final delta = widget.index - _lastIndex;
      _lastIndex = widget.index;
      _slide = Tween<Offset>(
        begin: Offset(delta >= 0 ? 0.04 : -0.04, 0),
        end: Offset.zero,
      ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic));
      _controller
        ..value = 0
        ..forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _fade,
      child: SlideTransition(position: _slide, child: widget.child),
    );
  }
}

/// 新增：呼吸光晕动画组件
class _GlowAnimation extends StatefulWidget {
  final Widget child;
  final Color activeColor;

  const _GlowAnimation({
    required this.child,
    required this.activeColor,
  });

  @override
  State<_GlowAnimation> createState() => _GlowAnimationState();
}

class _GlowAnimationState extends State<_GlowAnimation> with SingleTickerProviderStateMixin {
  late AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final glowValue = 0.2 + (_controller.value * 0.3); // 0.2 到 0.5
        return Container(
          decoration: BoxDecoration(
            boxShadow: [
              BoxShadow(
                color: widget.activeColor.withValues(alpha: glowValue),
                blurRadius: 20,
                spreadRadius: 2,
              ),
            ],
          ),
          child: child,
        );
      },
      child: widget.child,
    );
  }
}

class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> with GestureHandlerMixin, TickerProviderStateMixin {
  final Set<int> _visitedPageIndexes = <int>{0};
  late AnimationController _syncSpinController;
  String? _lastUserId;
  bool _cachedShowSyncTab = false;
  bool _showIntroAnimation = true;

  static bool _shouldShowSyncTab(double screenWidth) {
    if (defaultTargetPlatform != TargetPlatform.android && defaultTargetPlatform != TargetPlatform.iOS) {
      return true;
    }
    return screenWidth >= 800;
  }

  double _bottomSystemPadding(BuildContext context) {
    final media = MediaQuery.of(context);
    if (media.viewPadding.bottom > 0) return media.viewPadding.bottom;
    return media.systemGestureInsets.bottom > 0 ? 8.0 : 0.0;
  }

  double _getMobileBottomBarHeight(BuildContext context) {
    final bottomSafePadding = _bottomSystemPadding(context);
    return 64.0 + 8.0 + bottomSafePadding;
  }

  List<Widget> _pages(bool showSyncTab) => showSyncTab
      ? [const OverviewPage(), const FilesPage(), const TasksPage(), const StorePage(), const SyncPage(), const ProfilePage()]
      : [const OverviewPage(), const FilesPage(), const TasksPage(), const StorePage(), const ProfilePage()];

  @override
  void initState() {
    super.initState();
    _syncSpinController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    );
    Future.delayed(const Duration(milliseconds: 1500), () {
      if (mounted) setState(() => _showIntroAnimation = false);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _showPostLoginAnnouncement();
      _checkAppUpdate();
      _lastUserId = context.read<AuthProvider>().user?.id;
    });
  }

  @override
  void dispose() {
    _syncSpinController.dispose();
    super.dispose();
  }

  Future<void> _checkAppUpdate() async {
    if (defaultTargetPlatform != TargetPlatform.android &&
        defaultTargetPlatform != TargetPlatform.windows) {
      return;
    }
    try {
      if (!mkw_update.mkwOnlineUpdateEnabled || !mkw_update.mkwAutoUpdateEnabled) return;
      final result = await AppUpdateService.instance.check();
      final update = result.update;
      if (!mounted || update == null) return;
      if (update.updateSource == AppUpdateSource.github) {
        await DialogQueueService.instance.enqueue<void>(() async {
          if (!mounted) return;
          await AppUpdateDialog.show(
            context,
            update: update,
            currentVersion: result.currentVersion,
            currentBuild: result.currentBuild,
          );
        });
        return;
      }
      final packagePath = await AppUpdateService.instance.downloadPackage(update);
      if (!mounted) return;
      await DialogQueueService.instance.enqueue<void>(() async {
        if (!mounted) return;
        await AppUpdateDialog.show(
          context,
          update: update,
          currentVersion: result.currentVersion,
          currentBuild: result.currentBuild,
          preDownloadedPath: packagePath,
        );
      });
    } catch (_) {}
  }

  void _handleTabSelected(int index) {
    final nav = Provider.of<NavigationProvider>(context, listen: false);
    nav.setIndex(index);
    final userSetting = Provider.of<UserSettingProvider>(context, listen: false);
    if (index == 0 || index == _pages(_cachedShowSyncTab).length - 1) {
      userSetting.loadCapacity();
    }
  }

  void _checkUserChange() {
    final auth = Provider.of<AuthProvider>(context, listen: false);
    final currentUserId = auth.user?.id;
    if (_lastUserId != null && currentUserId != _lastUserId) {
      _lastUserId = currentUserId;
      Future.microtask(() {
        if (mounted) _resetProvidersOnUserChange();
      });
    } else if (_lastUserId == null && currentUserId != null) {
      _lastUserId = currentUserId;
    }
  }

  void _resetProvidersOnUserChange() {
    final fileManager = Provider.of<FileManagerProvider>(context, listen: false);
    final userSetting = Provider.of<UserSettingProvider>(context, listen: false);
    final admin = Provider.of<AdminProvider>(context, listen: false);
    final sync = Provider.of<SyncProvider>(context, listen: false);

    fileManager.clearFiles();
    userSetting.clear();
    admin.clear();
    if (sync.engineInitialized) {
      sync.resetSync();
    }
    final nav = Provider.of<NavigationProvider>(context, listen: false);
    nav.setIndex(0);
    userSetting.loadCapacity();
  }

  Future<void> _showPostLoginAnnouncement() async {
    final authProvider = context.read<AuthProvider>();
    if (!authProvider.isAuthenticated) return;
    try {
      final service = AnnouncementService.instance;
      final announcement = await service.getChangedSiteNotice();
      if (!mounted || announcement == null) return;
      await DialogQueueService.instance.enqueue<void>(() async {
        if (!mounted) return;
        await AnnouncementDialog.show(
          context,
          title: announcement.title,
          html: announcement.html,
          baseUrl: announcement.baseUrl,
        );
        await service.markDismissed(announcement);
      });
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;
    final isDesktop = screenWidth >= 1000;
    _cachedShowSyncTab = _shouldShowSyncTab(screenWidth);

    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final overlayStyle = (isDark
            ? SystemUiOverlayStyle.light
            : SystemUiOverlayStyle.dark)
        .copyWith(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: theme.colorScheme.surface,
      systemNavigationBarDividerColor: Colors.transparent,
      systemNavigationBarIconBrightness:
          isDark ? Brightness.light : Brightness.dark,
      systemNavigationBarContrastEnforced: false,
    );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlayStyle,
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, result) async {
          if (!didPop) {
            final navProvider = Provider.of<NavigationProvider>(context, listen: false);
            final fileManager = Provider.of<FileManagerProvider>(context, listen: false);

            if (navProvider.currentIndex == 1 && fileManager.currentPath != '/') {
              await fileManager.goBack();
            } else if (navProvider.currentIndex != 0 && navProvider.currentIndex != 1) {
              navProvider.setIndex(0);
            } else {
              await checkExitApp(context);
            }
          }
        },
        child: FloatingUploadBridge(
          child: ShareClipboardWatcher(
            child: Consumer2<AuthProvider, NavigationProvider>(
              builder: (context, auth, navProvider, _) {
                _checkUserChange();

                if (isDesktop) {
                  return _buildDesktopLayout(context, navProvider);
                }
                return _buildMobileLayout(context, navProvider);
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPageContent(BuildContext context, int currentIndex) {
    _visitedPageIndexes.add(currentIndex);
    final pages = _pages(_cachedShowSyncTab);

    return RepaintBoundary(
      child: _TabSwitchTransition(
        index: currentIndex,
        child: IndexedStack(
          index: currentIndex,
          children: List.generate(pages.length, (index) {
            if (!_visitedPageIndexes.contains(index)) {
              return const SizedBox.shrink();
            }
            return _ShellPageSlot(child: pages[index]);
          }),
        ),
      ),
    );
  }

  Widget _buildSyncIcon({required bool isSelected, required double size}) {
    return Consumer<SyncProvider>(
      builder: (context, sync, _) {
        final hasWorkers = sync.activeWorkerCount > 0;
        if (hasWorkers && !_syncSpinController.isAnimating) {
          _syncSpinController.repeat();
        } else if (!hasWorkers && _syncSpinController.isAnimating) {
          _syncSpinController.stop();
          _syncSpinController.value = 0;
        }

        final icon = Icon(
          LucideIcons.refreshCw,
          size: size,
          weight: isSelected ? 700 : 400,
        );

        if (hasWorkers) {
          return ListenableBuilder(
            listenable: _syncSpinController,
            builder: (context, child) {
              return Transform.rotate(
                angle: _syncSpinController.value * 2 * 3.14159265,
                child: child,
              );
            },
            child: icon,
          );
        }
        return icon;
      },
    );
  }

  Widget _buildMobileLayout(BuildContext context, NavigationProvider navProvider) {
    final mediaQuery = MediaQuery.of(context);
    final bottomBarHeight = _getMobileBottomBarHeight(context);
    final theme = Theme.of(context);

    final isKeyboardVisible = mediaQuery.viewInsets.bottom > 0;
    final extraBottomPadding = isKeyboardVisible ? 0.0 : (bottomBarHeight + 8.0);

    return Scaffold(
      extendBody: true,
      backgroundColor: theme.colorScheme.surface,
      body: MediaQuery(
        data: mediaQuery.copyWith(
          padding: mediaQuery.padding.copyWith(bottom: extraBottomPadding),
          viewPadding: mediaQuery.viewPadding.copyWith(bottom: extraBottomPadding),
        ),
        child: _buildPageContent(context, navProvider.currentIndex),
      ),
      bottomNavigationBar: _buildMobileBottomNavigation(context, navProvider),
    );
  }

  Widget _buildMobileBottomNavigation(
    BuildContext context,
    NavigationProvider navProvider,
  ) {
    final theme = Theme.of(context);
    final bottomBarHeight = _getMobileBottomBarHeight(context);
    final bottomSafePadding = _bottomSystemPadding(context);

    return Container(
      key: fileMenuBottomBoundaryKey,
      height: bottomBarHeight,
      child: Stack(
        children: [
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: bottomSafePadding + 8.0,
            child: ColoredBox(
              color: theme.colorScheme.surface,
            ),
          ),
          Positioned.fill(
            child: Consumer<FileManagerProvider>(
              builder: (context, fileManager, _) {
                final showFileSelectionActions =
                    navProvider.currentIndex == 1 && fileManager.hasSelection;

                return AnimatedSwitcher(
                  duration: const Duration(milliseconds: 420),
                  reverseDuration: const Duration(milliseconds: 360),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  layoutBuilder: (currentChild, previousChildren) {
                    return Stack(
                      alignment: Alignment.bottomCenter,
                      children: [
                        ...previousChildren,
                        ?currentChild,
                      ],
                    );
                  },
                  transitionBuilder: (child, animation) {
                    final curved = CurvedAnimation(
                      parent: animation,
                      curve: Curves.easeOutCubic,
                      reverseCurve: Curves.easeInCubic,
                    );
                    return FadeTransition(
                      opacity: curved,
                      child: SlideTransition(
                        position: Tween<Offset>(
                          begin: const Offset(0, 0.18),
                          end: Offset.zero,
                        ).animate(curved),
                        child: ScaleTransition(
                          scale: Tween<double>(begin: 0.99, end: 1).animate(curved),
                          alignment: Alignment.bottomCenter,
                          child: child,
                        ),
                      ),
                    );
                  },
                  child: showFileSelectionActions
                      ? KeyedSubtree(
                          key: const ValueKey('mobile-file-selection-actions'),
                          child: _buildMobileFileSelectionNavigationBar(
                            context,
                            fileManager,
                          ),
                        )
                      : KeyedSubtree(
                          key: const ValueKey('mobile-main-navigation'),
                          child: _buildMobileMainNavigationBar(context, navProvider),
                        ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMobileMainNavigationBar(
    BuildContext context,
    NavigationProvider navProvider,
  ) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final bottomSafePadding = _bottomSystemPadding(context);
    final screenHeight = MediaQuery.sizeOf(context).height;
    final isSmallScreen = screenHeight < 700;
    final iconSize = isSmallScreen ? 22.0 : 24.0;
    final labelSize = isSmallScreen ? 10.0 : 11.0;
    const horizontalMargin = 16.0;
    final bottomMargin = 8.0 + bottomSafePadding;
    const innerBarHeight = 64.0;

    // 边缘色散渐变色 (浅色: 极细橙->青->蓝 / 深色: 品红->青绿->电光蓝)
    final gradientColors = isDark
        ? [const Color(0xFFFF007F), const Color(0xFF00FFCC), const Color(0xFF00BFFF)]
        : [const Color(0xFFFFB347), const Color(0xFF00FFFF), const Color(0xFF007AFF)];

    final activeColor = theme.colorScheme.primary;
    final pagesLength = _pages(_cachedShowSyncTab).length;

    return Container(
      margin: EdgeInsets.only(
        left: horizontalMargin,
        right: horizontalMargin,
        bottom: bottomMargin,
      ),
      height: innerBarHeight,
      child: Stack(
        children: [
          // 1. 底层：色散渐变边框
          Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(32),
              gradient: LinearGradient(
                colors: gradientColors,
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
          ),
          // 2. 中层：液态玻璃 (磨砂背景)
          Positioned.fill(
            child: Padding(
              padding: const EdgeInsets.all(1.0), // 边框粗细
              child: ClipRRect(
                borderRadius: BorderRadius.circular(31),
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 15, sigmaY: 15),
                  child: Container(
                    color: isDark
                        ? const Color(0xFF1A1A2E).withValues(alpha: 0.4) // 偏冷蓝透明
                        : Colors.white.withValues(alpha: 0.6), // 浅色透白
                  ),
                ),
              ),
            ),
          ),
          // 3. 顶层：图标和文字
          Consumer2<UploadManagerProvider, DownloadManagerProvider>(
            builder: (context, uploadManager, downloadManager, _) {
              final activeCount = uploadManager.activeCount + downloadManager.downloadingCount;
              final badgeLabel = activeCount > 99 ? '99+' : '$activeCount';

              final selectedIndex = navProvider.currentIndex;
              final itemWidth = (MediaQuery.sizeOf(context).width - (horizontalMargin * 2) - 2) / pagesLength;

              return Stack(
                children: [
                  // 呼吸光晕胶囊 (跟手滑动)
                  AnimatedPositioned(
                    duration: const Duration(milliseconds: 300),
                    curve: Curves.easeOutCubic,
                    left: selectedIndex * itemWidth,
                    top: 8,
                    bottom: 8,
                    width: itemWidth,
                    child: _GlowAnimation(
                      activeColor: activeColor,
                      child: Container(
                        margin: const EdgeInsets.symmetric(horizontal: 16),
                        decoration: BoxDecoration(
                          color: activeColor.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(20),
                        ),
                      ),
                    ),
                  ),
                  // 导航项
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildMobileNavItem(
                        context: context, index: 0, label: '概览',
                        icon: const Icon(LucideIcons.layoutDashboard),
                        selectedIcon: const Icon(LucideIcons.layoutDashboard, weight: 700),
                        iconSize: iconSize, labelSize: labelSize,
                        onTap: () => _handleTabSelected(0),
                      ),
                      _buildMobileNavItem(
                        context: context, index: 1, label: '文件',
                        icon: const Icon(LucideIcons.folder),
                        selectedIcon: const Icon(LucideIcons.folder, weight: 700),
                        iconSize: iconSize, labelSize: labelSize,
                        onTap: () => _handleTabSelected(1),
                      ),
                      _buildMobileNavItem(
                        context: context, index: 2, label: '任务',
                        icon: Badge(
                          isLabelVisible: activeCount > 0,
                          label: Text(badgeLabel),
                          child: const Icon(LucideIcons.listChecks),
                        ),
                        selectedIcon: Badge(
                          isLabelVisible: activeCount > 0,
                          label: Text(badgeLabel),
                          child: const Icon(LucideIcons.listChecks, weight: 700),
                        ),
                        iconSize: iconSize, labelSize: labelSize,
                        onTap: () => _handleTabSelected(2),
                      ),
                      _buildMobileNavItem(
                        context: context, index: 3, label: '商店',
                        icon: const Icon(Icons.storefront_outlined),
                        selectedIcon: const Icon(Icons.storefront),
                        iconSize: iconSize, labelSize: labelSize,
                        onTap: () => _handleTabSelected(3),
                      ),
                      if (_cachedShowSyncTab)
                        _buildMobileNavItem(
                          context: context, index: 4, label: '同步',
                          icon: Consumer<SyncProvider>(
                            builder: (context, sync, _) {
                              final count = sync.activeWorkerCount;
                              return Badge(
                                isLabelVisible: count > 0,
                                label: Text(count > 99 ? '99+' : '$count'),
                                child: _buildSyncIcon(isSelected: false, size: iconSize),
                              );
                            },
                          ),
                          selectedIcon: Consumer<SyncProvider>(
                            builder: (context, sync, _) {
                              final count = sync.activeWorkerCount;
                              return Badge(
                                isLabelVisible: count > 0,
                                label: Text(count > 99 ? '99+' : '$count'),
                                child: _buildSyncIcon(isSelected: true, size: iconSize),
                              );
                            },
                          ),
                          iconSize: iconSize, labelSize: labelSize,
                          onTap: () => _handleTabSelected(4),
                        ),
                      _buildMobileNavItem(
                        context: context, index: pagesLength - 1, label: '我的',
                        icon: const Icon(LucideIcons.user),
                        selectedIcon: const Icon(LucideIcons.user, weight: 700),
                        iconSize: iconSize, labelSize: labelSize,
                        onTap: () => _handleTabSelected(pagesLength - 1),
                      ),
                    ],
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildMobileNavItem({
    required BuildContext context,
    required int index,
    required String label,
    required Widget icon,
    required Widget selectedIcon,
    required double iconSize,
    required double labelSize,
    required VoidCallback onTap,
  }) {
    final theme = Theme.of(context);
    final navProvider = Provider.of<NavigationProvider>(context);
    final isSelected = navProvider.currentIndex == index;
    final colorScheme = theme.colorScheme;
    final currentColor = isSelected ? colorScheme.primary : colorScheme.onSurfaceVariant;

    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.translucent,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // 图标弹跳动画
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 1.0, end: isSelected ? 1.2 : 1.0),
              duration: const Duration(milliseconds: 400),
              curve: Curves.elasticOut, // 弹跳效果
              builder: (context, scale, child) {
                return Transform.scale(
                  scale: scale,
                  child: child,
                );
              },
              child: IconTheme(
                data: IconThemeData(
                  size: iconSize,
                  color: currentColor,
                ),
                child: isSelected ? selectedIcon : icon,
              ),
            ),
            const SizedBox(height: 2),
            AnimatedDefaultTextStyle(
              duration: const Duration(milliseconds: 200),
              style: TextStyle(
                fontSize: labelSize,
                height: 1.1,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                color: currentColor,
              ),
              child: Text(label),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMobileFileSelectionNavigationBar(
    BuildContext context,
    FileManagerProvider fileManager,
  ) {
    final selectedFiles = _selectedMobileFiles(fileManager);
    final singleSelected = selectedFiles.length == 1 ? selectedFiles.first : null;

    return SelectionToolbar(
      selectionCount: fileManager.selectedFiles.length,
      totalCount: fileManager.files.length,
      useOldAndroidActions: true,
      onDownload: selectedFiles.isEmpty
          ? null
          : () async {
              final shouldDismiss = await _downloadMobileSelectedFiles(fileManager);
              if (shouldDismiss) _clearMobileFileSelection(fileManager);
            },
      onShare: singleSelected == null
          ? null
          : () async {
              await FileOperationDialogs.showShareDialog(
                context,
                singleSelected,
              );
              _clearMobileFileSelection(fileManager);
            },
      onDelete: () async {
        await FileOperationDialogs.showDeleteConfirmation(
          context,
          fileManager,
          List<String>.from(fileManager.selectedFiles),
        );
        _clearMobileFileSelection(fileManager);
      },
      onRename: singleSelected == null
          ? null
          : () async {
              await FileOperationDialogs.showRenameDialog(
                context,
                fileManager,
                singleSelected,
              );
              _clearMobileFileSelection(fileManager);
            },
      onMore: selectedFiles.isEmpty
          ? null
          : () => _showMobileSelectionMoreMenu(
                fileManager: fileManager,
                selectedFiles: selectedFiles,
              ),
    );
  }

  void _clearMobileFileSelection(FileManagerProvider fileManager) {
    if (!mounted) return;
    if (fileManager.hasSelection) {
      fileManager.clearSelection();
    }
  }

  List<FileModel> _selectedMobileFiles(FileManagerProvider fileManager) {
    final selectedPaths = fileManager.selectedFiles.toSet();
    return fileManager.files
        .where((file) => selectedPaths.contains(file.path))
        .toList();
  }

  Future<bool> _downloadMobileSelectedFiles(
    FileManagerProvider fileManager,
  ) async {
    final selectedFiles = _selectedMobileFiles(fileManager);
    if (selectedFiles.isEmpty) return false;

    try {
      final saveDir = await FileOperationDialogs.showDownloadLocationDialog(
        context,
      );
      if (saveDir == null) return false;
      if (!mounted) return false;

      final downloadManager =
          Provider.of<DownloadManagerProvider>(context, listen: false);

      if (selectedFiles.length == 1 && !selectedFiles.first.isFolder) {
        final file = selectedFiles.first;
        final task = await downloadManager.addDownloadTask(
          fileName: file.name,
          fileUri: file.relativePath,
          fileSize: file.size,
          savePath: '$saveDir${Platform.pathSeparator}${file.name}',
        );
        if (!mounted) return false;
        if (task == null) {
          ToastHelper.info('下载任务已存在');
        } else {
          ToastHelper.success('已添加下载任务');
        }
        return true;
      }

      final uris = selectedFiles.map((file) => file.path).toList();
      final response = await FileService().getDownloadUrls(
        uris: uris,
        download: true,
        archive: true,
        contextHint: fileManager.contextHint,
      );
      final url = _extractFirstMobileDownloadUrl(response);
      if (url == null || url.isEmpty) {
        if (mounted) ToastHelper.error('服务端没有返回下载链接');
        return false;
      }

      final archiveName = _mobileArchiveNameFor(selectedFiles);
      final archiveUri = selectedFiles.length == 1
          ? selectedFiles.first.path
          : 'archive:${DateTime.now().millisecondsSinceEpoch}:${uris.join('|')}';

      final task = await downloadManager.addDownloadTask(
        fileName: archiveName,
        fileUri: archiveUri,
        fileSize: 0,
        downloadUrl: url,
        initialStatus: DownloadStatus.archiving,
        savePath: '$saveDir${Platform.pathSeparator}$archiveName',
      );
      if (!mounted) return false;
      if (task == null) {
        ToastHelper.info('下载任务已存在');
      } else {
        ToastHelper.success('已添加下载任务');
      }
      return true;
    } catch (e) {
      if (mounted) ToastHelper.failure('添加下载任务失败: $e');
      return false;
    }
  }

  void _showMobileSelectionMoreMenu({
    required FileManagerProvider fileManager,
    required List<FileModel> selectedFiles,
  }) {
    final hasFolder = selectedFiles.any((file) => file.isFolder);
    showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.drive_file_move_outline),
              title: const Text('移动'),
              onTap: () {
                final selectedPaths = List<String>.from(fileManager.selectedFiles);
                Navigator.of(sheetContext).pop();
                FileOperationDialogs.showBatchMoveDialog(
                  context,
                  fileManager,
                  selectedPaths,
                  false,
                );
                _clearMobileFileSelection(fileManager);
              },
            ),
            ListTile(
              leading: const Icon(Icons.content_copy),
              title: const Text('复制'),
              onTap: () {
                final selectedPaths = List<String>.from(fileManager.selectedFiles);
                Navigator.of(sheetContext).pop();
                FileOperationDialogs.showBatchMoveDialog(
                  context,
                  fileManager,
                  selectedPaths,
                  true,
                );
                _clearMobileFileSelection(fileManager);
              },
            ),
            ListTile(
              leading: const Icon(Icons.archive),
              title: const Text('压缩到压缩包'),
              onTap: () {
                Navigator.of(sheetContext).pop();
                FileOperationDialogs.showCompressDialog(context, fileManager, selectedFiles);
                _clearMobileFileSelection(fileManager);
              },
            ),
            if (hasFolder)
              ListTile(
                leading: const Icon(Icons.drive_folder_upload_outlined),
                title: const Text('导出目录'),
                onTap: () async {
                  Navigator.of(sheetContext).pop();
                  final folders =
                      selectedFiles.where((file) => file.isFolder).toList();
                  await FileOperationDialogs.showExportDirectoryDialog(
                    context,
                    fileManager,
                    folders,
                  );
                  _clearMobileFileSelection(fileManager);
                },
              ),
            ListTile(
              leading: const Icon(Icons.close),
              title: const Text('取消选择'),
              onTap: () {
                Navigator.of(sheetContext).pop();
                fileManager.clearSelection();
              },
            ),
          ],
        ),
      ),
    );
  }

  String? _extractFirstMobileDownloadUrl(Map<String, dynamic> response) {
    final direct = response['url'];
    if (direct is String && direct.isNotEmpty) return direct;
    final urls = response['urls'];
    if (urls is List && urls.isNotEmpty) {
      final first = urls.first;
      if (first is String && first.isNotEmpty) return first;
      if (first is Map<String, dynamic>) {
        final value = first['url'];
        if (value is String && value.isNotEmpty) return value;
      }
      if (first is Map) {
        final value = first['url'];
        if (value is String && value.isNotEmpty) return value;
      }
    }
    return null;
  }

  String _mobileArchiveNameFor(List<FileModel> files) {
    if (files.length == 1) {
      final name = files.first.name.replaceAll(RegExp(r'[\\/:*?"<>|]+'), '_');
      return name.toLowerCase().endsWith('.zip') ? name : '$name.zip';
    }
    final now = DateTime.now();
    final stamp = [
      now.year.toString().padLeft(4, '0'),
      now.month.toString().padLeft(2, '0'),
      now.day.toString().padLeft(2, '0'),
      '_',
      now.hour.toString().padLeft(2, '0'),
      now.minute.toString().padLeft(2, '0'),
      now.second.toString().padLeft(2, '0'),
    ].join();
    return '下载文件_$stamp.zip';
  }

  Widget _buildDesktopLayout(BuildContext context, NavigationProvider navProvider) {
    final theme = Theme.of(context);
    final authProvider = context.watch<AuthProvider>();
    final user = authProvider.user;
    final displayName = user?.nickname ?? '用户';

    return Scaffold(
      backgroundColor: Colors.transparent, // 关键：让底层壁纸透出来
      body: Row(
        children: [
          // 侧栏容器包裹毛玻璃效果
          ClipRect(
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
              child: Container(
                color: theme.brightness == Brightness.dark
                    ? Colors.black.withValues(alpha: 0.3)
                    : Colors.white.withValues(alpha: 0.3),
                child: _DesktopSidebarIntro(
                  skipAnimation: !_showIntroAnimation,
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      return NavigationRail(
                        selectedIndex: navProvider.currentIndex,
                        onDestinationSelected: _handleTabSelected,
                        labelType: NavigationRailLabelType.none,
                        leading: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          child: Tooltip(
                            message: '我的',
                            preferBelow: false,
                            child: InkWell(
                              customBorder: const CircleBorder(),
                              onTap: () => navProvider.setIndex(_pages(_cachedShowSyncTab).length - 1),
                              child: Container(
                                padding: const EdgeInsets.all(2),
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: navProvider.currentIndex == _pages(_cachedShowSyncTab).length - 1
                                      ? Border.all(
                                          color: theme.colorScheme.primary,
                                          width: 2.0,
                                        )
                                      : null,
                                ),
                                child: UserAvatar(
                                  userId: user?.id ?? '',
                                  email: user?.email,
                                  displayName: displayName,
                                  radius: 20,
                                ),
                              ),
                            ),
                          ),
                        ),
                        destinations: [
                          NavigationRailDestination(
                            icon: _RailIconIntro(order: 0, skipAnimation: !_showIntroAnimation, child: const Icon(LucideIcons.layoutDashboard)),
                            selectedIcon: _RailIconIntro(order: 0, skipAnimation: !_showIntroAnimation, child: const Icon(LucideIcons.layoutDashboard, weight: 700)),
                            label: const Text('概览'),
                          ),
                          NavigationRailDestination(
                            icon: _RailIconIntro(order: 1, skipAnimation: !_showIntroAnimation, child: const Icon(LucideIcons.folder)),
                            selectedIcon: _RailIconIntro(order: 1, skipAnimation: !_showIntroAnimation, child: const Icon(LucideIcons.folder, weight: 700)),
                            label: const Text('文件'),
                          ),
                          NavigationRailDestination(
                            icon: _RailIconIntro(
                              order: 2,
                              skipAnimation: !_showIntroAnimation,
                              child: Consumer2<UploadManagerProvider, DownloadManagerProvider>(
                                builder: (context, uploadManager, downloadManager, _) {
                                  final activeCount = uploadManager.activeCount + downloadManager.downloadingCount;
                                  return Badge(
                                    isLabelVisible: activeCount > 0,
                                    label: Text(activeCount > 99 ? '99+' : '$activeCount'),
                                    child: const Icon(LucideIcons.listChecks),
                                  );
                                },
                              ),
                            ),
                            selectedIcon: _RailIconIntro(
                              order: 2,
                              skipAnimation: !_showIntroAnimation,
                              child: Consumer2<UploadManagerProvider, DownloadManagerProvider>(
                                builder: (context, uploadManager, downloadManager, _) {
                                  final activeCount = uploadManager.activeCount + downloadManager.downloadingCount;
                                  return Badge(
                                    isLabelVisible: activeCount > 0,
                                    label: Text(activeCount > 99 ? '99+' : '$activeCount'),
                                    child: const Icon(LucideIcons.listChecks, weight: 700),
                                  );
                                },
                              ),
                            ),
                            label: const Text('任务'),
                          ),
                          NavigationRailDestination(
                            icon: _RailIconIntro(order: 3, skipAnimation: !_showIntroAnimation, child: const Icon(Icons.storefront_outlined)),
                            selectedIcon: _RailIconIntro(order: 3, skipAnimation: !_showIntroAnimation, child: const Icon(Icons.storefront)),
                            label: const Text('商店'),
                          ),
                          if (_cachedShowSyncTab)
                            NavigationRailDestination(
                              icon: _RailIconIntro(
                                order: 4,
                                skipAnimation: !_showIntroAnimation,
                                child: Consumer<SyncProvider>(
                                  builder: (context, sync, _) {
                                    final count = sync.activeWorkerCount;
                                    return Badge(
                                      isLabelVisible: count > 0,
                                      label: Text(count > 99 ? '99+' : '$count'),
                                      child: _buildSyncIcon(isSelected: false, size: 24),
                                    );
                                  },
                                ),
                              ),
                              selectedIcon: _RailIconIntro(
                                order: 4,
                                skipAnimation: !_showIntroAnimation,
                                child: Consumer<SyncProvider>(
                                  builder: (context, sync, _) {
                                    final count = sync.activeWorkerCount;
                                    return Badge(
                                      isLabelVisible: count > 0,
                                      label: Text(count > 99 ? '99+' : '$count'),
                                      child: _buildSyncIcon(isSelected: true, size: 24),
                                    );
                                  },
                                ),
                              ),
                              label: const Text('同步'),
                            ),
                          NavigationRailDestination(
                            icon: _RailIconIntro(order: _cachedShowSyncTab ? 5 : 4, skipAnimation: !_showIntroAnimation, child: const Icon(LucideIcons.user)),
                            selectedIcon: _RailIconIntro(order: _cachedShowSyncTab ? 5 : 4, skipAnimation: !_showIntroAnimation, child: const Icon(LucideIcons.user, weight: 700)),
                            label: const Text('我的'),
                          ),
                        ],
                        trailing: Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            const Divider(indent: 12, endIndent: 12),
                            _buildSecondaryNavItem(
                              context,
                              icon: LucideIcons.share2,
                              label: '我的分享',
                              onTap: () => Navigator.of(context).pushNamed(RouteNames.share),
                            ),
                            _buildSecondaryNavItem(
                              context,
                              icon: LucideIcons.cloud,
                              label: 'WebDAV',
                              onTap: () => Navigator.of(context).pushNamed(RouteNames.webdav),
                            ),
                            _buildSecondaryNavItem(
                              context,
                              icon: LucideIcons.download,
                              label: '离线下载',
                              onTap: () => Navigator.of(context).pushNamed(RouteNames.remoteDownload),
                            ),
                            _buildSecondaryNavItem(
                              context,
                              icon: LucideIcons.trash2,
                              label: '回收站',
                              onTap: () => Navigator.of(context).pushNamed(RouteNames.recycleBin),
                            ),
                            const Divider(indent: 12, endIndent: 12),
                            _buildSecondaryNavItem(
                              context,
                              icon: LucideIcons.settings,
                              label: '设置',
                              onTap: () => Navigator.of(context).pushNamed(RouteNames.settings),
                            ),
                            _buildSecondaryNavItem(
                              context,
                              icon: LucideIcons.logOut,
                              label: '退出登录',
                              onTap: () => _handleLogout(context),
                            ),
                            const SizedBox(height: 12),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
          // 半透明分隔线
          Container(
            width: 1,
            color: theme.dividerColor.withValues(alpha: 0.2),
          ),
          Expanded(
            child: _buildPageContent(context, navProvider.currentIndex),
          ),
        ],
      ),
    );
  }

  Widget _buildSecondaryNavItem(
    BuildContext context, {
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
      customBorder: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
      ),
      child: Tooltip(
        message: label,
        preferBelow: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
          child: Icon(icon, size: 22, color: theme.hintColor),
        ),
      ),
    );
  }

  Future<void> _handleLogout(BuildContext context) async {
    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    final fileManager = Provider.of<FileManagerProvider>(context, listen: false);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('退出登录'),
        content: const Text('确定要退出登录吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            ),
            child: const Text('退出'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await authProvider.logout();
      fileManager.clearFiles();
      if (context.mounted) {
        Navigator.of(context).pushNamedAndRemoveUntil(RouteNames.login, (route) => false);
      }
    }
  }
}