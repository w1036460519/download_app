import 'dart:async';
import 'dart:io';

import '../log_manager.dart';

/// 本地 HTTP 代理服务器
///
/// 为 super_player 提供边下边播能力：
/// 1. 启动本地 HTTP 服务器
/// 2. 接收播放请求（本地文件路径）
/// 3. 支持 HTTP Range 请求，读取本地已下载部分
/// 4. 流式返回给 super_player
class LocalMediaProxy {
  LocalMediaProxy._();

  static final LocalMediaProxy instance = LocalMediaProxy._();

  HttpServer? _server;
  int _port = 0;

  /// 代理服务器是否运行中
  bool get isRunning => _server != null;

  /// 代理服务器地址
  String get baseUrl => 'http://127.0.0.1:$_port';

  /// 启动代理服务器
  Future<void> start() async {
    if (isRunning) return;

    try {
      _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      _port = _server!.port;
      _server!.listen(_handleRequest);
      LogManager.instance.i('[PROXY] 本地代理已启动：$baseUrl');
    } catch (e) {
      LogManager.instance.e('[PROXY] 启动失败：$e');
    }
  }

  /// 停止代理服务器
  Future<void> stop() async {
    if (!isRunning) return;

    await _server?.close(force: true);
    _server = null;
    _port = 0;
    LogManager.instance.i('[PROXY] 本地代理已停止');
  }

  /// 生成代理 URL
  ///
  /// 将本地文件路径转换为本地代理 URL
  String proxyUrl(String filePath) {
    return '$baseUrl/file?url=${Uri.encodeComponent(filePath)}';
  }

  /// 处理 HTTP 请求
  Future<void> _handleRequest(HttpRequest request) async {
    try {
      final path = request.uri.path;

      if (path == '/file') {
        final filePath = request.uri.queryParameters['url'];
        if (filePath == null) {
          request.response.statusCode = HttpStatus.badRequest;
          request.response.write('Missing url parameter');
          await request.response.close();
          return;
        }

        await _serveLocalFile(request, filePath);
      } else {
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
      }
    } catch (e) {
      LogManager.instance.e('[PROXY] 请求处理失败：$e');
      try {
        request.response.statusCode = HttpStatus.internalServerError;
        await request.response.close();
      } catch (_) {}
    }
  }

  /// 服务本地文件（支持 Range 请求）
  Future<void> _serveLocalFile(HttpRequest request, String filePath) async {
    final file = File(filePath);

    if (!await file.exists()) {
      request.response.statusCode = HttpStatus.notFound;
      request.response.write('File not found');
      await request.response.close();
      return;
    }

    final fileSize = await file.length();
    final rangeHeader = request.headers.value(HttpHeaders.rangeHeader);

    if (rangeHeader != null) {
      // 处理 Range 请求
      await _serveRange(request, file, fileSize, rangeHeader);
    } else {
      // 完整文件请求
      request.response.headers.contentType = ContentType.binary;
      request.response.contentLength = fileSize;
      await file.openRead().pipe(request.response);
    }
  }

  /// 处理 Range 请求
  Future<void> _serveRange(
    HttpRequest request,
    File file,
    int fileSize,
    String rangeHeader,
  ) async {
    // 解析 Range: bytes=start-end
    final match = RegExp(r'bytes=(\d+)-(\d*)').firstMatch(rangeHeader);
    if (match == null) {
      request.response.statusCode = HttpStatus.badRequest;
      await request.response.close();
      return;
    }

    final start = int.parse(match.group(1)!);
    final end = match.group(2)?.isNotEmpty == true
        ? int.parse(match.group(2)!)
        : fileSize - 1;

    if (start > end || start >= fileSize) {
      request.response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
      request.response.headers.set(
        HttpHeaders.contentRangeHeader,
        'bytes */$fileSize',
      );
      await request.response.close();
      return;
    }

    // 读取指定范围
    final stream = file.openRead(start, end + 1);
    request.response.statusCode = HttpStatus.partialContent;
    request.response.headers.set(
      HttpHeaders.contentRangeHeader,
      'bytes $start-$end/$fileSize',
    );
    request.response.contentLength = end - start + 1;
    request.response.headers.contentType = ContentType.binary;

    await stream.pipe(request.response);
  }
}
