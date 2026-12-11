import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';

/// Android 原生文件选择结果。
///
/// uri 是 SAF / ContentResolver 的 content:// URI，或桌面端绝对路径。
class NativePickedFile {
  final String uri;
  final String name;
  final int size;
  final String? mimeType;

  const NativePickedFile({
    required this.uri,
    required this.name,
    required this.size,
    this.mimeType,
  });

  factory NativePickedFile.fromMap(Map<dynamic, dynamic> map) {
    return NativePickedFile(
      uri: map['uri']?.toString() ?? '',
      name: map['name']?.toString() ?? 'unknown',
      size: (map['size'] as num?)?.toInt() ?? 0,
      mimeType: map['mimeType']?.toString(),
    );
  }
}

class NativeUploadException implements Exception {
  final int? statusCode;
  final String message;
  final String? body;
  final Map<String, dynamic>? details;

  const NativeUploadException({
    required this.message,
    this.statusCode,
    this.body,
    this.details,
  });

  @override
  String toString() {
    if (statusCode != null) {
      return 'NativeUploadException HTTP $statusCode: $message';
    }
    return 'NativeUploadException: $message';
  }
}

class NativeContentReader {
  NativeContentReader._() {
    _channel.setMethodCallHandler(_handleNativeCallback);
  }

  static final NativeContentReader instance = NativeContentReader._();

  static const MethodChannel _channel =
      MethodChannel('cloudreve/content_reader');

  final Map<String, void Function(int sent, int total)> _progressCallbacks = {};

  bool get isSupported => Platform.isAndroid;

  Future<dynamic> _handleNativeCallback(MethodCall call) async {
    if (call.method != 'uploadProgress') return null;

    final args = call.arguments;
    if (args is! Map) return null;

    final transferId = args['transferId']?.toString();
    final sent = (args['sent'] as num?)?.toInt();
    final total = (args['total'] as num?)?.toInt();

    if (transferId == null || sent == null || total == null) return null;

    final callback = _progressCallbacks[transferId];
    callback?.call(sent, total);
    return null;
  }

  Future<List<NativePickedFile>> pickFiles({
    required String type,
    bool allowMultiple = true,
  }) async {
    if (!isSupported) {
      throw UnsupportedError('Native file picker is only supported on Android');
    }

    final result = await _channel.invokeMethod<List<dynamic>>(
      'pickFiles',
      {
        'type': type,
        'allowMultiple': allowMultiple,
      },
    );

    final rawItems = result ?? const <dynamic>[];
    return rawItems
        .whereType<Map>()
        .map((item) => NativePickedFile.fromMap(item))
        .where((item) => item.uri.isNotEmpty && item.size >= 0)
        .toList();
  }

  Future<bool> persistReadPermission(String uri) async {
    if (!isSupported) return false;

    final result = await _channel.invokeMethod<bool>(
      'persistReadPermission',
      {'uri': uri},
    );

    return result ?? false;
  }

  Future<Uint8List> readChunk({
    required String uri,
    required int offset,
    required int length,
  }) async {
    if (!isSupported) {
      throw UnsupportedError('ContentResolver is only supported on Android');
    }

    final result = await _channel.invokeMethod<Uint8List>(
      'readChunk',
      {
        'uri': uri,
        'offset': offset,
        'length': length,
      },
    );

    if (result == null) {
      throw Exception('Android ContentResolver returned null chunk');
    }

    return result;
  }

  Future<Map<String, dynamic>> uploadChunkToUrl({
    required String uri,
    required String uploadUrl,
    required String method,
    required int offset,
    required int length,
    required Map<String, String> headers,
    void Function(int sent, int total)? onProgress,
  }) async {
    if (!isSupported) {
      throw UnsupportedError('Native upload is only supported on Android');
    }

    final transferId =
        '${DateTime.now().microsecondsSinceEpoch}_${uri.hashCode}_$offset';

    if (onProgress != null) {
      _progressCallbacks[transferId] = onProgress;
    }

    try {
      final result = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'uploadChunkToUrl',
        {
          'transferId': transferId,
          'uri': uri,
          'uploadUrl': uploadUrl,
          'method': method,
          'offset': offset,
          'length': length,
          'headers': headers,
        },
      );

      return Map<String, dynamic>.from(result ?? const {});
    } on PlatformException catch (e) {
      final details = e.details is Map
          ? Map<String, dynamic>.from(e.details as Map)
          : null;

      throw NativeUploadException(
        statusCode: (details?['statusCode'] as num?)?.toInt(),
        body: details?['body']?.toString(),
        details: details,
        message: e.message ?? e.code,
      );
    } finally {
      _progressCallbacks.remove(transferId);
    }
  }

  // ---------------------------------------------------------------------------
  // 自写选择器数据源
  // ---------------------------------------------------------------------------

  static const Set<String> _imageExt = {
    '.jpg', '.jpeg', '.png', '.gif', '.webp', '.bmp', '.heic', '.heif',
  };
  static const Set<String> _videoExt = {
    '.mp4', '.mov', '.mkv', '.avi', '.webm', '.m4v', '.flv', '.wmv', '.3gp',
  };
  static const Set<String> _audioExt = {
    '.mp3', '.flac', '.wav', '.aac', '.ogg', '.m4a', '.opus', '.wma', '.amr',
  };
  static const Set<String> _apkExt = {
    '.apk', '.ipa', '.exe', '.dmg', '.msi', '.deb', '.rpm',
  };

  /// 列出指定分类下的媒体文件。
  ///
  /// category: image / video / audio / apk / other
  Future<List<NativePickedFile>> listMediaFiles(String category) async {
    if (isSupported) {
      try {
        final raw = await _channel.invokeMethod<List<dynamic>>(
          'listMediaFiles',
          {'category': category},
        );
        return (raw ?? const <dynamic>[])
            .whereType<Map>()
            .map((item) => NativePickedFile.fromMap(item))
            .where((item) => item.uri.isNotEmpty)
            .toList();
      } on PlatformException catch (_) {
        return const <NativePickedFile>[];
      } on MissingPluginException catch (_) {
        return const <NativePickedFile>[];
      }
    }

    if (Platform.isIOS) return const <NativePickedFile>[];

    return _scanLocalDirectories(category);
  }

  Set<String> _extensionsFor(String category) {
    switch (category) {
      case 'image':
        return _imageExt;
      case 'video':
        return _videoExt;
      case 'audio':
        return _audioExt;
      case 'apk':
        return _apkExt;
      case 'other':
        return const <String>{}; // 空集 + listAll = 所有文件
      default:
        return const <String>{};
    }
  }

  Future<List<NativePickedFile>> _scanLocalDirectories(String category) async {
    final exts = _extensionsFor(category);
    final listAll = category == 'other';
    if (exts.isEmpty && !listAll) return const <NativePickedFile>[];

    final roots = <Directory>[];
    final home =
        Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'];
    if (home != null && home.isNotEmpty) {
      for (final name in const <String>[
        'Downloads',
        'Documents',
        'Desktop',
        'Music',
        'Pictures',
        'Videos',
      ]) {
        roots.add(Directory('$home${Platform.pathSeparator}$name'));
      }
    }
    roots.add(Directory.current);

    final seen = <String>{};
    final items = <NativePickedFile>[];
    const maxItems = 800;

    for (final root in roots) {
      if (items.length >= maxItems) break;

      bool exists = false;
      try {
        exists = await root.exists();
      } catch (_) {
        exists = false;
      }
      if (!exists) continue;

      try {
        await for (final entity
            in root.list(recursive: true, followLinks: false)) {
          if (items.length >= maxItems) break;
          if (entity is! File) continue;

          final lower = entity.path.toLowerCase();
          if (!listAll) {
            final dot = lower.lastIndexOf('.');
            if (dot < 0 || dot < lower.length - 6) continue;
            if (!exts.contains(lower.substring(dot))) continue;
          }
          if (!seen.add(entity.path)) continue;

          try {
            final stat = await entity.stat();
            if (stat.size <= 0) continue;
            final segments = entity.uri.pathSegments;
            items.add(
              NativePickedFile(
                uri: entity.path,
                name: segments.isNotEmpty
                    ? segments.last
                    : lower.split(Platform.pathSeparator).last,
                size: stat.size,
              ),
            );
          } catch (_) {
            // 忽略无权限文件
          }
        }
      } catch (_) {
        // 忽略不可读目录
      }
    }

    items.sort(
      (a, b) => b.name.toLowerCase().compareTo(a.name.toLowerCase()),
    );
    return items;
  }

  // ---------------------------------------------------------------------------
  // 缩略图
  // ---------------------------------------------------------------------------

  final Map<String, Uint8List?> _thumbnailCache = {};
  static const int _thumbnailCacheLimit = 200;
  static const int _thumbMaxConcurrent = 4;
  int _thumbInFlight = 0;
  final List<Completer<void>> _thumbQueue = [];

  Future<Uint8List?> loadThumbnail(String uri, {int maxSize = 200}) async {
    if (uri.isEmpty) return null;
    final key = '$uri@$maxSize';
    if (_thumbnailCache.containsKey(key)) {
      return _thumbnailCache[key];
    }

    return _runThrottled(() async {
      Uint8List? bytes;

      if (isSupported) {
        try {
          bytes = await _channel.invokeMethod<Uint8List>(
            'loadThumbnail',
            {'uri': uri, 'maxSize': maxSize},
          );
        } on PlatformException catch (_) {
          bytes = null;
        } on MissingPluginException catch (_) {
          bytes = null;
        }
      } else if (!Platform.isIOS) {
        final lower = uri.toLowerCase();
        if (_imageExt.any((e) => lower.endsWith(e))) {
          try {
            final file = File(uri);
            if (await file.exists()) {
              final size = await file.length();
              if (size > 0 && size <= 6 * 1024 * 1024) {
                bytes = await file.readAsBytes();
              }
            }
          } catch (_) {
            bytes = null;
          }
        }
      }

      _cacheThumbnail(key, bytes);
      return bytes;
    });
  }

  void _cacheThumbnail(String key, Uint8List? bytes) {
    if (_thumbnailCache.length >= _thumbnailCacheLimit) {
      final firstKey = _thumbnailCache.keys.first;
      _thumbnailCache.remove(firstKey);
    }
    _thumbnailCache[key] = bytes;
  }

  void clearThumbnailCache() {
    _thumbnailCache.clear();
  }

  Future<T> _runThrottled<T>(Future<T> Function() task) async {
    if (_thumbInFlight >= _thumbMaxConcurrent) {
      final completer = Completer<void>();
      _thumbQueue.add(completer);
      await completer.future;
    }

    _thumbInFlight++;
    try {
      return await task();
    } finally {
      _thumbInFlight--;
      if (_thumbQueue.isNotEmpty) {
        _thumbQueue.removeAt(0).complete();
      }
    }
  }
}