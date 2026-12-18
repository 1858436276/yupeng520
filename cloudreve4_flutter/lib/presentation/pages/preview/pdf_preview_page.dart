import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../data/models/file_model.dart';
import '../../../services/file_service.dart';
import '../../widgets/toast_helper.dart';

class PdfPreviewPage extends StatefulWidget {
  final FileModel file;
  final String? entityId;

  const PdfPreviewPage({super.key, required this.file, this.entityId});

  @override
  State<PdfPreviewPage> createState() => _PdfPreviewPageState();
}

class _PdfPreviewPageState extends State<PdfPreviewPage> {
  static const Color _bg = Color(0xFF0D0D16);
  static const Color _themeGreen = Color(0xFFA8C65A);

  bool _loading = true;
  String? _url;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadUrl();
  }

  Future<void> _loadUrl() async {
    try {
      final response = await FileService().getDownloadUrls(
        uris: [widget.file.relativePath],
        download: false,
        entity: widget.entityId,
      );

      final urls = response['urls'] as List<dynamic>? ?? [];
      if (urls.isEmpty) {
        if (!mounted) return;
        setState(() {
          _loading = false;
          _error = '无法获取 PDF URL';
        });
        return;
      }

      final first = urls.first as Map<String, dynamic>;
      final url = first['url']?.toString();

      if (!mounted) return;
      setState(() {
        _url = url;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  void _reload() {
    setState(() {
      _loading = true;
      _error = null;
      _url = null;
    });
    _loadUrl();
  }

  Future<void> _openExternal() async {
    final url = _url;
    if (url == null || url.isEmpty) return;

    final ok = await launchUrl(
      Uri.parse(url),
      mode: LaunchMode.externalApplication,
    );

    if (!ok && mounted) {
      ToastHelper.failure('无法打开 PDF');
    }
  }

  Future<void> _copyUrl() async {
    final url = _url;
    if (url == null || url.isEmpty) return;

    await Clipboard.setData(ClipboardData(text: url));

    if (!mounted) return;
    ToastHelper.success('PDF URL 已复制');
  }

  @override
  Widget build(BuildContext context) {
    final showBottomBar = !_loading && _error == null && _url != null;

    return Scaffold(
      backgroundColor: _bg,
      body: Stack(
        fit: StackFit.expand,
        children: [
          _buildBody(),
          _buildTopBar(),
          if (showBottomBar)
            Align(
              alignment: Alignment.bottomCenter,
              child: _buildBottomBar(),
            ),
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (_loading) {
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
              '正在加载 PDF...',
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
                  Icons.picture_as_pdf_outlined,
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

    final url = _url;
    if (url == null) {
      return const Center(
        child: Text('无法加载 PDF', style: TextStyle(color: Colors.white70)),
      );
    }

    final topInset = MediaQuery.of(context).padding.top + 64;
    final bottomInset = MediaQuery.of(context).padding.bottom + 118;

    return Container(
      color: _bg,
      padding: EdgeInsets.only(
        top: topInset,
        bottom: bottomInset,
        left: 12,
        right: 12,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: Container(
          color: const Color(0xFF15151F),
          child: PdfViewer.uri(
            Uri.parse(url),
            initialPageNumber: 1,
            params: const PdfViewerParams(
              activeMatchTextColor: Colors.yellow,
              annotationRenderingMode:
                  PdfAnnotationRenderingMode.annotationAndForms,
              sizeDelegateProvider: PdfViewerSizeDelegateProviderLegacy(
                maxScale: 4.0,
                minScale: 0.8,
              ),
              scaleEnabled: true,
              textSelectionParams: PdfTextSelectionParams(
                enabled: true,
                showContextMenuAutomatically: true,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTopBar() {
    final topPad = MediaQuery.of(context).padding.top;
    final size = widget.file.size;

    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.black87, Colors.transparent],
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
                    _buildTag('PDF'),
                    if (size != null && size > 0) ...[
                      const SizedBox(width: 8),
                      _buildTag(_formatSize(size)),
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
    final size = widget.file.size;
    final bottomSafeArea = MediaQuery.of(context).padding.bottom;

    return Container(
      margin: EdgeInsets.only(left: 16, right: 16, bottom: 20 + bottomSafeArea),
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
                '双指缩放 · 拖动浏览 · 长按选择文本',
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
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  physics: const BouncingScrollPhysics(),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      _buildPillButton(
                        icon: Icons.open_in_new_rounded,
                        label: '外部打开',
                        onTap: _openExternal,
                      ),
                      const SizedBox(width: 8),
                      _buildPillButton(
                        icon: Icons.copy_rounded,
                        label: '复制链接',
                        onTap: _copyUrl,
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
  }) {
    final enabled = onTap != null;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: enabled ? 0.1 : 0.05),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              color: enabled ? Colors.white : Colors.white38,
              size: 16,
            ),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                color: enabled ? Colors.white : Colors.white38,
                fontSize: 13,
                fontWeight: FontWeight.w500,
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