import 'dart:io';
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';
import 'db.dart';
import 'security.dart';

final int serverStartEpochSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;

void registerSessionsLogsPerfRoutes(Router app, Db db) {
  // --- SESSIONS ---
  app.get('/api/sessions', (Request req) async {
    try {
      final res = await db.execute('''
        SELECT rs.session_id, rs.request_id, rs.it_user_id, it.full_name AS it_name,
               rs.target_user_id, u.full_name AS target_name,
               rs.source_device_id, rs.target_device_id, d.device_name, d.rustdesk_id,
               rs.connection_type, rs.start_time, rs.end_time, rs.duration_seconds,
               rs.quality_score, rs.status, rs.notes
        FROM RemoteSessions rs
        LEFT JOIN Users it ON rs.it_user_id = it.user_id
        LEFT JOIN Users u ON rs.target_user_id = u.user_id
        LEFT JOIN Devices d ON rs.target_device_id = d.device_id
        ORDER BY rs.session_id DESC
      ''');
      return jsonResponse({
        'data': res.rows
            .map((r) => {
                  'session_id': toInt(r.colByName('session_id')),
                  'request_id': toInt(r.colByName('request_id')),
                  'it_user_id': toInt(r.colByName('it_user_id')),
                  'it_name': r.colByName('it_name'),
                  'target_user_id': toInt(r.colByName('target_user_id')),
                  'target_name': r.colByName('target_name'),
                  'source_device_id': toInt(r.colByName('source_device_id')),
                  'target_device_id': toInt(r.colByName('target_device_id')),
                  'device_name': r.colByName('device_name'),
                  'rustdesk_id': r.colByName('rustdesk_id'),
                  'connection_type': r.colByName('connection_type'),
                  'start_time': r.colByName('start_time'),
                  'end_time': r.colByName('end_time'),
                  'duration_seconds': toInt(r.colByName('duration_seconds')),
                  'quality_score': toInt(r.colByName('quality_score')),
                  'status': r.colByName('status'),
                  'notes': r.colByName('notes'),
                })
            .toList(),
      });
    } catch (e) {
      return jsonResponse({'data': [], 'error': e.toString()});
    }
  });

  app.post('/api/sessions', (Request req) async {
    final body = await readJsonBody(req);
    try {
      final tdev = body['target_device_id'] ?? body['device_id'] ?? 1;
      final itUid = body['it_user_id'] ?? body['user_id'] ?? 1;
      final tuid = body['target_user_id'] ?? 1;
      final sdev = body['source_device_id'] ?? 1;
      final ins = await db.execute('''
        INSERT INTO RemoteSessions (request_id, it_user_id, target_user_id, source_device_id, target_device_id, connection_type, start_time, status)
        VALUES (:rid, :it, :tu, :sd, :td, :ctype, CURRENT_TIMESTAMP, 'started')
      ''', {
        'rid': body['request_id'],
        'it': itUid,
        'tu': tuid,
        'sd': sdev,
        'td': tdev,
        'ctype': body['connection_type'] ?? 'direct',
      });
      return jsonResponse({
        'message': 'Đã bắt đầu phiên làm việc từ xa',
        'session_id': ins.lastInsertID.toInt(),
      });
    } catch (e) {
      throw ApiHttpException(400, e.toString());
    }
  });

  app.put('/api/sessions/<id>/end', (Request req, String idStr) async {
    final id = int.tryParse(idStr) ?? 0;
    final body = await readJsonBody(req);
    try {
      await db.execute('''
        UPDATE RemoteSessions
        SET end_time = CURRENT_TIMESTAMP,
            duration_seconds = TIMESTAMPDIFF(SECOND, start_time, CURRENT_TIMESTAMP),
            quality_score = :qs,
            notes = :notes,
            status = 'ended'
        WHERE session_id = :id
      ''', {
        'id': id,
        'qs': body['quality_score'] ?? 5,
        'notes': body['notes'] ?? '',
      });
      return jsonResponse({'message': 'Đã kết thúc phiên #$id'});
    } catch (e) {
      throw ApiHttpException(400, e.toString());
    }
  });

  app.post('/api/sessions/end-auto', (Request req) async {
    final q = req.url.queryParameters;
    final itUserId = int.tryParse(q['it_user_id'] ?? '0') ?? 0;
    int deviceId = int.tryParse(q['device_id'] ?? '0') ?? 0;
    final rustdeskId = q['rustdesk_id'] ?? '';
    try {
      if (deviceId == 0 && rustdeskId.isNotEmpty) {
        final cleanRid = rustdeskId.replaceAll(' ', '').trim();
        final row = await db.execute(
          "SELECT device_id FROM Devices WHERE REPLACE(rustdesk_id, ' ', '') = :rid",
          {'rid': cleanRid},
        );
        if (row.rows.isNotEmpty) {
          deviceId = toInt(row.rows.first.colByName('device_id')) ?? 0;
        }
      }
      if (itUserId > 0 && deviceId > 0) {
        await db.execute('''
          UPDATE RemoteSessions
          SET end_time = CURRENT_TIMESTAMP,
              duration_seconds = TIMESTAMPDIFF(SECOND, start_time, CURRENT_TIMESTAMP),
              status = 'ended'
          WHERE it_user_id = :it_uid AND target_device_id = :did
            AND notes LIKE 'Auto-tracked%' AND end_time IS NULL
        ''', {'it_uid': itUserId, 'did': deviceId});
      } else if (deviceId > 0) {
        await db.execute('''
          UPDATE RemoteSessions
          SET end_time = CURRENT_TIMESTAMP,
              duration_seconds = TIMESTAMPDIFF(SECOND, start_time, CURRENT_TIMESTAMP),
              status = 'ended'
          WHERE target_device_id = :did
            AND notes LIKE 'Auto-tracked%' AND end_time IS NULL
        ''', {'did': deviceId});
      }
      return jsonResponse({'message': 'Đã tự động đóng phiên kết nối'});
    } catch (e) {
      return jsonResponse({'message': e.toString()});
    }
  });

  // --- NOTIFICATIONS ---
  app.get('/api/notifications', (Request req) async {
    final q = req.url.queryParameters;
    final userId = int.tryParse(q['user_id'] ?? '');
    String normRole = (q['role'] ?? '').toLowerCase();
    try {
      if (userId != null && normRole.isEmpty) {
        final uRes = await db.execute(
            'SELECT role_id FROM Users WHERE user_id = :uid', {'uid': userId});
        if (uRes.rows.isNotEmpty) {
          final rid = toInt(uRes.rows.first.colByName('role_id')) ?? 3;
          normRole = rid == 1 ? 'admin' : (rid == 2 ? 'it' : 'employee');
        }
      }

      late final dynamic res;
      if (normRole == 'admin' || (userId == 1 && normRole.isEmpty)) {
        res = await db.execute('''
          SELECT notification_id, user_id, title, content, type, reference_id, is_read, created_at
          FROM Notifications
          ORDER BY notification_id DESC
        ''');
      } else if (normRole == 'it' || normRole == 'it_staff') {
        res = await db.execute('''
          SELECT notification_id, user_id, title, content, type, reference_id, is_read, created_at
          FROM Notifications
          WHERE type IN ('support_request', 'session_started', 'session_ended')
             OR (type IN ('permission_granted', 'permission_revoked', 'permission_request', 'permission_rejected') AND (:uid = 0 OR user_id = :uid))
             OR (:uid != 0 AND user_id = :uid)
          ORDER BY notification_id DESC
        ''', {'uid': userId ?? 0});
      } else {
        res = await db.execute('''
          SELECT notification_id, user_id, title, content, type, reference_id, is_read, created_at
          FROM Notifications
          WHERE user_id = :uid
          ORDER BY notification_id DESC
        ''', {'uid': userId ?? 0});
      }

      return jsonResponse({
        'data': res.rows
            .map((r) => {
                  'notification_id': toInt(r.colByName('notification_id')),
                  'user_id': toInt(r.colByName('user_id')),
                  'title': r.colByName('title'),
                  'content': r.colByName('content'),
                  'type': r.colByName('type'),
                  'reference_id': toInt(r.colByName('reference_id')),
                  'is_read': (toInt(r.colByName('is_read')) ?? 0) != 0,
                  'created_at': r.colByName('created_at'),
                })
            .toList(),
      });
    } catch (e) {
      return jsonResponse({'data': [], 'error': e.toString()});
    }
  });

  app.post('/api/notifications', (Request req) async {
    final body = await readJsonBody(req);
    try {
      await db.execute('''
        INSERT INTO Notifications (user_id, title, content, type, reference_id, is_read, created_at)
        VALUES (:uid, :t, :c, :type, :ref, 0, CURRENT_TIMESTAMP)
      ''', {
        'uid': body['user_id'],
        't': body['title'],
        'c': body['content'],
        'type': body['type'] ?? 'system',
        'ref': body['reference_id'],
      });
      return jsonResponse({'message': 'Tạo thông báo thành công'});
    } catch (e) {
      throw ApiHttpException(400, e.toString());
    }
  });

  app.put('/api/notifications/<id>/read', (Request req, String idStr) async {
    final id = int.tryParse(idStr) ?? 0;
    try {
      await db.execute(
          'UPDATE Notifications SET is_read = 1, read_at = CURRENT_TIMESTAMP WHERE notification_id = :id',
          {'id': id});
      return jsonResponse({'message': 'Đã đánh dấu đọc thông báo #$id'});
    } catch (e) {
      throw ApiHttpException(400, e.toString());
    }
  });

  app.put('/api/notifications/read-all', (Request req) async {
    final uid = int.tryParse(req.url.queryParameters['user_id'] ?? '');
    try {
      if (uid != null) {
        await db.execute(
            'UPDATE Notifications SET is_read = 1, read_at = CURRENT_TIMESTAMP WHERE user_id = :uid AND is_read = 0',
            {'uid': uid});
      } else {
        await db.execute(
            'UPDATE Notifications SET is_read = 1, read_at = CURRENT_TIMESTAMP WHERE is_read = 0');
      }
      return jsonResponse({'message': 'Đã đánh dấu đọc toàn bộ thông báo'});
    } catch (e) {
      throw ApiHttpException(400, e.toString());
    }
  });

  // --- ACTIVITY LOGS ---
  app.get('/api/activity-logs', (Request req) async {
    try {
      final res = await db.execute('''
        SELECT l.log_id, l.user_id, u.full_name AS user_name, l.device_id,
               l.action, l.description, l.ip_address, l.target_type, l.status, l.created_at
        FROM ActivityLogs l
        LEFT JOIN Users u ON l.user_id = u.user_id
        ORDER BY l.log_id DESC
        LIMIT 150
      ''');
      return jsonResponse({
        'data': res.rows
            .map((r) => {
                  'log_id': toInt(r.colByName('log_id')),
                  'user_id': toInt(r.colByName('user_id')),
                  'user_name': r.colByName('user_name') ?? 'User #${r.colByName('user_id')}',
                  'device_id': toInt(r.colByName('device_id')),
                  'action': r.colByName('action'),
                  'description': r.colByName('description') ?? '',
                  'ip_address': r.colByName('ip_address') ?? '127.0.0.1',
                  'target_type': r.colByName('target_type'),
                  'status': r.colByName('status') ?? 'success',
                  'created_at': r.colByName('created_at'),
                })
            .toList(),
      });
    } catch (e) {
      return jsonResponse({'data': [], 'error': e.toString()});
    }
  });

  app.post('/api/activity-logs', (Request req) async {
    final body = await readJsonBody(req);
    try {
      await db.execute('''
        INSERT INTO ActivityLogs (user_id, device_id, action, description, ip_address, target_type, status, created_at)
        VALUES (:uid, :did, :action, :desc, :ip, :ttype, :status, CURRENT_TIMESTAMP)
      ''', {
        'uid': body['user_id'] ?? 1,
        'did': body['device_id'],
        'action': body['action'],
        'desc': body['description'],
        'ip': body['ip_address'] ?? '127.0.0.1',
        'ttype': body['target_type'] ?? 'SYSTEM',
        'status': body['status'] ?? 'success',
      });
      return jsonResponse({'message': 'Đã ghi nhận nhật ký hành động'});
    } catch (e) {
      throw ApiHttpException(400, e.toString());
    }
  });

  // --- SYSTEM PERFORMANCE ---
  app.get('/api/system/performance', (Request req) async {
    final currentUser = await getCurrentUser(req, db);
    if (![1, 2].contains(currentUser['role_id']) &&
        !['admin', 'it'].contains(currentUser['role_name'])) {
      throw ApiHttpException(403, 'Chỉ Admin hoặc IT mới có quyền xem thông số hiệu năng.');
    }

    final sw = Stopwatch()..start();
    await db.execute('SELECT 1');
    sw.stop();
    final dbLatencyMs = (sw.elapsedMicroseconds / 1000.0);

    Future<int> safeCount(String sql) async {
      try {
        final r = await db.execute(sql);
        return toInt(r.rows.first.colAt(0)) ?? 0;
      } catch (_) {
        return 0;
      }
    }

    final usersTotal = await safeCount('SELECT COUNT(*) FROM Users WHERE deleted_at IS NULL');
    final devicesTotal = await safeCount('SELECT COUNT(*) FROM Devices WHERE deleted_at IS NULL');
    final devicesOnline = await safeCount(
        "SELECT COUNT(*) FROM Devices WHERE deleted_at IS NULL AND status = 'online'");
    final activeSessions = await safeCount(
        "SELECT COUNT(*) FROM RemoteSessions WHERE end_time IS NULL OR status = 'active'");
    final activeRelaySessions = await safeCount(
        "SELECT COUNT(*) FROM RemoteSessions WHERE (end_time IS NULL OR status = 'active') AND LOWER(COALESCE(connection_type, '')) LIKE '%relay%'");
    final activeNatSessions =
        activeSessions > activeRelaySessions ? (activeSessions - activeRelaySessions) : 0;
    final activePermissions = await safeCount(
        'SELECT COUNT(*) FROM Permissions WHERE status = 1 AND revoked_at IS NULL AND (expires_at IS NULL OR expires_at > NOW())');
    final pendingTickets =
        await safeCount("SELECT COUNT(*) FROM SupportRequests WHERE status = 'pending'");

    double wgMbps = 0.0;
    double hostMbps = 0.0;
    int activeWgPeers = devicesOnline;
    try {
      final mRes = await db.execute(
          'SELECT wg_mbps, host_mbps, active_wg_peers FROM SystemMetrics WHERE id = 1');
      if (mRes.rows.isNotEmpty) {
        final r = mRes.rows.first;
        wgMbps = double.parse(toDouble(r.colByName('wg_mbps')).toStringAsFixed(2));
        hostMbps = double.parse(toDouble(r.colByName('host_mbps')).toStringAsFixed(2));
        activeWgPeers = toInt(r.colByName('active_wg_peers')) ?? devicesOnline;
      }
    } catch (_) {}

    const double vpsBandwidthMbps = 100.0;
    final usedMbps = double.parse((wgMbps > hostMbps ? wgMbps : hostMbps).toStringAsFixed(2));
    final freeMbps = double.parse(
        ((vpsBandwidthMbps - usedMbps) < 0 ? 0.0 : (vpsBandwidthMbps - usedMbps))
            .toStringAsFixed(2));

    double relayCostMbps = 4.0;
    double natCostMbps = 2.5;
    if (activeSessions > 0 && usedMbps >= 0.5) {
      final measuredAvg = usedMbps / activeSessions;
      if (activeRelaySessions > 0) {
        relayCostMbps = double.parse(measuredAvg.clamp(2.0, 8.0).toStringAsFixed(2));
      }
      if (activeNatSessions > 0) {
        natCostMbps = double.parse(measuredAvg.clamp(1.5, 6.0).toStringAsFixed(2));
      }
    }

    final remainingRelay = relayCostMbps > 0 ? (freeMbps ~/ relayCostMbps) : 0;
    final remainingNat = natCostMbps > 0 ? (freeMbps ~/ natCostMbps) : 0;

    double load1m = 0.0;
    try {
      final loadText = await File('/proc/loadavg').readAsString();
      load1m = double.parse(
          (double.tryParse(loadText.trim().split(' ').first) ?? 0.0).toStringAsFixed(2));
    } catch (_) {}

    double memTotalMb = 0.0;
    double memUsedMb = 0.0;
    double memPercent = 0.0;
    try {
      final memLines = await File('/proc/meminfo').readAsLines();
      final meminfo = <String, double>{};
      for (final line in memLines) {
        final parts = line.split(':');
        if (parts.length == 2) {
          final val = double.tryParse(parts[1].trim().split(RegExp(r'\s+')).first);
          if (val != null) meminfo[parts[0].trim()] = val;
        }
      }
      if (meminfo.containsKey('MemTotal') && meminfo.containsKey('MemAvailable')) {
        memTotalMb = double.parse((meminfo['MemTotal']! / 1024.0).toStringAsFixed(1));
        memUsedMb = double.parse(
            ((meminfo['MemTotal']! - meminfo['MemAvailable']!) / 1024.0).toStringAsFixed(1));
        if (memTotalMb > 0) {
          memPercent = double.parse(((memUsedMb / memTotalMb) * 100.0).toStringAsFixed(1));
        }
      }
    } catch (_) {}

    final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    return jsonResponse({
      'db_latency_ms': double.parse(dbLatencyMs.toStringAsFixed(2)),
      'uptime_seconds': nowSec - serverStartEpochSec,
      'cpu_load_1m': load1m,
      'cpu_cores': Platform.numberOfProcessors,
      'memory_used_mb': memUsedMb,
      'memory_total_mb': memTotalMb,
      'memory_percent': memPercent,
      'counts': {
        'users_total': usersTotal,
        'devices_total': devicesTotal,
        'devices_online': devicesOnline,
        'devices_offline': devicesTotal > devicesOnline ? (devicesTotal - devicesOnline) : 0,
        'active_sessions': activeSessions,
        'active_nat_sessions': activeNatSessions,
        'active_relay_sessions': activeRelaySessions,
        'active_permissions': activePermissions,
        'pending_tickets': pendingTickets,
      },
      'data_plane': {
        'vps_bandwidth_mbps': vpsBandwidthMbps,
        'wg_mbps': wgMbps,
        'host_mbps': hostMbps,
        'used_mbps': usedMbps,
        'free_mbps': freeMbps,
        'active_wg_peers': activeWgPeers,
        'relay_cost_mbps': relayCostMbps,
        'nat_cost_mbps': natCostMbps,
        'remaining_relay_sessions': remainingRelay,
        'remaining_nat_sessions': remainingNat,
      },
      'timestamp': DateTime.now().toIso8601String(),
    });
  });
}
