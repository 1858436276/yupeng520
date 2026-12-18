import 'dart:ui';

import 'package:cloudreve4_flutter/core/utils/language_preview.dart';
import 'package:code_text_field/code_text_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_highlight/themes/atom-one-dark.dart';
import 'package:highlight/highlight.dart';
import 'package:highlight/languages/all.dart';
import 'package:http/http.dart' as http;

import '../../../core/utils/file_type_utils.dart';
import '../../../core/utils/text_decode_utils.dart';
import '../../../data/models/file_model.dart';
import '../../../services/file_service.dart';
import '../../widgets/toast_helper.dart';

/// 文档预览页面
class DocumentPreviewPage extends StatefulWidget {
  final FileModel file;
  final String? entityId;

  const DocumentPreviewPage({
    super.key,
    required this.file,
    this.entityId,
  });

  @override
  State<DocumentPreviewPage> createState() => _DocumentPreviewPageState();
}

class _DocumentPreviewPageState extends State<DocumentPreviewPage> {
  static const Color _bg = Color(0xFF0D0D16);
  static const Color _cardBg = Color(0xFF15151F);
  static const Color _themeGreen = Color(0xFFA8C65A);

  CodeController? _codeController;

  String _content = '';
  bool _isLoading = true;
  String? _error;

  Mode _languageMode = allLanguages['plaintext']!;
  String _languageName = 'Text';
  int _lineCount = 0;

  final ScrollController _customCodeScrollController = ScrollController();

  bool _showLineNumbers = true;
  double _fontSize = 14.0;
  bool _hasInitializedLayout = false;

  @override
  void initState() {
    super.initState();
    _loadFileContent();
  }

  @override
  void dispose() {
    _codeController?.dispose();
    _customCodeScrollController.dispose();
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

      if (!mounted) return;

      final content = TextDecodeUtils.decodeBytes(responseContent.bodyBytes);

      setState(() {
        _content = content;
        _lineCount = _countLines(content);
        _languageMode = _detectLanguageMode(widget.file.name);
        _languageName = _getLanguageNameFromExtension(widget.file.name);
        _initCodeController();
        _isLoading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _isLoading = false;
      });
    }
  }

  void _reload() {
    _codeController?.dispose();
    _codeController = null;
    setState(() {
      _isLoading = true;
      _error = null;
      _content = '';
      _lineCount = 0;
    });
    _loadFileContent();
  }

  Future<void> _copyContent() async {
    if (_content.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: _content));
    if (mounted) {
      ToastHelper.success('已复制');
    }
  }

  void _initCodeController() {
    _codeController?.dispose();
    _codeController = CodeController(
      text: _content,
      language: _languageMode,
    );
  }

  int _countLines(String text) =>
      text.isEmpty ? 0 : '\n'.allMatches(text).length + 1;

  Mode _detectLanguageMode(String fileName) {
    final ext = FileTypeUtils.getExtension(fileName);
    final extLang =
        LanguagePreview.getExtNameMapping[ext] ?? ext.toUpperCase();
    return allLanguages[extLang.toLowerCase()] ??
        allLanguages['plaintext']!;
  }

  String _getLanguageNameFromExtension(String fileName) {
    final ext = FileTypeUtils.getExtension(fileName).toLowerCase();
    return LanguagePreview.getExtNameMapping[ext] ?? ext.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;

    if (!_hasInitializedLayout && !_isLoading) {
      _showLineNumbers = screenWidth >= 600;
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
            _buildBody(),
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: _buildTopBar(),
            ),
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

  Widget _buildBody() {
    if (_isLoading) {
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
              '正在加载文档...',
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.6),
                fontSize: 13,
              ),
            ),
          ],
        ),
      );
    }

    if (_error != null) {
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
                  Icons.description_outlined,
                  size: 44,
                  color: Colors.white54,
                ),
              ),
              const SizedBox(height: 22),
              Text(
                '加载失败：$_error',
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

    final topInset = MediaQuery.paddingOf(context).top + 68;
    final bottomInset = MediaQuery.paddingOf(context).bottom + 130;

    return Padding(
      padding: EdgeInsets.only(
        top: topInset,
        bottom: bottomInset,
        left: 12,
        right: 12,
      ),
      child: _buildCodeEditor(),
    );
  }

  Widget _buildCodeEditor() {
    final digits = _lineCount.toString().length;
    final stableWidth = _showLineNumbers
        ? (digits * (_fontSize * 0.75)) + 46
        : 0.0;

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: _cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white12),
      ),
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(
          dragDevices: {
            PointerDeviceKind.touch,
            PointerDeviceKind.mouse,
          },
        ),
        child: CodeTheme(
          data: CodeThemeData(styles: {...atomOneDarkTheme}),
          child: Scrollbar(
            controller: _customCodeScrollController,
            child: SingleChildScrollView(
              controller: _customCodeScrollController,
              padding: const EdgeInsets.fromLTRB(8, 10, 8, 20),
              child: CodeField(
                controller: _codeController!,
                textStyle: TextStyle(
                  fontFamily: 'SourceCodePro',
                  fontSize: _fontSize,
                  height: 1.5,
                ),
                enabled: false,
                readOnly: true,
                background: Colors.transparent,
                lineNumberStyle: LineNumberStyle(
                  width: stableWidth,
                  textAlign: TextAlign.right,
                  margin: _showLineNumbers ? 12 : 0,
                  textStyle: TextStyle(
                    color: _showLineNumbers
                        ? Colors.grey.shade600
                        : Colors.transparent,
                    fontSize: _fontSize * 0.8,
                    height: 1.5,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTopBar() {
    final topPad = MediaQuery.paddingOf(context).top;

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
                    _buildTag('CODE'),
                    if (!_isLoading && _error == null) ...[
                      const SizedBox(width: 8),
                      _buildTag(_languageName),
                      const SizedBox(width: 8),
                      _buildTag('$_lineCount 行'),
                      const SizedBox(width: 8),
                      _buildTag('${_fontSize.toInt()}px'),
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
    final bottomSafeArea = MediaQuery.paddingOf(context).bottom;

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
                '只读预览 · 等宽字体 · 支持滚动',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.6),
                  fontSize: 12,
                ),
              ),
              Text(
                '$_languageName · $_lineCount 行',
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
                        icon: Icons.text_decrease_rounded,
                        label: '字号-',
                        onTap: _fontSize > 8
                            ? () => setState(() => _fontSize--)
                            : null,
                      ),
                      const SizedBox(width: 8),
                      _buildPillButton(
                        icon: Icons.text_increase_rounded,
                        label: '字号+',
                        onTap: _fontSize < 30
                            ? () => setState(() => _fontSize++)
                            : null,
                      ),
                      const SizedBox(width: 8),
                      _buildPillButton(
                        icon: Icons.format_list_numbered_rounded,
                        label: '行号',
                        active: _showLineNumbers,
                        onTap: () => setState(
                          () => _showLineNumbers = !_showLineNumbers,
                        ),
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
}