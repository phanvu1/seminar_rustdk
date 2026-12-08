import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';
import 'db.dart';
import 'security.dart';

Future<void> _autoTrackSession(Db db, int itUid, int targetDeviceId) async {
  if (itUid == 0 || targetDeviceId == 0) return;
  try {
    final existing = await db.execute('''
      SELECT session_id FROM RemoteSessions
      WHERE it_user_id = :it_uid AND target_device_id = :did
        AND (end_time IS NULL OR status IN ('active', 'started'))
      LIMIT 1
    ''', {'it_uid': itUid, 'did': targetDeviceId});
    if (existing.rows.isNotEmpty) return;

    final devRes = await db.execute(
        'SELECT user_id FROM Devices WHERE device_id = :did', {'did': targetDeviceId});
    final targetUid =
        devRes.rows.isNotEmpty ? (toInt(devRes.rows.first.colByName('user_id')) ?? 1) : 1;

    final srcRes = await db.execute(
        'SELECT device_id FROM Devices WHERE user_id = :uid AND deleted_at IS NULL LIMIT 1',
        {'uid': itUid});
    final srcDid = srcRes.rows.isNotEmpty
        ? (toInt(srcRes.rows.first.colByName('device_id')) ?? targetDeviceId)
        : targetDeviceId;

    await db.execute('''
      INSERT INTO RemoteSessions (it_user_id, target_user_id, source_device_id, target_device_id, connection_type, start_time, status, notes)
      VALUES (:it_uid, :t_uid, :s_did, :t_did, 'direct', CURRENT_TIMESTAMP, 'started', 'Auto-tracked via Vynex Permission Guard')
    ''', {'it_uid': itUid, 't_uid': targetUid, 's_did': srcDid, 't_did': targetDeviceId});
  } catch (_) {}
}

Future<String?> _getSavedDevicePassword(Db db, int itUid, int deviceId) async {
  if (itUid == 0 || deviceId == 0) return null;
  final res = await db.execute(
    'SELECT encrypted_password FROM TrustedCredentials WHERE it_user_id = :uid AND device_id = :did',
    {'uid': itUid, 'did': deviceId},
  );
  if (res.rows.isNotEmpty) {
    final enc = res.rows.first.colByName('encrypted_password');
    if (enc != null && enc.isNotEmpty) {
      final dec = decryptDevicePassword(enc);
      if (dec != null && dec.isNotEmpty) return dec;
    }
  }
  final devRes = await db.execute(
    'SELECT encrypted_permanent_password FROM Devices WHERE device_id = :did AND deleted_at IS NULL',
    {'did': deviceId},
  );
  if (devRes.rows.isNotEmpty) {
    final enc = devRes.rows.first.colByName('encrypted_permanent_password');
    if (enc != null && enc.isNotEmpty) {
      return decryptDevicePassword(enc);
    }
  }
  return null;
}

void registerTicketsAndPermsRoutes(Router app, Db db) {
  // --- SUPPORT REQUESTS ---
  app.get('/api/support-requests', (Request req) async {
    try {
      final res = await db.execute('''
        SELECT sr.request_id, sr.employee_id, u.full_name AS emp_name, sr.device_id, d.device_name, d.rustdesk_id,
               sr.title, sr.description, sr.client_password, sr.priority, sr.status, sr.assigned_it_id, it.full_name AS it_name,
               sr.rating, sr.feedback, sr.created_at, sr.accepted_at, sr.completed_at,
               IFNULL(sr.declined_it_ids, '') AS declined_it_ids
        FROM SupportRequests sr
        LEFT JOIN Users u ON sr.employee_id = u.user_id
        LEFT JOIN Devices d ON sr.device_id = d.device_id
        LEFT JOIN Users it ON sr.assigned_it_id = it.user_id
        ORDER BY sr.request_id DESC
      ''');
      return jsonResponse({
        'data': res.rows
            .map((r) => {
                  'request_id': toInt(r.colByName('request_id')),
                  'employee_id': toInt(r.colByName('employee_id')),
                  'employee_name': r.colByName('emp_name'),
                  'device_id': toInt(r.colByName('device_id')),
                  'device_name': r.colByName('device_name'),
                  'rustdesk_id': r.colByName('rustdesk_id'),
                  'title': r.colByName('title'),
                  'description': r.colByName('description'),
                  'client_password': r.colByName('client_password'),
                  'priority': r.colByName('priority'),
                  'status': r.colByName('status'),
                  'assigned_it_id': toInt(r.colByName('assigned_it_id')),
                  'assigned_it_name': r.colByName('it_name'),
                  'rating': toInt(r.colByName('rating')),
                  'feedback': r.colByName('feedback'),
                  'created_at': r.colByName('created_at'),
                  'accepted_at': r.colByName('accepted_at'),
                  'completed_at': r.colByName('completed_at'),
                  'declined_it_ids': r.colByName('declined_it_ids') ?? '',
                })
            .toList(),
      });
    } catch (e) {
      return jsonResponse({'data': [], 'error': e.toString()});
    }
  });

  app.post('/api/support-requests', (Request req) async {
    final body = await readJsonBody(req);
    final empId = body['employee_id'] ?? body['user_id'];
    if (empId == null) {
      throw ApiHttpException(400, 'Thiếu ID nhân viên (employee_id hoặc user_id)');
    }
    try {
      final assignedIt = body['assigned_it_id'];
      final finalStatus =
          body['status'] ?? (assignedIt != null ? 'accepted' : 'pending');
      final ins = await db.execute('''
        INSERT INTO SupportRequests (employee_id, device_id, title, description, client_password, priority, status, assigned_it_id, accepted_at)
        VALUES (:emp, :dev, :t, :d, :cp, :p, :st, :it, :acc)
      ''', {
        'emp': empId,
        'dev': body['device_id'],
        't': body['title'],
        'd': body['description'] ?? '',
        'cp': body['client_password'],
        'p': body['priority'] ?? 'normal',
        'st': finalStatus,
        'it': assignedIt,
        'acc': assignedIt != null ? DateTime.now().toUtc().toIso8601String().substring(0, 19).replaceFirst('T', ' ') : null,
      });

      final reqId = ins.lastInsertID.toInt();
      try {
        final itUsers = await db.execute(
            'SELECT user_id FROM Users WHERE role_id IN (1, 2) AND deleted_at IS NULL');
        for (final itU in itUsers.rows) {
          await db.execute('''
            INSERT INTO Notifications (user_id, title, content, type, reference_id, is_read, created_at)
            VALUES (:uid, :t, :c, 'support_request', :ref, 0, CURRENT_TIMESTAMP)
          ''', {
            'uid': toInt(itU.colByName('user_id')),
            't': 'Yêu cầu hỗ trợ mới #$reqId: ${body['title']}',
            'c': 'Nhân viên ID #$empId đã gửi yêu cầu: "${body['title']}"',
            'ref': reqId,
          });
        }
      } catch (_) {}

      return jsonResponse({
        'message': 'Gửi yêu cầu hỗ trợ thành công. Kỹ thuật viên IT sẽ tiếp nhận xử lý.',
        'request_id': reqId,
      });
    } catch (e) {
      throw ApiHttpException(400, e.toString());
    }
  });

  app.put('/api/support-requests/<id>/accept', (Request req, String idStr) async {
    final currentUser = await getCurrentUser(req, db);
    final id = int.tryParse(idStr) ?? 0;
    final itId = int.tryParse(req.url.queryParameters['it_id'] ?? '') ??
        (currentUser['user_id'] as int? ?? 1);
    try {
      await db.execute('''
        UPDATE SupportRequests
        SET status = IF(status = 'pending', 'accepted', status),
            assigned_it_id = :it,
            accepted_at = IF(accepted_at IS NULL, CURRENT_TIMESTAMP, accepted_at)
        WHERE request_id = :id
      ''', {'id': id, 'it': itId});

      try {
        final empRes = await db.execute(
            'SELECT employee_id, title FROM SupportRequests WHERE request_id = :id',
            {'id': id});
        if (empRes.rows.isNotEmpty) {
          final r = empRes.rows.first;
          await db.execute('''
            INSERT INTO Notifications (user_id, title, content, type, reference_id, is_read, created_at)
            VALUES (:uid, :t, :c, 'support_request', :ref, 0, CURRENT_TIMESTAMP)
          ''', {
            'uid': toInt(r.colByName('employee_id')),
            't': 'Yêu cầu #$id đã được tiếp nhận',
            'c': 'Kỹ thuật viên IT đã tiếp nhận xử lý sự cố "${r.colByName('title')}".',
            'ref': id,
          });
        }
      } catch (_) {}
      return jsonResponse({'message': 'IT đã tiếp nhận ticket #$id'});
    } catch (e) {
      throw ApiHttpException(400, e.toString());
    }
  });

  app.put('/api/support-requests/<id>/reject', (Request req, String idStr) async {
    final id = int.tryParse(idStr) ?? 0;
    final body = await readJsonBody(req);
    final q = req.url.queryParameters;
    final effReason = (body['reason']?.toString().isNotEmpty ?? false)
        ? body['reason'].toString()
        : (q['reason'] ?? 'Không thể xử lý');
    final effItId = body['it_id'] ?? int.tryParse(q['it_id'] ?? '');
    final effIsAdmin = body['is_admin'] == true || q['is_admin'] == 'true';

    try {
      if (effIsAdmin || effItId == null) {
        await db.execute(
            "UPDATE SupportRequests SET status = 'rejected', feedback = :r WHERE request_id = :id",
            {'id': id, 'r': effReason});
        try {
          final empRes = await db.execute(
              'SELECT employee_id, title FROM SupportRequests WHERE request_id = :id',
              {'id': id});
          if (empRes.rows.isNotEmpty) {
            final r = empRes.rows.first;
            await db.execute('''
              INSERT INTO Notifications (user_id, title, content, type, reference_id, is_read, created_at)
              VALUES (:uid, :t, :c, 'support_request', :ref, 0, CURRENT_TIMESTAMP)
            ''', {
              'uid': toInt(r.colByName('employee_id')),
              't': 'Yêu cầu #$id bị từ chối',
              'c': 'Quản trị viên đã từ chối yêu cầu "${r.colByName('title')}". Lý do: $effReason',
              'ref': id,
            });
          }
        } catch (_) {}
        return jsonResponse({'message': 'Admin đã từ chối ticket #$id'});
      } else {
        final itTag = '$effItId,';
        await db.execute('''
          UPDATE SupportRequests
          SET declined_it_ids = IF(declined_it_ids LIKE :check_tag, declined_it_ids, CONCAT(IFNULL(declined_it_ids, ''), :it_str))
          WHERE request_id = :id
        ''', {'id': id, 'check_tag': '%$itTag%', 'it_str': itTag});
        return jsonResponse({
          'message':
              'Kỹ thuật viên #$effItId đã từ chối tiếp nhận ticket #$id. Yêu cầu vẫn ở trạng thái chờ cho IT khác.',
        });
      }
    } catch (e) {
      throw ApiHttpException(400, e.toString());
    }
  });

  app.put('/api/support-requests/<id>/cancel', (Request req, String idStr) async {
    final id = int.tryParse(idStr) ?? 0;
    try {
      await db.execute(
          "UPDATE SupportRequests SET status = 'cancelled' WHERE request_id = :id",
          {'id': id});
      return jsonResponse({'message': 'Đã hủy ticket #$id'});
    } catch (e) {
      throw ApiHttpException(400, e.toString());
    }
  });

  app.put('/api/support-requests/<id>/complete', (Request req, String idStr) async {
    final id = int.tryParse(idStr) ?? 0;
    try {
      await db.execute('''
        UPDATE SupportRequests
        SET status = 'completed', completed_at = CURRENT_TIMESTAMP
        WHERE request_id = :id
      ''', {'id': id});
      try {
        await db.execute('''
          UPDATE RemoteSessions
          SET end_time = CURRENT_TIMESTAMP,
              duration_seconds = TIMESTAMPDIFF(SECOND, start_time, CURRENT_TIMESTAMP),
              status = 'ended'
          WHERE request_id = :id AND status = 'started'
        ''', {'id': id});
      } catch (_) {}
      try {
        final empRes = await db.execute(
            'SELECT employee_id, title FROM SupportRequests WHERE request_id = :id',
            {'id': id});
        if (empRes.rows.isNotEmpty) {
          final r = empRes.rows.first;
          await db.execute('''
            INSERT INTO Notifications (user_id, title, content, type, reference_id, is_read, created_at)
            VALUES (:uid, :t, :c, 'session_ended', :ref, 0, CURRENT_TIMESTAMP)
          ''', {
            'uid': toInt(r.colByName('employee_id')),
            't': 'Phiên hỗ trợ #$id hoàn tất',
            'c': 'Yêu cầu "${r.colByName('title')}" đã được IT xử lý xong. Vui lòng đánh giá chất lượng phục vụ 1-5 sao.',
            'ref': id,
          });
        }
      } catch (_) {}
      return jsonResponse({'message': 'Đã hoàn thành ticket #$id. Đang chờ nhân viên đánh giá.'});
    } catch (e) {
      throw ApiHttpException(400, e.toString());
    }
  });

  app.post('/api/support-requests/<id>/rate', (Request req, String idStr) async {
    final id = int.tryParse(idStr) ?? 0;
    final body = await readJsonBody(req);
    final rating = body['rating'] is int
        ? body['rating'] as int
        : (int.tryParse('${body['rating']}') ?? 0);
    if (rating < 1 || rating > 5) {
      throw ApiHttpException(400, 'Đánh giá sao phải từ 1 đến 5');
    }
    try {
      await db.execute(
          'UPDATE SupportRequests SET rating = :r, feedback = :f WHERE request_id = :id',
          {'id': id, 'r': rating, 'f': body['feedback'] ?? ''});
      return jsonResponse({'message': 'Cảm ơn bạn đã đánh giá chất lượng dịch vụ hỗ trợ'});
    } catch (e) {
      throw ApiHttpException(400, e.toString());
    }
  });

  // --- PERMISSIONS ---
  app.get('/api/permissions', (Request req) async {
    try {
      final res = await db.execute('''
        SELECT p.permission_id, p.user_id, u.full_name AS it_name, p.device_id, d.device_name, d.rustdesk_id,
               p.permission_type, p.granted_at, p.expires_at, p.revoked_at, p.status, p.notes
        FROM Permissions p
        LEFT JOIN Users u ON p.user_id = u.user_id
        LEFT JOIN Devices d ON p.device_id = d.device_id
        WHERE p.deleted_at IS NULL
        ORDER BY p.permission_id DESC
      ''');
      final now = DateTime.now();
      return jsonResponse({
        'data': res.rows.map((r) {
          final expStr = r.colByName('expires_at');
          final revStr = r.colByName('revoked_at');
          final st = toInt(r.colByName('status')) ?? 0;
          final expDt = expStr != null ? DateTime.tryParse(expStr.replaceFirst(' ', 'T')) : null;
          final isExpired = expDt != null && expDt.isBefore(now);
          final isValid = (st == 1) && !isExpired && (revStr == null);
          return {
            'permission_id': toInt(r.colByName('permission_id')),
            'user_id': toInt(r.colByName('user_id')),
            'it_name': r.colByName('it_name'),
            'device_id': toInt(r.colByName('device_id')),
            'device_name': r.colByName('device_name'),
            'rustdesk_id': r.colByName('rustdesk_id'),
            'permission_type': r.colByName('permission_type'),
            'granted_at': r.colByName('granted_at'),
            'expires_at': expStr,
            'revoked_at': revStr,
            'status': st,
            'is_valid': isValid,
            'notes': r.colByName('notes'),
          };
        }).toList(),
      });
    } catch (e) {
      return jsonResponse({'data': [], 'error': e.toString()});
    }
  });

  app.post('/api/permissions', (Request req) async {
    await requireAdmin(req, db);
    final body = await readJsonBody(req);
    final userId = body['user_id'];
    final deviceId = body['device_id'];
    final hours = body['hours'] is int
        ? body['hours'] as int
        : (int.tryParse('${body['hours'] ?? 24}') ?? 24);
    try {
      await db.execute('''
        INSERT INTO Permissions (user_id, device_id, granted_by, permission_type, granted_at, expires_at, status, notes)
        VALUES (:uid, :did, 1, :ptype, CURRENT_TIMESTAMP, DATE_ADD(CURRENT_TIMESTAMP, INTERVAL :hrs HOUR), 1, :notes)
      ''', {
        'uid': userId,
        'did': deviceId,
        'ptype': body['permission_type'] ?? 'control',
        'hrs': hours,
        'notes': body['notes'] ?? '',
      });
      try {
        final devRes = await db.execute(
            'SELECT device_name FROM Devices WHERE device_id = :did', {'did': deviceId});
        final dname = devRes.rows.isNotEmpty
            ? (devRes.rows.first.colByName('device_name') ?? 'Thiết bị #$deviceId')
            : 'Thiết bị #$deviceId';
        await db.execute('''
          INSERT INTO Notifications (user_id, title, content, type, reference_id, is_read, created_at)
          VALUES (:uid, :t, :c, 'permission_granted', :ref, 0, CURRENT_TIMESTAMP)
        ''', {
          'uid': userId,
          't': 'Đã được cấp quyền $hours giờ',
          'c': 'Admin đã cấp quyền điều khiển máy "$dname" cho bạn (hiệu lực $hours giờ).',
          'ref': deviceId,
        });
      } catch (_) {}
      return jsonResponse({'message': 'Đã cấp quyền $hours giờ thành công'});
    } catch (e) {
      throw ApiHttpException(400, e.toString());
    }
  });

  app.put('/api/permissions/<id>/revoke', (Request req, String idStr) async {
    await requireAdmin(req, db);
    final id = int.tryParse(idStr) ?? 0;
    try {
      final pRes = await db.execute(
          'SELECT user_id, device_id FROM Permissions WHERE permission_id = :id', {'id': id});
      await db.execute(
          'UPDATE Permissions SET status = 0, revoked_at = CURRENT_TIMESTAMP WHERE permission_id = :id',
          {'id': id});
      if (pRes.rows.isNotEmpty) {
        final itUid = toInt(pRes.rows.first.colByName('user_id'));
        final devId = toInt(pRes.rows.first.colByName('device_id'));
        try {
          await db.execute('''
            INSERT INTO Notifications (user_id, title, content, type, reference_id, is_read, created_at)
            VALUES (:uid, :t, :c, 'permission_revoked', :ref, 0, CURRENT_TIMESTAMP)
          ''', {
            'uid': itUid,
            't': 'Quyền truy cập đã bị thu hồi',
            'c': 'Admin đã thu hồi quyền điều khiển thiết bị ID #$devId của bạn.',
            'ref': devId,
          });
        } catch (_) {}
      }
      return jsonResponse({'message': 'Đã thu hồi quyền #$id thành công'});
    } catch (e) {
      throw ApiHttpException(400, e.toString());
    }
  });

  app.post('/api/permissions/reject', (Request req) async {
    final currentUser = await getCurrentUser(req, db);
    final body = await readJsonBody(req);
    final nid = body['notification_id'];
    final itUid = body['it_user_id'];
    final devId = body['device_id'];
    final reason = body['reason'] ?? 'Admin không phê duyệt yêu cầu vào lúc này.';
    try {
      await db.execute(
          'UPDATE Notifications SET is_read = 1, read_at = CURRENT_TIMESTAMP WHERE notification_id = :nid',
          {'nid': nid});
      final devRes = await db.execute(
          'SELECT device_name FROM Devices WHERE device_id = :did', {'did': devId});
      final dname = devRes.rows.isNotEmpty
          ? (devRes.rows.first.colByName('device_name') ?? 'Thiết bị #$devId')
          : 'Thiết bị #$devId';
      await db.execute('''
        INSERT INTO Notifications (user_id, title, content, type, reference_id, is_read, created_at)
        VALUES (:uid, :t, :c, 'permission_rejected', :ref, 0, CURRENT_TIMESTAMP)
      ''', {
        'uid': itUid,
        't': 'Yêu cầu quyền máy $dname bị từ chối',
        'c': 'Admin đã từ chối yêu cầu cấp quyền điều khiển máy $dname. Lý do: $reason',
        'ref': devId,
      });
      try {
        await db.execute('''
          INSERT INTO ActivityLogs (user_id, device_id, action, description, ip_address, target_type, status)
          VALUES (:uid, :did, 'PERMISSION_REJECTED', :desc, '127.0.0.1', 'PERMISSION', 'success')
        ''', {
          'uid': currentUser['user_id'] ?? 1,
          'did': devId,
          'desc': 'Admin từ chối cấp quyền điều khiển máy $dname cho IT #$itUid',
        });
      } catch (_) {}
      return jsonResponse({'message': 'Đã từ chối yêu cầu cấp quyền và gửi thông báo tới IT thành công'});
    } catch (e) {
      throw ApiHttpException(400, e.toString());
    }
  });

  // --- TOFU CREDENTIALS ---
  app.get('/api/devices/<id>/credential-status', (Request req, String idStr) async {
    final did = int.tryParse(idStr) ?? 0;
    final uid = int.tryParse(req.url.queryParameters['user_id'] ?? '0') ?? 0;
    final res = await db.execute(
      'SELECT credential_id FROM TrustedCredentials WHERE it_user_id = :uid AND device_id = :did',
      {'uid': uid, 'did': did},
    );
    return jsonResponse({'has_credential': res.rows.isNotEmpty});
  });

  app.post('/api/devices/<id>/credential', (Request req, String idStr) async {
    final did = int.tryParse(idStr) ?? 0;
    final body = await readJsonBody(req);
    final uid = body['user_id'] is int
        ? body['user_id'] as int
        : (int.tryParse('${body['user_id'] ?? 0}') ?? 0);
    final pwd = (body['password'] ?? '').toString().trim();
    if (pwd.isEmpty) {
      throw ApiHttpException(400, 'Mật khẩu không được để trống');
    }
    final enc = encryptDevicePassword(pwd);
    final existing = await db.execute(
      'SELECT credential_id FROM TrustedCredentials WHERE it_user_id = :uid AND device_id = :did',
      {'uid': uid, 'did': did},
    );
    if (existing.rows.isNotEmpty) {
      await db.execute(
        'UPDATE TrustedCredentials SET encrypted_password = :enc, updated_at = CURRENT_TIMESTAMP WHERE credential_id = :cid',
        {'enc': enc, 'cid': toInt(existing.rows.first.colByName('credential_id'))},
      );
    } else {
      await db.execute(
        'INSERT INTO TrustedCredentials (it_user_id, device_id, encrypted_password) VALUES (:uid, :did, :enc)',
        {'uid': uid, 'did': did, 'enc': enc},
      );
    }
    return jsonResponse({'message': 'Đã mã hóa và ghi nhớ thông tin xác thực máy đích cho các lần kết nối sau'});
  });

  app.delete('/api/devices/<id>/credential', (Request req, String idStr) async {
    final did = int.tryParse(idStr) ?? 0;
    final uid = int.tryParse(req.url.queryParameters['user_id'] ?? '0') ?? 0;
    await db.execute(
      'DELETE FROM TrustedCredentials WHERE it_user_id = :uid AND device_id = :did',
      {'uid': uid, 'did': did},
    );
    return jsonResponse({'message': 'Đã xóa mật khẩu đã lưu của thiết bị'});
  });

  app.post('/api/devices/sync-permanent-password', (Request req) async {
    await getCurrentUser(req, db);
    final body = await readJsonBody(req);
    final cleanRid = (body['rustdesk_id'] ?? '').toString().replaceAll(' ', '').trim();
    final pwd = (body['permanent_password'] ?? '').toString().trim();
    if (cleanRid.isEmpty || pwd.isEmpty) {
      throw ApiHttpException(400, 'Thiếu rustdesk_id hoặc permanent_password');
    }
    final enc = encryptDevicePassword(pwd);
    final devRes = await db.execute(
      "SELECT device_id FROM Devices WHERE REPLACE(rustdesk_id, ' ', '') = :rid AND deleted_at IS NULL",
      {'rid': cleanRid},
    );
    if (devRes.rows.isEmpty) {
      return jsonResponse({'synced': false, 'message': 'Thiết bị chưa được đăng ký trong Devices'});
    }
    for (final row in devRes.rows) {
      final did = toInt(row.colByName('device_id'));
      if (did == null) continue;
      await db.execute(
        'UPDATE Devices SET encrypted_permanent_password = :enc, updated_at = CURRENT_TIMESTAMP WHERE device_id = :did',
        {'enc': enc, 'did': did},
      );
      await db.execute(
        'UPDATE TrustedCredentials SET encrypted_password = :enc, updated_at = CURRENT_TIMESTAMP WHERE device_id = :did',
        {'enc': enc, 'did': did},
      );
    }
    return jsonResponse({'synced': true, 'message': 'Đã đồng bộ mật khẩu cố định của thiết bị lên hệ thống'});
  });

  // --- PERMISSION GUARD CHECK ---
  Future<Response> handlePermissionCheck(Request req) async {
    final q = req.url.queryParameters;
    int effUserId = int.tryParse(q['user_id'] ?? '0') ?? 0;
    int targetDeviceId = int.tryParse(q['device_id'] ?? '0') ?? 0;
    final rustdeskId = q['rustdesk_id'] ?? '';
    final token = q['token'] ?? '';

    if (token.startsWith('vynex_token_')) {
      final parts = token.split('_');
      if (parts.length >= 4) {
        if (targetDeviceId == 0) targetDeviceId = int.tryParse(parts[2]) ?? 0;
        if (effUserId == 0) effUserId = int.tryParse(parts[3]) ?? 0;
      }
    }

    if (targetDeviceId == 0 && rustdeskId.isNotEmpty) {
      final cleanRid = rustdeskId.replaceAll(' ', '').trim();
      final devRes = await db.execute(
        "SELECT device_id FROM Devices WHERE REPLACE(rustdesk_id, ' ', '') = :rid",
        {'rid': cleanRid},
      );
      if (devRes.rows.isNotEmpty) {
        targetDeviceId = toInt(devRes.rows.first.colByName('device_id')) ?? 0;
      }
    }

    if (targetDeviceId > 0) {
      final ownerRes = await db.execute(
          'SELECT user_id FROM Devices WHERE device_id = :did', {'did': targetDeviceId});
      if (ownerRes.rows.isNotEmpty &&
          toInt(ownerRes.rows.first.colByName('user_id')) == 1 &&
          effUserId != 1) {
        return jsonResponse({
          'allowed': false,
          'permission_type': null,
          'expires_at': null,
          'has_saved_password': false,
          'saved_password': null,
          'reason':
              'CHÍNH SÁCH BẢO MẬT: Máy tính Quản trị viên (Admin) được bảo vệ tối cao (Unidirectional Guard). Không một máy tính hoặc tài khoản nào khác được phép điều khiển máy của Admin!',
        });
      }
    }

    if (effUserId == 1) {
      await _autoTrackSession(db, 1, targetDeviceId);
      final savedPwd = await _getSavedDevicePassword(db, 1, targetDeviceId);
      return jsonResponse({
        'allowed': true,
        'permission_type': 'full',
        'has_saved_password': savedPwd != null,
        'saved_password': savedPwd,
        'reason': 'Admin có toàn quyền quản trị hệ thống',
      });
    }

    if (effUserId > 0 && targetDeviceId > 0) {
      final permRes = await db.execute('''
        SELECT permission_id, permission_type, expires_at
        FROM Permissions
        WHERE user_id = :uid AND device_id = :did AND status = 1 AND revoked_at IS NULL
          AND (expires_at IS NULL OR expires_at > CURRENT_TIMESTAMP)
        ORDER BY permission_id DESC LIMIT 1
      ''', {'uid': effUserId, 'did': targetDeviceId});
      if (permRes.rows.isNotEmpty) {
        final r = permRes.rows.first;
        await _autoTrackSession(db, effUserId, targetDeviceId);
        final savedPwd = await _getSavedDevicePassword(db, effUserId, targetDeviceId);
        return jsonResponse({
          'allowed': true,
          'permission_type': r.colByName('permission_type') ?? 'control',
          'expires_at': r.colByName('expires_at'),
          'has_saved_password': savedPwd != null,
          'saved_password': savedPwd,
          'reason': 'Đã được cấp quyền hợp lệ (Permission #${r.colByName('permission_id')})',
        });
      }
    }

    return jsonResponse({
      'allowed': false,
      'permission_type': null,
      'expires_at': null,
      'has_saved_password': false,
      'saved_password': null,
      'reason':
          'IT (User #$effUserId) chưa được Admin cấp quyền điều khiển thiết bị #${targetDeviceId > 0 ? targetDeviceId : rustdeskId}.',
    });
  }

  app.get('/api/permissions/check', handlePermissionCheck);
  app.get('/api/permissions/verify', handlePermissionCheck);
  app.get('/api/permissions/verify-access', handlePermissionCheck);
}
