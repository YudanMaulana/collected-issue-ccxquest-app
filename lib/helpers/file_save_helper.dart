import 'dart:io';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

class FileSaveHelper {
  static const MethodChannel _channel = MethodChannel('com.xquest.collectedissues/storage');
  static const String defaultPublicOrigin = 'https://server.choclatosxquest.web.id';

  static String sanitizeUploadUrl(String rawUrl, {String? apiBaseUrl}) {
    var clean = rawUrl
        .trim()
        .replaceFirst(RegExp(r'^\/+(https?:\/\/)', caseSensitive: false), r'$1')
        .replaceAll(RegExp(r'[),.;]+$'), '');
    final origin = (apiBaseUrl ?? defaultPublicOrigin)
        .replaceFirst(RegExp(r'/api/?$', caseSensitive: false), '')
        .replaceAll(RegExp(r'/+$'), '');
    final match = RegExp(r'(/uploads/[^\s<>()]+)$', caseSensitive: false).firstMatch(clean);
    if (match != null) {
      if (clean.startsWith('/uploads/') ||
          RegExp(r'^https?://(?:localhost|127\.0\.0\.1)(?::\d+)?/', caseSensitive: false).hasMatch(clean) ||
          RegExp(r'^https?://server\.choc[a-z]*xquest\.web\.id/', caseSensitive: false).hasMatch(clean)) {
        return '$origin${match.group(1)}';
      }
    }
    return clean;
  }

  static Future<bool> ensureStoragePermission() async {
    if (!Platform.isAndroid) return true;
    try {
      final granted = await _channel.invokeMethod<bool>('requestStoragePermission');
      return granted == true;
    } on PlatformException {
      return false;
    }
  }

  static Future<void> openAppSettings() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod('openAppSettings');
    } catch (_) {}
  }

  static Future<String> saveXlsxToDownloads(String filename, Uint8List bytes) async {
    final safeName = filename.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    if (Platform.isAndroid) {
      final res = await _channel.invokeMapMethod<String, dynamic>('saveToDownloads', {
        'filename': safeName,
        'bytes': bytes,
        'mimeType': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      });
      if (res != null && res['saved'] == true) {
        return res['displayPath']?.toString() ?? 'Download/collected_issue/$safeName';
      }
      throw Exception('Gagal menyimpan file ke folder Download.');
    }

    String targetDirPath;
    final homeDir = Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'];
    if (homeDir != null && homeDir.isNotEmpty) {
      targetDirPath = '$homeDir/Downloads/collected_issue';
    } else {
      final docDir = await getApplicationDocumentsDirectory();
      targetDirPath = '${docDir.path}/collected_issue';
    }
    final dir = Directory(targetDirPath);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    final outPath = '${dir.path}/$safeName';
    await File(outPath).writeAsBytes(bytes, flush: true);
    return outPath;
  }
}
