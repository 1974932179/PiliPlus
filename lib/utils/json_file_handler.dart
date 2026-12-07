import 'dart:convert';
import 'dart:io';

import 'package:PiliPlus/services/logger.dart';
import 'package:catcher_2/catcher_2.dart';
import 'package:dio/dio.dart';

class JsonFileHandler extends ReportHandler {
  static Future<RandomAccessFile> _future = LoggerUtils.getLogsPath()
      .then((file) => file.open(mode: FileMode.writeOnlyAppend))
      .then((raf) => raf.writeFrom(const []))
      .then(_flush);

  JsonFileHandler._();

  static Future<JsonFileHandler?> init() async {
    try {
      await _future;
      return JsonFileHandler._();
    } catch (_) {
      logger.e('Could not initialize local diagnostics');
      return null;
    }
  }

  static Future<RandomAccessFile> _flush(RandomAccessFile raf) => raf.flush();

  static Future<RandomAccessFile> add(
    Future<RandomAccessFile> Function(RandomAccessFile) onValue,
  ) {
    return _future = _future.then(onValue).then(_flush);
  }

  @override
  Future<bool> handle(Report report) async {
    try {
      await _processReport(report);
      return true;
    } catch (_) {
      logger.e('Could not write local diagnostics');
      return false;
    }
  }

  Future<void> _processReport(Report report) {
    final json = safeRecord(report);
    return add((raf) => raf.writeString('${jsonEncode(json)}\n'));
  }

  // Allowlist the output fields rather than trying to recognize every cookie,
  // URL, platform exception, or token format embedded in an untrusted string.
  static Map<String, String> safeRecord(Report report) => {
    'error': safeErrorKind(report.error),
    'dateTime': report.dateTime.toIso8601String(),
  };

  static String safeErrorKind(Object error) => switch (error) {
    DioException(:final type) => 'Network (${type.name})',
    HttpException() => 'HTTP error',
    SocketException() => 'Socket error',
    TlsException() => 'TLS error',
    FormatException() => 'Invalid data',
    FileSystemException() => 'File operation failed',
    _ => 'Application error',
  };
}
