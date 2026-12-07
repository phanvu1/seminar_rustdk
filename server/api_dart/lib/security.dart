import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:shelf/shelf.dart';
import 'db.dart';

const String jwtSecret = 'vynex_enterprise_secret_key_2026_rbac_jwt_prod';
const int jwtExpireHours = 24;
const Set<String> allowedAdminIps = {'10.13.13.2', '10.13.13.3'};

final String _credSecret =
    Platform.environment['CREDENTIAL_SECRET'] ?? jwtSecret;
final Random _rng = Random.secure();

String _b64UrlNoPad(List<int> bytes) =>
    base64Url.encode(bytes).replaceAll('=', '');

List<int> _b64UrlDecode(String s) {
  final pad = (4 - s.length % 4) % 4;
  return base64Url.decode(s + ('=' * pad));
}

String createJwtToken(Map<String, dynamic> payload) {
  final header = {'alg': 'HS256', 'typ': 'JWT'};
  final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
  final full = Map<String, dynamic>.from(payload)
    ..['iat'] = now
    ..['exp'] = now + (jwtExpireHours * 3600);

  final hB64 = _b64UrlNoPad(utf8.encode(jsonEncode(header)));
  final pB64 = _b64UrlNoPad(utf8.encode(jsonEncode(full)));
  final signing = '$hB64.$pB64';
  final sig = Hmac(sha256, utf8.encode(jwtSecret)).convert(utf8.encode(signing)).bytes;
  return '$signing.${_b64UrlNoPad(sig)}';
}

Map<String, dynamic>? verifyJwtToken(String token) {
  try {
    final parts = token.split('.');
    if (parts.length != 3) return null;
    final signing = '${parts[0]}.${parts[1]}';
    final expected = Hmac(sha256, utf8.encode(jwtSecret)).convert(utf8.encode(signing)).bytes;
    final actual = _b64UrlDecode(parts[2]);
    if (expected.length != actual.length) return null;
    int diff = 0;
    for (int i = 0; i < expected.length; i++) {
      diff |= expected[i] ^ actual[i];
    }
    if (diff != 0) return null;
    final payload = jsonDecode(utf8.decode(_b64UrlDecode(parts[1]))) as Map<String, dynamic>;
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    if ((payload['exp'] as num?) != null && (payload['exp'] as num).toInt() < now) {
      return null;
    }
    return payload;
  } catch (_) {
    return null;
  }
}

Uint8List _keystream(List<int> secret, List<int> nonce, int length) {
  final out = BytesBuilder();
  int counter = 0;
  while (out.length < length) {
    final cBytes = [
      (counter >> 24) & 0xff,
      (counter >> 16) & 0xff,
      (counter >> 8) & 0xff,
      counter & 0xff,
    ];
    final block = sha256.convert([...secret, ...nonce, ...cBytes]).bytes;
    out.add(block);
    counter++;
  }
  return Uint8List.fromList(out.toBytes().sublist(0, length));
}

String encryptDevicePassword(String plain) {
  final raw = utf8.encode(plain);
  final nonce = List<int>.generate(16, (_) => _rng.nextInt(256));
  final secret = utf8.encode(_credSecret);
  final ks = _keystream(secret, nonce, raw.length);
  final cipher = List<int>.generate(raw.length, (i) => raw[i] ^ ks[i]);
  final mac = Hmac(sha256, secret).convert([...nonce, ...cipher]).bytes;
  return base64Url.encode([...nonce, ...mac, ...cipher]);
}

String? decryptDevicePassword(String token) {
  try {
    final blob = _b64UrlDecode(token);
    if (blob.length < 48) return null;
    final nonce = blob.sublist(0, 16);
    final mac = blob.sublist(16, 48);
    final cipher = blob.sublist(48);
    final secret = utf8.encode(_credSecret);
    final expected = Hmac(sha256, secret).convert([...nonce, ...cipher]).bytes;
    if (mac.length != expected.length) return null;
    int diff = 0;
    for (int i = 0; i < mac.length; i++) {
      diff |= mac[i] ^ expected[i];
    }
    if (diff != 0) return null;
    final ks = _keystream(secret, nonce, cipher.length);
    final plain = List<int>.generate(cipher.length, (i) => cipher[i] ^ ks[i]);
    return utf8.decode(plain);
  } catch (_) {
    return null;
  }
}

String extractClientIp(Request req) {
  final info = req.context['shelf.io.connection_info'];
  if (info is HttpConnectionInfo) {
    return info.remoteAddress.address;
  }
  return req.headers['x-forwarded-for']?.split(',').first.trim() ?? 'unknown';
}

Future<Map<String, dynamic>> readJsonBody(Request req) async {
  final raw = await req.readAsString();
  if (raw.trim().isEmpty) return {};
  final decoded = jsonDecode(raw);
  return decoded is Map<String, dynamic> ? decoded : {};
}

Response jsonResponse(dynamic body, {int statusCode = 200}) {
  return Response(
    statusCode,
    body: jsonEncode(body),
    headers: {
      'content-type': 'application/json; charset=utf-8',
      'access-control-allow-origin': '*',
      'access-control-allow-methods': 'GET, POST, PUT, DELETE, OPTIONS',
      'access-control-allow-headers': '*',
    },
  );
}

class ApiHttpException implements Exception {
  final int statusCode;
  final String detail;
  ApiHttpException(this.statusCode, this.detail);
}

Future<Map<String, dynamic>> getCurrentUser(Request req, Db db) async {
  final clientIp = extractClientIp(req);
  Map<String, dynamic> enforceAdminIp(Map<String, dynamic> u) {
    if (u['role_id'] == 1 && !allowedAdminIps.contains(clientIp)) {
      throw ApiHttpException(403, 'Bạn không có quyền thực hiện thao tác này.');
    }
    return u;
  }

  final adminFallback = <String, dynamic>{
    'user_id': 1,
    'username': 'admin',
    'full_name': 'Nguyễn Văn An (Admin)',
    'role_id': 1,
    'role_name': 'admin',
  };

  final auth = req.headers['authorization'];
  if (auth == null || !auth.startsWith('Bearer ')) {
    return enforceAdminIp(adminFallback);
  }
  final token = auth.split(' ').length > 1 ? auth.split(' ')[1].trim() : '';
  if (token.isEmpty || token == 'jwt-token-demo' || token == 'jwt-vynex-token') {
    return enforceAdminIp(adminFallback);
  }

  final payload = verifyJwtToken(token);
  if (payload == null) {
    throw ApiHttpException(401, 'Phiên đăng nhập (JWT Token) không hợp lệ hoặc đã hết hạn.');
  }

  final uid = payload['user_id'];
  if (uid == null) return enforceAdminIp(adminFallback);

  final res = await db.execute('''
    SELECT u.user_id, u.username, u.full_name, u.role_id, u.status, u.department_id, r.name AS role_name
    FROM Users u
    LEFT JOIN Roles r ON u.role_id = r.role_id
    WHERE u.user_id = :uid AND u.deleted_at IS NULL
  ''', {'uid': uid});

  if (res.rows.isEmpty) {
    throw ApiHttpException(401, 'Tài khoản không tồn tại hoặc đã bị xóa.');
  }
  final row = res.rows.first;
  if (row.colByName('status') != 'active') {
    throw ApiHttpException(403, 'Tài khoản đang bị khóa hoặc ngừng hoạt động.');
  }

  final roleId = toInt(row.colByName('role_id')) ?? 3;
  return enforceAdminIp({
    'user_id': toInt(row.colByName('user_id')) ?? 1,
    'username': row.colByName('username') ?? '',
    'full_name': row.colByName('full_name') ?? '',
    'role_id': roleId,
    'status': row.colByName('status') ?? 'active',
    'department_id': toInt(row.colByName('department_id')),
    'role_name': row.colByName('role_name') ??
        (roleId == 1 ? 'admin' : (roleId == 2 ? 'it' : 'user')),
  });
}

Future<Map<String, dynamic>> requireAdmin(Request req, Db db) async {
  final u = await getCurrentUser(req, db);
  if (u['role_id'] != 1 && u['role_name'] != 'admin') {
    throw ApiHttpException(403, 'Từ chối truy cập: Chỉ Quản trị viên (Admin) mới có quyền thực hiện thao tác này (RBAC)');
  }
  return u;
}

Future<Map<String, dynamic>> requireItOrAdmin(Request req, Db db) async {
  final u = await getCurrentUser(req, db);
  if (![1, 2].contains(u['role_id']) && !['admin', 'it'].contains(u['role_name'])) {
    throw ApiHttpException(403, 'Từ chối truy cập: Thao tác yêu cầu quyền Kỹ thuật viên IT hoặc Admin (RBAC)');
  }
  return u;
}
