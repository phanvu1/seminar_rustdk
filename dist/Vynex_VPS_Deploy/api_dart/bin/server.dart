import 'dart:io';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as io;
import 'package:shelf_router/shelf_router.dart';
import 'package:vynex_api/db.dart';
import 'package:vynex_api/security.dart';
import 'package:vynex_api/routes_auth_users.dart';
import 'package:vynex_api/routes_org_devices.dart';
import 'package:vynex_api/routes_tickets_perms.dart';
import 'package:vynex_api/routes_sessions_logs_perf.dart';

Middleware _corsAndErrorMiddleware() {
  return (Handler innerHandler) {
    return (Request req) async {
      if (req.method == 'OPTIONS') {
        return Response.ok('', headers: {
          'access-control-allow-origin': '*',
          'access-control-allow-methods': 'GET, POST, PUT, DELETE, OPTIONS',
          'access-control-allow-headers': '*',
        });
      }
      try {
        final resp = await innerHandler(req);
        return resp.change(headers: {
          ...resp.headers,
          'access-control-allow-origin': '*',
        });
      } on ApiHttpException catch (e) {
        return jsonResponse({'detail': e.detail}, statusCode: e.statusCode);
      } catch (e, st) {
        stderr.writeln('[API Error] ${req.method} ${req.requestedUri}: $e\n$st');
        return jsonResponse({'detail': e.toString()}, statusCode: 500);
      }
    };
  };
}

String _mimeTypeFor(String path) {
  final lower = path.toLowerCase();
  if (lower.endsWith('.html')) return 'text/html; charset=utf-8';
  if (lower.endsWith('.js') || lower.endsWith('.mjs')) return 'application/javascript; charset=utf-8';
  if (lower.endsWith('.css')) return 'text/css; charset=utf-8';
  if (lower.endsWith('.json')) return 'application/json; charset=utf-8';
  if (lower.endsWith('.wasm')) return 'application/wasm';
  if (lower.endsWith('.png')) return 'image/png';
  if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return 'image/jpeg';
  if (lower.endsWith('.ico')) return 'image/x-icon';
  if (lower.endsWith('.svg')) return 'image/svg+xml';
  if (lower.endsWith('.ttf')) return 'font/ttf';
  if (lower.endsWith('.otf')) return 'font/otf';
  if (lower.endsWith('.frag')) return 'text/plain; charset=utf-8';
  return 'application/octet-stream';
}

Handler _createWebStaticHandler(String webDir) {
  return (Request req) async {
    var rel = req.url.path;
    if (rel.isEmpty || rel == '/') rel = 'index.html';
    if (rel.contains('..')) return Response.forbidden('Invalid path');

    var file = File('$webDir/$rel');
    if (!await file.exists()) {
      file = File('$webDir/index.html');
    }
    if (!await file.exists()) {
      return Response.notFound('Vynex Web Portal assets not found.');
    }
    final bytes = await file.readAsBytes();
    return Response.ok(bytes, headers: {'content-type': _mimeTypeFor(file.path)});
  };
}

Future<void> main(List<String> args) async {
  final db = Db();
  await db.ensureSchema();

  final app = Router();
  registerAuthAndUserRoutes(app, db);
  registerOrgAndDeviceRoutes(app, db);
  registerTicketsAndPermsRoutes(app, db);
  registerSessionsLogsPerfRoutes(app, db);

  final handler = Pipeline()
      .addMiddleware(logRequests())
      .addMiddleware(_corsAndErrorMiddleware())
      .addHandler(app.call);

  final port = int.tryParse(Platform.environment['PORT'] ?? '8000') ?? 8000;
  final server = await io.serve(handler, InternetAddress.anyIPv4, port);
  stdout.writeln('Vynex Dart Native API listening on http://${server.address.address}:${server.port}');

  final webDir = Platform.environment['WEB_DIR'] ?? '/app/web';
  if (await Directory(webDir).exists()) {
    final webPort = int.tryParse(Platform.environment['WEB_PORT'] ?? '8080') ?? 8080;
    final webServer = await io.serve(_createWebStaticHandler(webDir), InternetAddress.anyIPv4, webPort);
    stdout.writeln('Vynex Web Manager listening on http://${webServer.address.address}:${webServer.port}');
  }
}
