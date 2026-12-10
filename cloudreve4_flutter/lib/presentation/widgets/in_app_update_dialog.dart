import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:open_file/open_file.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';

import 'toast_helper.dart';

/// 应用内更新入口：先申请权限，再弹出带进度的下载弹窗
Future<void> showInAppUpdateDialog(
  BuildContext context, {
  required String url,
  bool allowCancel = true,
}) async {
  if (Platform.isAndroid) {
    var status = await Permission.requestInstallPackages.status;
    if (status.isDenied) {
      status = await Permission.requestInstallPackages.request();
    }
    if (status.isPermanentlyDenied) {
      ToastHelper.error('请前往设置允许安装未知应用');
      await openAppSettings();
      return;
    }
    if (!status.isGranted) {
      ToastHelper.error('未获得安装权限，无法更新');
      return;
    }
  }

  if (!context.mounted) return;

  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => InAppUpdateDialog(url: url, allowCancel: allowCancel),
  );
}

enum _UpdatePhase { downloading, installing, success, failed, canceled }

class InAppUpdateDialog extends StatefulWidget {
  final String url;
  final bool allowCancel;

  const InAppUpdateDialog({
    super.key,
    required this.url,
    this.allowCancel = true,
  });

  @override
  State<InAppUpdateDialog> createState() => _InAppUpdateDialogState();
}

class _InAppUpdateDialogState extends State<InAppUpdateDialog> {
  CancelToken _cancelToken = CancelToken();
  Timer? _speedTimer;

  _UpdatePhase _phase = _UpdatePhase.downloading;
  double _progress = 0; // 0~1
  int _received = 0;
  int _total = 0;
  double _speedBytesPerSec = 0;
  int _lastReceived = 0;
  String? _error;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void dispose() {
    _speedTimer?.cancel();
    if (!_cancelToken.isCancelled) _cancelToken.cancel();
    super.dispose();
  }

  void _retry() {
    setState(() {
      _phase = _UpdatePhase.downloading;
      _progress = 0;
      _received = 0;
      _total = 0;
      _error = null;
      _speedBytesPerSec = 0;
      _lastReceived = 0;
    });
    _start();
  }

  void _cancel() {
    if (!_cancelToken.isCancelled) _cancelToken.cancel('用户取消');
  }

  Future<void> _start() async {
    _speedTimer?.cancel();
    _cancelToken = CancelToken();

    _speedTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {
        _speedBytesPerSec = (_received - _lastReceived).toDouble();
        _lastReceived = _received;
      });
    });

    try {
      final dir = Platform.isAndroid
          ? await getExternalStorageDirectory()
          : await getTemporaryDirectory();
      if (dir == null) throw Exception('无法获取存储路径');

      final ext = Platform.isAndroid
          ? '.apk'
          : (Platform.isWindows ? '.exe' : '.dmg');
      final savePath =
          '${dir.path}${Platform.pathSeparator}update_${DateTime.now().millisecondsSinceEpoch}$ext';

      final dio = Dio();
      await dio.download(
        widget.url,
        savePath,
        cancelToken: _cancelToken,
        onReceiveProgress: (received, total) {
          if (!mounted) return;
          setState(() {
            _received = received;
            if (total > 0) {
              _total = total;
              _progress = received / total;
            }
          });
        },
      );

      if (!mounted) return;
      _speedTimer?.cancel();
      setState(() {
        _progress = 1;
        _phase = _UpdatePhase.installing;
      });

      final result = await OpenFile.open(savePath);
      if (!mounted) return;
      if (result.type != ResultType.done) {
        setState(() {
          _phase = _UpdatePhase.failed;
          _error = '无法自动唤起安装程序，文件已保存至:\n$savePath';
        });
        return;
      }
      setState(() => _phase = _UpdatePhase.success);
      await Future.delayed(const Duration(milliseconds: 600));
      if (mounted) Navigator.of(context).pop();
    } on DioException catch (e) {
      _speedTimer?.cancel();
      if (!mounted) return;
      if (CancelToken.isCancel(e)) {
        setState(() => _phase = _UpdatePhase.canceled);
        return;
      }
      setState(() {
        _phase = _UpdatePhase.failed;
        _error = _friendlyError(e);
      });
    } catch (e) {
      _speedTimer?.cancel();
      if (!mounted) return;
      setState(() {
        _phase = _UpdatePhase.failed;
        _error = e.toString();
      });
    }
  }

  String _friendlyError(DioException e) {
    switch (e.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.sendTimeout:
        return '网络超时，请检查网络连接';
      case DioExceptionType.badResponse:
        return '服务器返回错误 (${e.response?.statusCode})';
      case DioExceptionType.connectionError:
        return '无法连接服务器';
      default:
        return e.message ?? '下载失败';
    }
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  String get _title {
    switch (_phase) {
      case _UpdatePhase.downloading:
        return '正在下载更新';
      case _UpdatePhase.installing:
        return '正在安装';
      case _UpdatePhase.success:
        return '更新完成';
      case _UpdatePhase.failed:
        return '下载失败';
      case _UpdatePhase.canceled:
        return '已取消下载';
    }
  }

  String get _subtitle {
    switch (_phase) {
      case _UpdatePhase.downloading:
        return '下载完成后将自动打开安装程序';
      case _UpdatePhase.installing:
        return '正在唤起安装程序，请稍候...';
      case _UpdatePhase.success:
        return '安装程序已启动';
      case _UpdatePhase.failed:
        return _error ?? '未知错误';
      case _UpdatePhase.canceled:
        return '你可以重新下载';
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final canPop =
        _phase == _UpdatePhase.failed || _phase == _UpdatePhase.canceled;

    return PopScope(
      canPop: canPop,
      child: Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
        backgroundColor: cs.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 26, 24, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildIndicator(theme),
                const SizedBox(height: 20),
                Text(
                  _title,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                Text(
                  _subtitle,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: cs.onSurfaceVariant, height: 1.5),
                ),
                if (_phase == _UpdatePhase.downloading) ...[
                  const SizedBox(height: 22),
                  _buildProgressInfo(theme),
                ],
                const SizedBox(height: 20),
                _buildActions(theme),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildIndicator(ThemeData theme) {
    final cs = theme.colorScheme;
    const size = 96.0;

    if (_phase == _UpdatePhase.downloading ||
        _phase == _UpdatePhase.installing) {
      return SizedBox(
        width: size,
        height: size,
        child: Stack(
          alignment: Alignment.center,
          children: [
            SizedBox(
              width: size,
              height: size,
              child: CircularProgressIndicator(
                value: _phase == _UpdatePhase.downloading
                    ? (_total > 0 ? _progress : null)
                    : null,
                strokeWidth: 7,
                strokeCap: StrokeCap.round,
                backgroundColor: cs.surfaceContainerHighest,
                valueColor: AlwaysStoppedAnimation<Color>(cs.primary),
              ),
            ),
            if (_phase == _UpdatePhase.downloading && _total > 0)
              Text(
                '${(_progress * 100).toStringAsFixed(0)}%',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: cs.primary,
                ),
              )
            else
              Icon(Icons.settings_outlined, color: cs.primary, size: 28),
          ],
        ),
      );
    }

    final (color, icon) = switch (_phase) {
      _UpdatePhase.success => (Colors.green, Icons.check_rounded),
      _UpdatePhase.failed => (cs.error, Icons.priority_high_rounded),
      _ => (cs.onSurfaceVariant, Icons.close_rounded),
    };

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        shape: BoxShape.circle,
      ),
      child: Icon(icon, color: color, size: 46),
    );
  }

  Widget _buildProgressInfo(ThemeData theme) {
    final cs = theme.colorScheme;
    final sizeText = _total > 0
        ? '${_formatBytes(_received)} / ${_formatBytes(_total)}'
        : _formatBytes(_received);
    final speedText = _speedBytesPerSec > 0
        ? ' · ${_formatBytes(_speedBytesPerSec.toInt())}/s'
        : '';

    return Column(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: _total > 0 ? _progress : null,
            minHeight: 6,
            backgroundColor: cs.surfaceContainerHighest,
            valueColor: AlwaysStoppedAnimation<Color>(cs.primary),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          '$sizeText$speedText',
          style: theme.textTheme.bodySmall?.copyWith(
            color: cs.onSurfaceVariant,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }

  Widget _buildActions(ThemeData theme) {
    final cs = theme.colorScheme;

    if (_phase == _UpdatePhase.downloading) {
      if (!widget.allowCancel) return const SizedBox.shrink();
      return TextButton(
        onPressed: _cancel,
        style: TextButton.styleFrom(
          padding: const EdgeInsets.symmetric(vertical: 10),
          foregroundColor: cs.onSurfaceVariant,
        ),
        child: const Text('取消下载'),
      );
    }

    if (_phase == _UpdatePhase.failed || _phase == _UpdatePhase.canceled) {
      return Row(
        children: [
          Expanded(
            child: OutlinedButton(
              onPressed: () => Navigator.of(context).pop(),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 13),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14)),
                side: BorderSide(color: cs.outlineVariant),
              ),
              child: const Text('关闭'),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: FilledButton(
              onPressed: _retry,
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 13),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14)),
              ),
              child: const Text('重试'),
            ),
          ),
        ],
      );
    }

    return const SizedBox.shrink();
  }
}