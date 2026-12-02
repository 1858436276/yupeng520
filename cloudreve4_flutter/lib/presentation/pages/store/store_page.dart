import 'package:cloudreve4_flutter/presentation/providers/auth_provider.dart';
import 'package:cloudreve4_flutter/presentation/providers/user_setting_provider.dart';
import 'package:cloudreve4_flutter/presentation/widgets/toast_helper.dart';
import 'package:cloudreve4_flutter/services/store_service.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

class StorePage extends StatefulWidget {
  const StorePage({super.key});

  @override
  State<StorePage> createState() => _StorePageState();
}

class _StorePageState extends State<StorePage> with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  StoreConfig? _config;
  bool _isLoading = true;
  bool _isBuying = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _loadStore();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _loadStore() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final config = await StoreService.instance.getStoreConfig();
      if (!mounted) return;
      final settingsProvider = context.read<UserSettingProvider>();
      if (settingsProvider.settings == null) {
        await settingsProvider.loadSettings();
      }
      setState(() {
        _config = config;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final config = _config;

    return Scaffold(
      backgroundColor: theme.colorScheme.surface,
      appBar: AppBar(
        title: const Text('商店', style: TextStyle(fontWeight: FontWeight.w600)),
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: '刷新',
            onPressed: _loadStore,
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Column(
        children: [
          // 胶囊式 TabBar 容器
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Container(
              height: 44,
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(22),
              ),
              child: TabBar(
                controller: _tabController,
                dividerColor: Colors.transparent,
                indicatorSize: TabBarIndicatorSize.tab,
                indicator: BoxDecoration(
                  color: theme.colorScheme.surface,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(
                    color: theme.colorScheme.outlineVariant.withValues(alpha: 0.4),
                    width: 1,
                  ),
                ),
                labelPadding: const EdgeInsets.symmetric(horizontal: 8),
                splashBorderRadius: BorderRadius.circular(22),
                labelColor: theme.colorScheme.primary,
                unselectedLabelColor: theme.colorScheme.onSurfaceVariant,
                labelStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                unselectedLabelStyle: const TextStyle(fontWeight: FontWeight.w500, fontSize: 13),
                tabs: const [
                  Tab(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(LucideIcons.hardDrive, size: 16),
                        SizedBox(width: 6),
                        Text('存储扩容'),
                      ],
                    ),
                  ),
                  Tab(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(LucideIcons.crown, size: 16),
                        SizedBox(width: 6),
                        Text('会员组'),
                      ],
                    ),
                  ),
                  Tab(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(LucideIcons.moreHorizontal, size: 16),
                        SizedBox(width: 6),
                        Text('更多'),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 180),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              child: _isLoading
                  ? const Center(
                      key: ValueKey('store_loading'),
                      child: CircularProgressIndicator(),
                    )
                  : _error != null
                      ? _buildError()
                      : config == null
                          ? const Center(child: Text('商店配置为空'))
                          : TabBarView(
                              key: const ValueKey('store_content'),
                              controller: _tabController,
                              children: [
                                _buildStorageProducts(config),
                                _buildGroupProducts(config),
                                _buildMore(config),
                              ],
                            ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildError() {
    final theme = Theme.of(context);
    return RefreshIndicator(
      onRefresh: _loadStore,
      child: ListView(
        cacheExtent: 600,
        padding: EdgeInsets.only(
          left: 24,
          right: 24,
          top: 120,
          bottom: MediaQuery.paddingOf(context).bottom + 24,
        ),
        children: [
          Icon(
            Icons.error_outline,
            color: theme.colorScheme.error,
            size: 56,
          ),
          const SizedBox(height: 16),
          Text(
            _error!,
            textAlign: TextAlign.center,
            style: TextStyle(color: theme.hintColor),
          ),
          const SizedBox(height: 16),
          Center(
            child: FilledButton.icon(
              onPressed: _loadStore,
              style: FilledButton.styleFrom(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              ),
              icon: const Icon(Icons.refresh),
              label: const Text('重试'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStorageProducts(StoreConfig config) {
    final theme = Theme.of(context);
    final products = config.storageProducts;

    return RefreshIndicator(
      onRefresh: _loadStore,
      child: ListView(
        cacheExtent: 800,
        padding: EdgeInsets.only(
          left: 16,
          right: 16,
          top: 8,
          bottom: MediaQuery.paddingOf(context).bottom + 24,
        ),
        children: [
          _buildStoreHeader(config),
          const SizedBox(height: 20),
          Text(
            '商品',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
              color: theme.colorScheme.onSurface,
            ),
          ),
          const SizedBox(height: 12),
          if (products.isEmpty)
            _EmptyStoreCard(onRefresh: _loadStore)
          else
            ...products.map(
              (product) => Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _StorageProductCard(
                  product: product,
                  payment: config.payment,
                  pointEnabled: config.pointEnabled,
                  onTap: _isBuying ? null : () => _confirmPurchase(product, config),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildGroupProducts(StoreConfig config) {
    final theme = Theme.of(context);
    final products = config.groupProducts;

    return RefreshIndicator(
      onRefresh: _loadStore,
      child: ListView(
        cacheExtent: 800,
        padding: EdgeInsets.only(
          left: 16,
          right: 16,
          top: 8,
          bottom: MediaQuery.paddingOf(context).bottom + 24,
        ),
        children: [
          _buildGroupHeader(config),
          const SizedBox(height: 20),
          Text(
            '会员组商品',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
              color: theme.colorScheme.onSurface,
            ),
          ),
          const SizedBox(height: 12),
          if (products.isEmpty)
            _EmptyGroupCard(onRefresh: _loadStore)
          else
            ...products.map(
              (product) => Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _GroupProductCard(
                  product: product,
                  payment: config.payment,
                  pointEnabled: config.pointEnabled,
                  onTap: _isBuying ? null : () => _confirmGroupPurchase(product, config),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildGroupHeader(StoreConfig config) {
    final theme = Theme.of(context);

    return Card(
      elevation: 0,
      color: theme.colorScheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: theme.colorScheme.outlineVariant.withValues(alpha: 0.4)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: theme.colorScheme.primaryContainer.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(
                LucideIcons.crown,
                color: theme.colorScheme.primary,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '会员组',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '购买后立即升级为对应会员组，享受更多权益',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.hintColor,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStoreHeader(StoreConfig config) {
    final theme = Theme.of(context);

    return Card(
      elevation: 0,
      color: theme.colorScheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: theme.colorScheme.outlineVariant.withValues(alpha: 0.4)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: theme.colorScheme.primaryContainer.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(
                LucideIcons.shoppingBag,
                color: theme.colorScheme.primary,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '存储扩容',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    config.pointEnabled
                        ? '支持积分/余额购买，购买后容量会自动增加'
                        : '购买后容量会自动增加',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.hintColor,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMore(StoreConfig config) {
    final theme = Theme.of(context);
    final providers = config.payment.providers;

    final cardShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: BorderSide(color: theme.colorScheme.outlineVariant.withValues(alpha: 0.4)),
    );

    return RefreshIndicator(
      onRefresh: _loadStore,
      child: ListView(
        cacheExtent: 800,
        padding: EdgeInsets.only(
          left: 16,
          right: 16,
          top: 8,
          bottom: MediaQuery.paddingOf(context).bottom + 24,
        ),
        children: [
          Card(
            elevation: 0,
            color: theme.colorScheme.surface,
            shape: cardShape,
            child: ListTile(
              leading: Icon(LucideIcons.coins, color: theme.colorScheme.primary),
              title: const Text('积分系统', style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text(
                config.pointEnabled
                    ? '已启用 · 分享获得 ${config.sharePointGainRate}% · 积分价格 ${config.pointPrice}'
                    : '未启用',
              ),
            ),
          ),
          const SizedBox(height: 10),
          Card(
            elevation: 0,
            color: theme.colorScheme.surface,
            shape: cardShape,
            child: ListTile(
              leading: Icon(LucideIcons.creditCard, color: theme.colorScheme.primary),
              title: const Text('支付方式', style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: providers.isEmpty
                  ? const Text('当前站点未配置第三方支付，可能仅支持免费商品或积分购买')
                  : Text(providers.map((e) => e.name).join('、')),
            ),
          ),
          const SizedBox(height: 10),
          Card(
            elevation: 0,
            color: theme.colorScheme.surface,
            shape: cardShape,
            child: ListTile(
              leading: Icon(LucideIcons.ticket, color: theme.colorScheme.primary),
              title: const Text('兑换码', style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: const Text('后续可接入小白云盘兑换码接口'),
              onTap: () => ToastHelper.info('兑换码功能稍后接入'),
            ),
          ),
        ],
      ),
    );
  }

  static const _pointsProvider = StorePaymentProvider(
    id: '',
    type: 'points',
    name: '积分支付',
  );

  List<StorePaymentProvider> _payProviders(StoreConfig config) {
    return [
      ...config.payment.providers,
      if (config.pointEnabled) _pointsProvider,
    ];
  }

  StorePaymentProvider? _defaultPayProvider(StoreConfig config) {
    if (config.payment.providers.isNotEmpty) return config.payment.providers.first;
    if (config.pointEnabled) return _pointsProvider;
    return null;
  }

  Widget _buildPointsBalance(BuildContext ctx, int credit, int? pointsNeeded) {
    final theme = Theme.of(ctx);
    final insufficient = pointsNeeded != null && credit < pointsNeeded;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(LucideIcons.coins, size: 16, color: theme.colorScheme.primary),
            const SizedBox(width: 6),
            Text(
              '当前积分：$credit',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        if (insufficient) ...[
          const SizedBox(height: 6),
          Text(
            '积分不足，还需 ${pointsNeeded! - credit} 积分',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
        ],
      ],
    );
  }

  Future<void> _confirmPurchase(StorageProduct product, StoreConfig config) async {
    StorePaymentProvider? selectedProvider = _defaultPayProvider(config);

    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final providers = _payProviders(config);
            final credit = ctx.read<UserSettingProvider>().settings?.credit ?? 0;

            return SafeArea(
              child: SingleChildScrollView(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '确认购买',
                        style: Theme.of(ctx).textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                      ),
                      const SizedBox(height: 16),
                      _PurchaseSummary(product: product, payment: config.payment),
                      if (config.pointEnabled) ...[
                        const SizedBox(height: 16),
                        _buildPointsBalance(ctx, credit, product.points),
                      ],
                      if (providers.isNotEmpty) ...[
                        const SizedBox(height: 20),
                        Text(
                          '支付方式',
                          style: Theme.of(ctx).textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                        ),
                        const SizedBox(height: 8),
                        RadioGroup<StorePaymentProvider>(
                          groupValue: selectedProvider,
                          onChanged: (value) => setSheetState(() {
                            selectedProvider = value;
                          }),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: providers.map(
                              (provider) => RadioListTile<StorePaymentProvider>(
                                contentPadding: EdgeInsets.zero,
                                value: provider,
                                title: Text(provider.name, style: const TextStyle(fontWeight: FontWeight.w500)),
                                subtitle: Text(provider.type == 'points'
                                    ? '使用站内积分购买'
                                    : provider.type),
                              ),
                            ).toList(),
                          ),
                        ),
                      ] else ...[
                        const SizedBox(height: 16),
                        Text(
                          config.pointEnabled
                              ? '当前没有第三方支付方式，将尝试使用积分/站内余额购买。'
                              : '当前没有第三方支付方式。免费商品可直接领取；付费商品需要站点配置支付方式。',
                          style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                                color: Theme.of(ctx).hintColor,
                              ),
                        ),
                      ],
                      const SizedBox(height: 24),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () => Navigator.of(ctx).pop(false),
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(vertical: 14),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                              ),
                              child: const Text('取消'),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: FilledButton(
                              onPressed: () {
                                final usePoints = selectedProvider?.type == 'points';
                                if (usePoints &&
                                    product.points != null &&
                                    credit < product.points!) {
                                  ToastHelper.failure(
                                    '积分不足，当前 $credit 积分，需要 ${product.points!} 积分',
                                  );
                                  return;
                                }
                                Navigator.of(ctx).pop(true);
                              },
                              style: FilledButton.styleFrom(
                                padding: const EdgeInsets.symmetric(vertical: 14),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                              ),
                              child: Text(product.price == 0 ? '领取' : '购买'),
                            ),
                          ),
                        ],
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

    if (confirmed == true) {
      await _purchase(product, config, selectedProvider);
    }
  }

  Future<void> _purchase(
    StorageProduct product,
    StoreConfig config,
    StorePaymentProvider? provider,
  ) async {
    final auth = context.read<AuthProvider>();

    setState(() => _isBuying = true);
    try {
      final result = await StoreService.instance.createStoragePayment(
        product: product,
        quantity: 1,
        provider: provider,
        email: auth.user?.email,
      );

      if (!mounted) return;

      final url = result.paymentUrl;
      if (result.paymentNeeded && url != null && url.isNotEmpty) {
        final uri = Uri.parse(url);
        final launched = await launchUrl(
          uri,
          mode: LaunchMode.externalApplication,
        );
        if (!launched && mounted) {
          ToastHelper.failure('无法打开支付页面');
        } else if (mounted) {
          ToastHelper.info('请在支付页面完成付款');
        }
      } else {
        ToastHelper.success('购买成功');
        await context.read<UserSettingProvider>().loadCapacity();
        await _loadStore();
      }
    } catch (e) {
      if (mounted) {
        ToastHelper.failure('购买失败: $e');
      }
    } finally {
      if (mounted) {
        setState(() => _isBuying = false);
      }
    }
  }

  Future<void> _confirmGroupPurchase(GroupProduct product, StoreConfig config) async {
    StorePaymentProvider? selectedProvider = _defaultPayProvider(config);

    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final providers = _payProviders(config);
            final credit = ctx.read<UserSettingProvider>().settings?.credit ?? 0;

            return SafeArea(
              child: SingleChildScrollView(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '确认购买',
                        style: Theme.of(ctx).textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                      ),
                      const SizedBox(height: 16),
                      _GroupPurchaseSummary(product: product, payment: config.payment),
                      if (config.pointEnabled) ...[
                        const SizedBox(height: 16),
                        _buildPointsBalance(ctx, credit, product.points),
                      ],
                      if (providers.isNotEmpty) ...[
                        const SizedBox(height: 20),
                        Text(
                          '支付方式',
                          style: Theme.of(ctx).textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                        ),
                        const SizedBox(height: 8),
                        RadioGroup<StorePaymentProvider>(
                          groupValue: selectedProvider,
                          onChanged: (value) => setSheetState(() {
                            selectedProvider = value;
                          }),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: providers.map(
                              (provider) => RadioListTile<StorePaymentProvider>(
                                contentPadding: EdgeInsets.zero,
                                value: provider,
                                title: Text(provider.name, style: const TextStyle(fontWeight: FontWeight.w500)),
                                subtitle: Text(provider.type == 'points'
                                    ? '使用站内积分购买'
                                    : provider.type),
                              ),
                            ).toList(),
                          ),
                        ),
                      ] else ...[
                        const SizedBox(height: 16),
                        Text(
                          config.pointEnabled
                              ? '当前没有第三方支付方式，将尝试使用积分/站内余额购买。'
                              : '当前没有第三方支付方式。免费商品可直接领取；付费商品需要站点配置支付方式。',
                          style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                                color: Theme.of(ctx).hintColor,
                              ),
                        ),
                      ],
                      const SizedBox(height: 24),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () => Navigator.of(ctx).pop(false),
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(vertical: 14),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                              ),
                              child: const Text('取消'),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: FilledButton(
                              onPressed: () {
                                final usePoints = selectedProvider?.type == 'points';
                                if (usePoints &&
                                    product.points != null &&
                                    credit < product.points!) {
                                  ToastHelper.failure(
                                    '积分不足，当前 $credit 积分，需要 ${product.points!} 积分',
                                  );
                                  return;
                                }
                                Navigator.of(ctx).pop(true);
                              },
                              style: FilledButton.styleFrom(
                                padding: const EdgeInsets.symmetric(vertical: 14),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                              ),
                              child: Text(product.price == 0 ? '领取' : '购买'),
                            ),
                          ),
                        ],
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

    if (confirmed == true) {
      await _purchaseGroup(product, config, selectedProvider);
    }
  }

  Future<void> _purchaseGroup(
    GroupProduct product,
    StoreConfig config,
    StorePaymentProvider? provider,
  ) async {
    final auth = context.read<AuthProvider>();

    setState(() => _isBuying = true);
    try {
      final result = await StoreService.instance.createGroupPayment(
        product: product,
        quantity: 1,
        provider: provider,
        email: auth.user?.email,
      );

      if (!mounted) return;

      final url = result.paymentUrl;
      if (result.paymentNeeded && url != null && url.isNotEmpty) {
        final uri = Uri.parse(url);
        final launched = await launchUrl(
          uri,
          mode: LaunchMode.externalApplication,
        );
        if (!launched && mounted) {
          ToastHelper.failure('无法打开支付页面');
        } else if (mounted) {
          ToastHelper.info('请在支付页面完成付款');
        }
      } else {
        ToastHelper.success('购买成功');
        await context.read<UserSettingProvider>().loadCapacity();
        await _loadStore();
      }
    } catch (e) {
      if (mounted) {
        ToastHelper.failure('购买失败: $e');
      }
    } finally {
      if (mounted) {
        setState(() => _isBuying = false);
      }
    }
  }
}

class _GroupProductCard extends StatelessWidget {
  final GroupProduct product;
  final StorePaymentSetting payment;
  final bool pointEnabled;
  final VoidCallback? onTap;

  const _GroupProductCard({
    required this.product,
    required this.payment,
    required this.pointEnabled,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final price = payment.formatPrice(product.price);
    final points = product.points;

    return Card(
      elevation: 0,
      color: theme.colorScheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: theme.colorScheme.outlineVariant.withValues(alpha: 0.4)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      product.name,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  if (product.chip != null && product.chip!.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primary.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        product.chip!,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                price,
                textAlign: TextAlign.center,
                style: theme.textTheme.headlineMedium?.copyWith(
                  color: const Color(0xFFFF9CA8),
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                _formatDuration(product.time),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.hintColor,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (pointEnabled && points != null) ...[
                const SizedBox(height: 6),
                Text(
                  '$points 积分',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
              if (product.description.isNotEmpty) ...[
                const SizedBox(height: 10),
                ...product.description.map(
                  (item) => Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Row(
                      children: [
                        Icon(
                          LucideIcons.check,
                          size: 14,
                          color: theme.colorScheme.primary,
                        ),
                        const SizedBox(width: 6),
                        Expanded(child: Text(item)),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  String _formatDuration(int seconds) {
    if (seconds <= 0) return '永久';
    if (seconds < 86400) return '${seconds ~/ 3600 == 0 ? 1 : seconds ~/ 3600} 小时';
    final days = (seconds / 86400).round();
    if (days < 30) return '$days 天';
    if (days < 365) return '${(days / 30).round()} 个月';
    return '${(days / 365).toStringAsFixed(1)} 年';
  }
}

class _StorageProductCard extends StatelessWidget {
  final StorageProduct product;
  final StorePaymentSetting payment;
  final bool pointEnabled;
  final VoidCallback? onTap;

  const _StorageProductCard({
    required this.product,
    required this.payment,
    required this.pointEnabled,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final price = payment.formatPrice(product.price);
    final points = product.points;

    return Card(
      elevation: 0,
      color: theme.colorScheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: theme.colorScheme.outlineVariant.withValues(alpha: 0.4)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      product.name,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  if (product.chip != null && product.chip!.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primary.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        product.chip!,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                price,
                textAlign: TextAlign.center,
                style: theme.textTheme.headlineMedium?.copyWith(
                  color: const Color(0xFFFF9CA8),
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '${_formatBytes(product.size)} - ${_formatDuration(product.time)}',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.hintColor,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (pointEnabled && points != null) ...[
                const SizedBox(height: 6),
                Text(
                  '$points 积分',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
              if (product.description.isNotEmpty) ...[
                const SizedBox(height: 10),
                ...product.description.map(
                  (item) => Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Row(
                      children: [
                        Icon(
                          LucideIcons.check,
                          size: 14,
                          color: theme.colorScheme.primary,
                        ),
                        const SizedBox(width: 6),
                        Expanded(child: Text(item)),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  }

  String _formatDuration(int seconds) {
    if (seconds <= 0) return '永久';
    if (seconds < 86400) return '${seconds ~/ 3600 == 0 ? 1 : seconds ~/ 3600} 小时';
    final days = (seconds / 86400).round();
    if (days < 30) return '$days 天';
    if (days < 365) return '${(days / 30).round()} 个月';
    return '${(days / 365).toStringAsFixed(1)} 年';
  }
}

class _PurchaseSummary extends StatelessWidget {
  final StorageProduct product;
  final StorePaymentSetting payment;

  const _PurchaseSummary({
    required this.product,
    required this.payment,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Icon(LucideIcons.hardDrive, color: theme.colorScheme.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                '${product.name} · ${_formatBytes(product.size)} · ${_formatDuration(product.time)}',
                style: const TextStyle(fontWeight: FontWeight.w500),
              ),
            ),
            Text(
              payment.formatPrice(product.price),
              style: const TextStyle(
                color: Color(0xFFFF9CA8),
                fontWeight: FontWeight.w900,
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  }

  String _formatDuration(int seconds) {
    if (seconds <= 0) return '永久';
    if (seconds < 86400) return '${seconds ~/ 3600 == 0 ? 1 : seconds ~/ 3600} 小时';
    final days = (seconds / 86400).round();
    if (days < 30) return '$days 天';
    if (days < 365) return '${(days / 30).round()} 个月';
    return '${(days / 365).toStringAsFixed(1)} 年';
  }
}

class _GroupPurchaseSummary extends StatelessWidget {
  final GroupProduct product;
  final StorePaymentSetting payment;

  const _GroupPurchaseSummary({
    required this.product,
    required this.payment,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Icon(LucideIcons.crown, color: theme.colorScheme.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                '${product.name} · ${_formatDuration(product.time)}',
                style: const TextStyle(fontWeight: FontWeight.w500),
              ),
            ),
            Text(
              payment.formatPrice(product.price),
              style: const TextStyle(
                color: Color(0xFFFF9CA8),
                fontWeight: FontWeight.w900,
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _formatDuration(int seconds) {
    if (seconds <= 0) return '永久';
    if (seconds < 86400) return '${seconds ~/ 3600 == 0 ? 1 : seconds ~/ 3600} 小时';
    final days = (seconds / 86400).round();
    if (days < 30) return '$days 天';
    if (days < 365) return '${(days / 30).round()} 个月';
    return '${(days / 365).toStringAsFixed(1)} 年';
  }
}

class _EmptyGroupCard extends StatelessWidget {
  final Future<void> Function() onRefresh;

  const _EmptyGroupCard({required this.onRefresh});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      elevation: 0,
      color: theme.colorScheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: theme.colorScheme.outlineVariant.withValues(alpha: 0.4)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                shape: BoxShape.circle,
              ),
              child: Icon(
                LucideIcons.crown,
                size: 40,
                color: theme.colorScheme.outline,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              '暂无会员组商品',
              style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Text(
              '请在小白云盘后台配置会员组商品',
              style: TextStyle(color: theme.hintColor),
            ),
            const SizedBox(height: 20),
            OutlinedButton.icon(
              onPressed: onRefresh,
              style: OutlinedButton.styleFrom(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              ),
              icon: const Icon(Icons.refresh),
              label: const Text('刷新'),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyStoreCard extends StatelessWidget {
  final Future<void> Function() onRefresh;

  const _EmptyStoreCard({required this.onRefresh});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      elevation: 0,
      color: theme.colorScheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: theme.colorScheme.outlineVariant.withValues(alpha: 0.4)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                shape: BoxShape.circle,
              ),
              child: Icon(
                LucideIcons.shoppingBag,
                size: 40,
                color: theme.colorScheme.outline,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              '暂无商品',
              style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Text(
              '请在小白云盘后台配置存储扩容商品',
              style: TextStyle(color: theme.hintColor),
            ),
            const SizedBox(height: 20),
            OutlinedButton.icon(
              onPressed: onRefresh,
              style: OutlinedButton.styleFrom(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              ),
              icon: const Icon(Icons.refresh),
              label: const Text('刷新'),
            ),
          ],
        ),
      ),
    );
  }
}