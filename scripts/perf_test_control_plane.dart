import 'dart:async';
import 'dart:convert';
import 'dart:io';

Future<Map<String, dynamic>> benchmarkEndpoint({
  required HttpClient client,
  required String name,
  required String method,
  required String url,
  required int totalRequests,
  required int concurrency,
  Map<String, String>? headers,
  String? jsonBody,
}) async {
  final latenciesMs = <double>[];
  int errors = 0;
  final statusCounts = <int, int>{};
  int nextIndex = 0;

  final wallSw = Stopwatch()..start();

  Future<void> worker() async {
    while (true) {
      final idx = nextIndex++;
      if (idx >= totalRequests) break;
      final sw = Stopwatch()..start();
      try {
        final uri = Uri.parse(url);
        final req = await client.openUrl(method, uri).timeout(const Duration(seconds: 15));
        headers?.forEach((k, v) => req.headers.set(k, v));
        if (jsonBody != null) {
          req.headers.contentType = ContentType.json;
          req.write(jsonBody);
        }
        final resp = await req.close().timeout(const Duration(seconds: 15));
        await resp.drain<void>();
        sw.stop();
        statusCounts[resp.statusCode] = (statusCounts[resp.statusCode] ?? 0) + 1;
        if (resp.statusCode < 400) {
          latenciesMs.add(sw.elapsedMicroseconds / 1000.0);
        } else {
          errors++;
        }
      } catch (_) {
        sw.stop();
        errors++;
      }
    }
  }

  await Future.wait(List.generate(concurrency, (_) => worker()));
  wallSw.stop();
  final wallSec = wallSw.elapsedMicroseconds / 1000000.0;

  latenciesMs.sort();
  double pct(double p) {
    if (latenciesMs.isEmpty) return 0.0;
    final k = ((p / 100.0) * (latenciesMs.length - 1)).round();
    return double.parse(latenciesMs[k].toStringAsFixed(2));
  }

  final avg = latenciesMs.isEmpty
      ? 0.0
      : double.parse((latenciesMs.reduce((a, b) => a + b) / latenciesMs.length).toStringAsFixed(2));

  return {
    'name': name,
    'requests': totalRequests,
    'concurrency': concurrency,
    'wall_sec': double.parse(wallSec.toStringAsFixed(2)),
    'rps': wallSec > 0 ? double.parse((totalRequests / wallSec).toStringAsFixed(2)) : 0.0,
    'success': totalRequests - errors,
    'errors': errors,
    'error_rate_pct': double.parse(((errors / totalRequests) * 100.0).toStringAsFixed(2)),
    'avg_ms': avg,
    'p50_ms': pct(50),
    'p95_ms': pct(95),
    'p99_ms': pct(99),
    'max_ms': latenciesMs.isEmpty ? 0.0 : double.parse(latenciesMs.last.toStringAsFixed(2)),
    'statuses': statusCounts,
  };
}

Future<void> main(List<String> args) async {
  String baseUrl = 'http://10.13.13.1:8000';
  int requests = 200;
  int concurrency = 40;
  String username = 'admin';
  String password = '123';

  for (int i = 0; i < args.length; i++) {
    if (args[i] == '--base-url' && i + 1 < args.length) baseUrl = args[++i];
    if (args[i] == '--requests' && i + 1 < args.length) requests = int.tryParse(args[++i]) ?? 200;
    if (args[i] == '--concurrency' && i + 1 < args.length) concurrency = int.tryParse(args[++i]) ?? 40;
    if (args[i] == '--username' && i + 1 < args.length) username = args[++i];
    if (args[i] == '--password' && i + 1 < args.length) password = args[++i];
  }

  final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  client.maxConnectionsPerHost = concurrency + 20;

  // Login once to get JWT token
  final loginReq = await client.postUrl(Uri.parse('$baseUrl/api/auth/login'));
  loginReq.headers.contentType = ContentType.json;
  loginReq.write(jsonEncode({'username': username, 'password': password}));
  final loginResp = await loginReq.close();
  final loginBody = jsonDecode(await utf8.decodeStream(loginResp)) as Map<String, dynamic>;
  if (loginResp.statusCode != 200) {
    stderr.writeln('Login failed (${loginResp.statusCode}): $loginBody');
    exit(1);
  }
  final token = loginBody['token']?.toString() ?? '';
  final headers = {'Authorization': 'Bearer $token'};

  final scenarios = [
    ('1. System Performance & DB Ping', 'GET', '$baseUrl/api/system/performance', null),
    ('2. Auth Login Burst', 'POST', '$baseUrl/api/auth/login', jsonEncode({'username': username, 'password': password})),
    ('3. Devices List Sync', 'GET', '$baseUrl/api/devices', null),
    ('4. Permission Guard Check', 'GET', '$baseUrl/api/permissions/check?user_id=1&device_id=1', null),
  ];

  stdout.writeln('Vynex Control Plane Stress Test (Dart CLI) | requests/scenario=$requests | concurrency=$concurrency');
  for (final (name, method, url, body) in scenarios) {
    final res = await benchmarkEndpoint(
      client: client,
      name: name,
      method: method,
      url: url,
      totalRequests: requests,
      concurrency: concurrency,
      headers: headers,
      jsonBody: body,
    );
    stdout.writeln(jsonEncode(res));
  }
  client.close();
}
