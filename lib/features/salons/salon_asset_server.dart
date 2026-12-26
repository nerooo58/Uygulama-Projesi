import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Serves `assets/salon3d/` over an ephemeral loopback HTTP server (`127.0.0.1`)
/// so Android WebView grants a real HTTP origin/Referer for YouTube IFrame API
/// and local Three.js ES module + GLB fetches work without `file://` CORS failures.
class SalonAssetServer {
  HttpServer? _server;
  int? get port => _server?.port;

  Uri? get entryUri {
    final p = _server?.port;
    if (p == null) return null;
    return Uri.parse('http://127.0.0.1:$p/index.html');
  }

  Future<Uri> start() async {
    if (_server != null) {
      return entryUri!;
    }
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server = server;
    unawaited(_serveRequests(server));
    return entryUri!;
  }

  Future<void> _serveRequests(HttpServer server) async {
    await for (final request in server) {
      try {
        await _handleRequest(request);
      } catch (_) {
        try {
          request.response.statusCode = HttpStatus.internalServerError;
          await request.response.close();
        } catch (_) {}
      }
    }
  }

  Future<void> _handleRequest(HttpRequest request) async {
    final method = request.method.toUpperCase();
    if (method != 'GET' && method != 'HEAD') {
      request.response.statusCode = HttpStatus.methodNotAllowed;
      await request.response.close();
      return;
    }

    var relPath = request.uri.path;
    if (relPath.isEmpty || relPath == '/') {
      relPath = '/index.html';
    }
    // Reject path traversal
    if (relPath.contains('..')) {
      request.response.statusCode = HttpStatus.forbidden;
      await request.response.close();
      return;
    }

    final normalized = relPath.startsWith('/') ? relPath.substring(1) : relPath;
    final assetKey = 'assets/salon3d/$normalized';

    try {
      final data = await rootBundle.load(assetKey);
      final bytes = data.buffer.asUint8List(
        data.offsetInBytes,
        data.lengthInBytes,
      );
      request.response.statusCode = HttpStatus.ok;
      request.response.headers.set(
        HttpHeaders.contentTypeHeader,
        _contentTypeFor(normalized),
      );
      request.response.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
      request.response.contentLength = bytes.length;
      if (method == 'GET') {
        request.response.add(bytes);
      }
      await request.response.close();
    } on FlutterError {
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
    } catch (_) {
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
    }
  }

  String _contentTypeFor(String path) {
    final lower = path.toLowerCase();
    if (lower.endsWith('.html')) return 'text/html; charset=utf-8';
    if (lower.endsWith('.js') || lower.endsWith('.mjs')) {
      return 'application/javascript; charset=utf-8';
    }
    if (lower.endsWith('.css')) return 'text/css; charset=utf-8';
    if (lower.endsWith('.json')) return 'application/json; charset=utf-8';
    if (lower.endsWith('.glb')) return 'model/gltf-binary';
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.svg')) return 'image/svg+xml';
    return 'application/octet-stream';
  }

  Future<void> stop() async {
    final server = _server;
    _server = null;
    if (server != null) {
      await server.close(force: true);
    }
  }
}
