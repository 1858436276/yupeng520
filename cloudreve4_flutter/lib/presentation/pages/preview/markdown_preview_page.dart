import 'dart:ui';

import 'package:cloudreve4_flutter/presentation/widgets/code_wrapper.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_highlight/themes/a11y-light.dart';
import 'package:flutter_highlight/themes/atom-one-dark.dart';
import 'package:http/http.dart' as http;
import 'package:markdown_widget/config/configs.dart';
import 'package:markdown_widget/config/toc.dart';
import 'package:markdown_widget/widget/blocks/leaf/code_block.dart';
import 'package:markdown_widget/widget/blocks/leaf/link.dart';
import 'package:markdown_widget/widget/markdown.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../data/models/file_model.dart';
import '../../../services/file_service.dart';
import '../../widgets/toast_helper.dart';

class MarkdownPreviewPage extends StatefulWidget {
  final FileModel file;
  final String? entityId;

  const MarkdownPreviewPage({super.key, required this.file, this.entityId});

  @override
  State<MarkdownPreviewPage> createState() => _MarkdownPreviewPageState();
}

class _MarkdownPreviewPageState extends State<MarkdownPreviewPage> {
  static const Color _bg = Color(0xFF0D0D16);
  static const Color _themeGreen = Color(0xFFA8C65A);

  String _content = '';
  bool _isLoading = true;
  String? _error;

  final _tocController = TocController();

  bool _isDarkMode = true;
  bool _isTocVisible = false;
  bool _hasInitializedLayout = false;

  @override
  void initState() {
    super.initState();
    _loadFileContent();
  }

  @override
  void dispose() {
    _tocController.dispose();
    super.dispose();
  }

  Future<void> _loadFileContent() async {
    try {
      final response = await FileService().getDownloadUrls(
        uris: [widget.file.relativePath],
        download: true,
        entity: widget.entityId,
      );

      final urls = response['urls'] as List<dynamic>? ?? [];
      if (urls.isEmpty) throw Exception('获取URL为空');

      final urlData = urls[0] as Map<String, dynamic>;
      final url = urlData['url'] as String;

      final responseContent = await http.get(Uri.parse(url));
      if (responseContent.statusCode != 200) {
        throw Exception('下载文件失败: ${responseContent.statusCode}');
      }

      if (mounted) {
        setState(() {
          _content = responseContent.body;
          _isLoading = false;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _isLoading = false;
        });
      }
    }
  }

  void _reload() {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    _loadFileContent();
  }

  Future<void> _copyContent() async {
    if (_content.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: _content));
    if (mounted) {
      ToastHelper.success('已复制 Markdown 内容');
    }
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;
    final isWideScreen = screenWidth >= 1000;

    if (!_hasInitializedLayout && !_isLoading && _error == null) {
      _isTocVisible = isWideScreen;
      _hasInitializedLayout = true;
    }

    final showBottomBar = !_isLoading && _error == null;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: _bg,
        body: Stack(
          fit: StackFit.expand,
          children: [
            _buildBody(isWideScreen, screenWidth),
            _buildTopBar(),
            if (showBottomBar)
              Align(
                alignment: Alignment.bottomCenter,
                child: _buildBottomBar(),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(bool isWideScreen, double screenWidth) {
    if (_isLoading) {
      return _buildLoading();
    }

    if (_error != null) {
      return _buildErrorWidget();
    }

    return _buildContentArea(isWideScreen, screenWidth);
  }

  Widget _buildLoading() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(
            width: 32,
            height: 32,
            child: CircularProgressIndicator(
              strokeWidth: 2.4,
              color: Colors.white70,
            ),
          ),
          const SizedBox(height: 18),
          Text(
            '正在加载 Markdown...',
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.6),
              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorWidget() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: 0.06),
              ),
              child: const Icon(
                Icons.error_outline_rounded,
                size: 44,
                color: Colors.white54,
              ),
            ),
            const SizedBox(height: 22),
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: TextStyle(
                height: 1.5,
                color: Colors.white.withValues(alpha: 0.7),
              ),
            ),
            const SizedBox(height: 26),
            FilledButton.icon(
              onPressed: _reload,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('重试'),
              style: FilledButton.styleFrom(
                backgroundColor: _themeGreen,
                foregroundColor: Colors.black,
                padding: const EdgeInsets.symmetric(
                  horizontal: 26,
                  vertical: 13,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(30),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildContentArea(bool isWideScreen, double screenWidth) {
    final topInset = MediaQuery.of(context).padding.top + 64;
    final bottomInset = MediaQuery.of(context).padding.bottom + 120;

    return Padding(
      padding: EdgeInsets.only(
        top: topInset,
        bottom: bottomInset,
        left: 12,
        right: 12,
      ),
      child: isWideScreen
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_isTocVisible) ...[
                  SizedBox(
                    width: 300,
                    child: _buildTocPanel(showClose: false),
                  ),
                  const SizedBox(width: 12),
                ],
                Expanded(child: _buildMarkdownCard()),
              ],
            )
          : Stack(
              children: [
                Positioned.fill(child: _buildMarkdownCard()),
                if (_isTocVisible) ...[
                  Positioned.fill(
                    child: GestureDetector(
                      onTap: () => setState(() => _isTocVisible = false),
                      child: Container(
                        color: Colors.black.withValues(alpha: 0.5),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 0,
                    top: 0,
                    bottom: 0,
                    width: screenWidth * 0.78,
                    child: _buildTocPanel(showClose: true),
                  ),
                ],
              ],
            ),
    );
  }

  Widget _buildTocPanel({required bool showClose}) {
    final isDark = _isDarkMode;
    final textColor = isDark ? Colors.white : Colors.black87;
    final subTextColor = isDark ? Colors.white70 : Colors.black54;
    final panelBg = isDark ? const Color(0xFF15151F) : Colors.white;
    final borderColor =
        isDark ? Colors.white12 : Colors.grey.withValues(alpha: 0.2);

    return Container(
      decoration: BoxDecoration(
        color: panelBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: borderColor),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(16, 10, showClose ? 4 : 16, 8),
            child: Row(
              children: [
                Text(
                  '目录',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: textColor,
                  ),
                ),
                const Spacer(),
                if (showClose)
                  IconButton(
                    icon: Icon(
                      Icons.close_rounded,
                      color: subTextColor,
                      size: 20,
                    ),
                    onPressed: () => setState(() => _isTocVisible = false),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                    tooltip: '关闭目录',
                  ),
              ],
            ),
          ),
          Divider(height: 1, color: borderColor),
          Expanded(
            child: Theme(
              data: Theme.of(context).copyWith(
                textTheme: TextTheme(
                  bodyMedium: TextStyle(color: subTextColor),
                  bodySmall: TextStyle(color: subTextColor),
                ),
              ),
              child: DefaultTextStyle(
                style: TextStyle(color: subTextColor, fontSize: 14),
                child: TocWidget(controller: _tocController),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMarkdownCard() {
    final contentBg = _isDarkMode ? const Color(0xFF15151F) : Colors.white;
    final borderColor =
        _isDarkMode ? Colors.white12 : Colors.grey.withValues(alpha: 0.2);

    return Container(
      decoration: BoxDecoration(
        color: contentBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: borderColor),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        child: _buildMarkdownWidget(_content),
      ),
    );
  }

  Widget _buildMarkdownWidget(String content) {
    final config =
        _isDarkMode ? MarkdownConfig.darkConfig : MarkdownConfig.defaultConfig;

    CodeWrapperWidget codeWrapper(child, text, language) =>
        CodeWrapperWidget(child, text, language);

    return MarkdownWidget(
      data: content,
      tocController: _tocController,
      config: config.copy(
        configs: [
          _isDarkMode
              ? PreConfig.darkConfig.copy(
                  theme: atomOneDarkTheme,
                  wrapper: codeWrapper,
                )
              : PreConfig(theme: a11yLightTheme).copy(
                  wrapper: codeWrapper,
                ),
          LinkConfig(
            style: TextStyle(
              color: _isDarkMode ? Colors.lightBlueAccent : Colors.blue,
              decoration: TextDecoration.underline,
            ),
            onTap: (url) {
              launchUrl(Uri.parse(url));
            },
          ),
        ],
      ),
      selectable: true,
    );
  }

  Widget _buildTopBar() {
    final topPad = MediaQuery.of(context).padding.top;

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.black.withValues(alpha: 0.85),
            Colors.transparent,
          ],
        ),
      ),
      padding: EdgeInsets.only(
        top: topPad + 4,
        left: 4,
        right: 16,
        bottom: 12,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          IconButton(
            icon: const Icon(
              Icons.arrow_back_ios_new,
              color: Colors.white,
              size: 20,
            ),
            onPressed: () => Navigator.of(context).pop(),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  widget.file.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    _buildTag('MD'),
                    if (!_isLoading && _error == null) ...[
                      const SizedBox(width: 8),
                      _buildTag('${_content.length} 字符'),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTag(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.2),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        text,
        style: const TextStyle(color: Colors.white70, fontSize: 11),
      ),
    );
  }

  Widget _buildBottomBar() {
    final bottomSafeArea = MediaQuery.of(context).padding.bottom;
    final size = widget.file.size;

    return Container(
      margin: EdgeInsets.only(
        left: 16,
        right: 16,
        bottom: 20 + bottomSafeArea,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.white12),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '目录导航 · 代码高亮 · 长按选择',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.6),
                  fontSize: 12,
                ),
              ),
              if (size != null && size > 0)
                Text(
                  _formatSize(size),
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.6),
                    fontSize: 12,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  physics: const BouncingScrollPhysics(),
                  child: Row(
                    children: [
                      _buildPillButton(
                        icon: _isTocVisible
                            ? Icons.menu_open_rounded
                            : Icons.format_list_bulleted_rounded,
                        label: _isTocVisible ? '收起目录' : '目录',
                        active: _isTocVisible,
                        onTap: () =>
                            setState(() => _isTocVisible = !_isTocVisible),
                      ),
                      const SizedBox(width: 8),
                      _buildPillButton(
                        icon: _isDarkMode
                            ? Icons.light_mode_rounded
                            : Icons.dark_mode_rounded,
                        label: _isDarkMode ? '浅色阅读' : '暗色阅读',
                        onTap: () => setState(() => _isDarkMode = !_isDarkMode),
                      ),
                      const SizedBox(width: 8),
                      _buildPillButton(
                        icon: Icons.copy_rounded,
                        label: '复制',
                        onTap: _content.isEmpty ? null : _copyContent,
                      ),
                      const SizedBox(width: 8),
                      _buildPillButton(
                        icon: Icons.refresh_rounded,
                        label: '刷新',
                        onTap: _reload,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPillButton({
    required IconData icon,
    required String label,
    required VoidCallback? onTap,
    bool active = false,
  }) {
    final enabled = onTap != null;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: active
              ? _themeGreen.withValues(alpha: 0.22)
              : Colors.white.withValues(alpha: enabled ? 0.1 : 0.05),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: active
                ? _themeGreen
                : Colors.white.withValues(alpha: 0.1),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              color: active
                  ? _themeGreen
                  : (enabled ? Colors.white : Colors.white38),
              size: 16,
            ),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                color: active
                    ? _themeGreen
                    : (enabled ? Colors.white : Colors.white38),
                fontSize: 13,
                fontWeight: active ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _formatSize(int bytes) {
    if (bytes <= 0) return '0 B';
    const units = ['B', 'KB', 'MB', 'GB', 'TB'];
    var size = bytes.toDouble();
    var unitIndex = 0;
    while (size >= 1024 && unitIndex < units.length - 1) {
      size /= 1024;
      unitIndex++;
    }
    final text =
        unitIndex == 0 ? size.toStringAsFixed(0) : size.toStringAsFixed(1);
    return '$text ${units[unitIndex]}';
  }
}