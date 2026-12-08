import 'dart:io';
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';
import 'db.dart';
import 'security.dart';
import 'wg_ipam.dart';

void registerOrgAndDeviceRoutes(Router app, Db db) {
  // --- CLIENT CONFIG (PUBLIC, FOR MANAGER -> VYNEX.EXE SYNC) ---
  app.get('/api/client-config', (Request req) async {
    final hbbsDataDir = Platform.environment['HBBS_DATA_DIR'] ?? '/hbbs-data';
    String pubKey = (Platform.environment['HBBS_PUBLIC_KEY'] ?? '').trim();
    if (pubKey.isEmpty) {
      final keyFile = File('$hbbsDataDir/id_ed25519.pub');
      if (await keyFile.exists()) {
        pubKey = (await keyFile.readAsString()).trim();
      }
    }

    final reqHostHeader = (req.headers['host'] ?? '').trim();
    final wgHost = wgEndpoint.split(':').first.trim();
    final idServer = (Platform.environment['VYNEX_ID_SERVER'] ?? '').trim().isNotEmpty
        ? Platform.environment['VYNEX_ID_SERVER']!.trim()
        : '10.13.13.1';
    final relayServer =
        (Platform.environment['VYNEX_RELAY_SERVER'] ?? '').trim().isNotEmpty
            ? Platform.environment['VYNEX_RELAY_SERVER']!.trim()
            : '$idServer:21117';
    final apiServer =
        (Platform.environment['VYNEX_API_SERVER'] ?? '').trim().isNotEmpty
            ? Platform.environment['VYNEX_API_SERVER']!.trim()
            : (reqHostHeader.isNotEmpty
                ? '${req.requestedUri.scheme}://$reqHostHeader'
                : 'http://$wgHost:8000');

    return jsonResponse({
      'id_server': idServer,
      'relay_server': relayServer,
      'api_server': apiServer,
      'key': pubKey,
      'wg_endpoint': wgEndpoint,
    });
  });

  // --- BRANCHES ---
  app.get('/api/branches', (Request req) async {
    try {
      final res = await db.execute('''
        SELECT b.branch_id, b.code, b.name, b.address, b.ip_subnet,
               (SELECT COUNT(*) FROM Users u WHERE u.branch_id = b.branch_id AND u.deleted_at IS NULL) AS member_count,
               (SELECT COUNT(*) FROM Devices dev WHERE dev.branch_id = b.branch_id AND dev.deleted_at IS NULL) AS device_count
        FROM Branches b
        ORDER BY b.branch_id ASC
      ''');
      return jsonResponse({
        'data': res.rows
            .map((r) => {
                  'branch_id': toInt(r.colByName('branch_id')),
                  'code': r.colByName('code'),
                  'name': r.colByName('name'),
                  'address': r.colByName('address'),
                  'ip_subnet': r.colByName('ip_subnet'),
                  'member_count': toInt(r.colByName('member_count')) ?? 0,
                  'device_count': toInt(r.colByName('device_count')) ?? 0,
                })
            .toList(),
      });
    } catch (e) {
      return jsonResponse({'data': [], 'error': e.toString()});
    }
  });

  app.post('/api/branches', (Request req) async {
    final body = await readJsonBody(req);
    try {
      await db.execute('''
        INSERT INTO Branches (code, name, address, ip_subnet)
        VALUES (:code, :name, :address, :ip_subnet)
      ''', {
        'code': (body['code'] ?? '').toString().trim().toUpperCase(),
        'name': (body['name'] ?? '').toString().trim(),
        'address': (body['address']?.toString().trim().isNotEmpty ?? false)
            ? body['address'].toString().trim()
            : null,
        'ip_subnet': (body['ip_subnet']?.toString().trim().isNotEmpty ?? false)
            ? body['ip_subnet'].toString().trim()
            : null,
      });
      return jsonResponse({'message': "Tạo trụ sở '${body['name']}' thành công"});
    } catch (e) {
      throw ApiHttpException(400, 'Không thể tạo trụ sở: $e');
    }
  });

  app.put('/api/branches/<id>', (Request req, String idStr) async {
    final id = int.tryParse(idStr) ?? 0;
    final body = await readJsonBody(req);
    try {
      final updates = <String>[];
      final params = <String, dynamic>{'id': id};
      if (body['code'] != null) {
        updates.add('code = :code');
        params['code'] = body['code'].toString().trim().toUpperCase();
      }
      if (body['name'] != null) {
        updates.add('name = :name');
        params['name'] = body['name'].toString().trim();
      }
      if (body.containsKey('address') && body['address'] != null) {
        updates.add('address = :address');
        final v = body['address'].toString().trim();
        params['address'] = v.isNotEmpty ? v : null;
      }
      if (body.containsKey('ip_subnet') && body['ip_subnet'] != null) {
        updates.add('ip_subnet = :ip_subnet');
        final v = body['ip_subnet'].toString().trim();
        params['ip_subnet'] = v.isNotEmpty ? v : null;
      }
      if (updates.isEmpty) {
        return jsonResponse({'message': 'Không có thông tin thay đổi'});
      }
      await db.execute('UPDATE Branches SET ${updates.join(', ')} WHERE branch_id = :id', params);
      return jsonResponse({'message': 'Cập nhật trụ sở ID $id thành công'});
    } catch (e) {
      throw ApiHttpException(400, 'Không thể cập nhật trụ sở: $e');
    }
  });

  app.delete('/api/branches/<id>', (Request req, String idStr) async {
    final id = int.tryParse(idStr) ?? 0;
    try {
      await db.execute('UPDATE Users SET branch_id = NULL WHERE branch_id = :id', {'id': id});
      await db.execute('UPDATE Devices SET branch_id = NULL WHERE branch_id = :id', {'id': id});
      await db.execute('DELETE FROM Branches WHERE branch_id = :id', {'id': id});
      return jsonResponse({'message': 'Đã xóa trụ sở ID $id'});
    } catch (e) {
      throw ApiHttpException(400, 'Không thể xóa trụ sở: $e');
    }
  });

  // --- DEPARTMENTS ---
  app.get('/api/departments', (Request req) async {
    try {
      final res = await db.execute('''
        SELECT d.department_id, d.name, d.description, d.manager_id, u.full_name AS manager_name,
               (SELECT COUNT(*) FROM Users u2 WHERE u2.department_id = d.department_id AND u2.deleted_at IS NULL) AS member_count,
               (SELECT COUNT(*) FROM Devices dev WHERE dev.department_id = d.department_id AND dev.deleted_at IS NULL) AS device_count
        FROM Departments d
        LEFT JOIN Users u ON d.manager_id = u.user_id
        WHERE d.deleted_at IS NULL
        ORDER BY d.department_id ASC
      ''');
      return jsonResponse({
        'data': res.rows
            .map((r) => {
                  'department_id': toInt(r.colByName('department_id')),
                  'name': r.colByName('name'),
                  'description': r.colByName('description'),
                  'manager_id': toInt(r.colByName('manager_id')),
                  'manager_name': r.colByName('manager_name') ?? 'Chưa chỉ định',
                  'member_count': toInt(r.colByName('member_count')) ?? 0,
                  'device_count': toInt(r.colByName('device_count')) ?? 0,
                })
            .toList(),
      });
    } catch (e) {
      return jsonResponse({'data': [], 'error': e.toString()});
    }
  });

  app.post('/api/departments', (Request req) async {
    final body = await readJsonBody(req);
    try {
      await db.execute(
          'INSERT INTO Departments (name, description, manager_id) VALUES (:name, :desc, :mgr)',
          {'name': body['name'], 'desc': body['description'], 'mgr': body['manager_id']});
      return jsonResponse({'message': 'Tạo phòng ban thành công'});
    } catch (e) {
      throw ApiHttpException(400, e.toString());
    }
  });

  app.put('/api/departments/<id>', (Request req, String idStr) async {
    final id = int.tryParse(idStr) ?? 0;
    final body = await readJsonBody(req);
    try {
      final updates = <String>[];
      final params = <String, dynamic>{'id': id};
      if (body['name'] != null) {
        updates.add('name = :name');
        params['name'] = body['name'];
      }
      if (body['description'] != null) {
        updates.add('description = :desc');
        params['desc'] = body['description'];
      }
      if (body['manager_id'] != null) {
        updates.add('manager_id = :mgr');
        params['mgr'] = body['manager_id'];
      }
      if (updates.isEmpty) {
        return jsonResponse({'message': 'Không có thông tin thay đổi'});
      }
      await db.execute(
          'UPDATE Departments SET ${updates.join(', ')} WHERE department_id = :id', params);
      return jsonResponse({'message': 'Cập nhật phòng ban ID $id thành công'});
    } catch (e) {
      throw ApiHttpException(400, e.toString());
    }
  });

  app.delete('/api/departments/<id>', (Request req, String idStr) async {
    final id = int.tryParse(idStr) ?? 0;
    try {
      await db.execute(
          'UPDATE Departments SET deleted_at = CURRENT_TIMESTAMP WHERE department_id = :id',
          {'id': id});
      return jsonResponse({'message': 'Đã xóa phòng ban ID $id'});
    } catch (e) {
      throw ApiHttpException(400, e.toString());
    }
  });

  // --- DEVICES & DYNAMIC VPN ---
  app.get('/api/devices', (Request req) async {
    try {
      final res = await db.execute('''
        SELECT d.device_id, d.device_name, d.rustdesk_id, d.ip_address, d.status,
               d.user_id, u.full_name AS owner_name, d.last_online,
               d.department_id, dep.name AS department_name, d.device_type,
               d.mac_address, d.os_name, d.last_heartbeat,
               d.branch_id, b.name AS branch_name
        FROM Devices d
        LEFT JOIN Users u ON d.user_id = u.user_id
        LEFT JOIN Departments dep ON d.department_id = dep.department_id
        LEFT JOIN Branches b ON d.branch_id = b.branch_id
        WHERE d.deleted_at IS NULL
      ''');
      return jsonResponse({
        'data': res.rows
            .map((r) => {
                  'device_id': toInt(r.colByName('device_id')),
                  'device_name': r.colByName('device_name'),
                  'rustdesk_id': r.colByName('rustdesk_id'),
                  'ip_address': r.colByName('ip_address'),
                  'status': r.colByName('status'),
                  'user_id': toInt(r.colByName('user_id')),
                  'user_name': r.colByName('owner_name'),
                  'last_online': r.colByName('last_online'),
                  'department_id': toInt(r.colByName('department_id')),
                  'department_name': r.colByName('department_name'),
                  'device_type': r.colByName('device_type') ?? 'desktop',
                  'mac_address': r.colByName('mac_address'),
                  'os_name': r.colByName('os_name') ?? 'Windows 11 Pro',
                  'last_heartbeat': r.colByName('last_heartbeat'),
                  'branch_id': toInt(r.colByName('branch_id')),
                  'branch_name': r.colByName('branch_name') ?? 'Chưa gán trụ sở',
                })
            .toList(),
      });
    } catch (e) {
      return jsonResponse({'data': [], 'error': e.toString()});
    }
  });

  app.post('/api/devices', (Request req) async {
    final body = await readJsonBody(req);
    try {
      final cleanRid = (body['rustdesk_id'] ?? '').toString().trim();
      final cleanRidNoSpace = cleanRid.replaceAll(' ', '');
      final rawBranch = body['branch_id'];
      final branchVal = (rawBranch == null || rawBranch == 0) ? null : rawBranch;
      final autoProvision = body['auto_provision_vpn'] == true;
      final dname = (body['device_name'] ?? '').toString();
      final osName = (body['os_name'] ?? 'Windows 11 Pro').toString();

      final existing = await db.execute(
        "SELECT device_id FROM Devices WHERE REPLACE(rustdesk_id, ' ', '') = :rid",
        {'rid': cleanRidNoSpace},
      );

      if (existing.rows.isNotEmpty) {
        final devId = toInt(existing.rows.first.colByName('device_id'))!;
        await db.execute('''
          UPDATE Devices
          SET user_id = :uid, device_name = :dname, rustdesk_id = :rid, ip_address = :ip,
              department_id = :dept, branch_id = :branch, device_type = :dtype, os_name = :os,
              status = 'online', deleted_at = NULL, updated_at = CURRENT_TIMESTAMP
          WHERE device_id = :did
        ''', {
          'did': devId,
          'uid': body['user_id'],
          'dname': dname,
          'rid': cleanRid,
          'ip': autoProvision ? null : body['ip_address'],
          'dept': body['department_id'],
          'branch': branchVal,
          'dtype': body['device_type'] ?? 'desktop',
          'os': osName,
        });
        final vpnPeer = autoProvision ? await provisionVpnPeerForDevice(db, devId, dname) : null;
        return jsonResponse({
          'message': "Cập nhật và kích hoạt thiết bị '$dname' (ID: $cleanRid) thành công",
          'device_id': devId,
          'vpn_peer': vpnPeer,
        });
      }

      final ins = await db.execute('''
        INSERT INTO Devices (user_id, device_name, rustdesk_id, ip_address, department_id, branch_id, device_type, os_name, status, last_online)
        VALUES (:uid, :dname, :rid, :ip, :dept, :branch, :dtype, :os, 'online', CURRENT_TIMESTAMP)
      ''', {
        'uid': body['user_id'],
        'dname': dname,
        'rid': cleanRid,
        'ip': autoProvision ? null : (body['ip_address'] ?? '10.13.13.2'),
        'dept': body['department_id'],
        'branch': branchVal,
        'dtype': body['device_type'] ?? 'desktop',
        'os': osName,
      });

      final devId = ins.lastInsertID.toInt();
      final vpnPeer =
          (autoProvision && devId > 0) ? await provisionVpnPeerForDevice(db, devId, dname) : null;
      return jsonResponse({
        'message': "Thêm thiết bị '$dname' (ID: $cleanRid) thành công",
        'device_id': devId,
        'vpn_peer': vpnPeer,
      });
    } catch (e) {
      throw ApiHttpException(400, e.toString());
    }
  });

  app.put('/api/devices/<id>', (Request req, String idStr) async {
    final id = int.tryParse(idStr) ?? 0;
    final body = await readJsonBody(req);
    try {
      final cleanRid = (body['rustdesk_id'] ?? '').toString().trim();
      final rawBranch = body['branch_id'];
      final branchVal = (rawBranch == null || rawBranch == 0) ? null : rawBranch;
      await db.execute('''
        UPDATE Devices
        SET user_id = :uid, device_name = :dname, rustdesk_id = :rid,
            ip_address = :ip, department_id = :dept, branch_id = :branch, device_type = :dtype,
            os_name = :os, updated_at = CURRENT_TIMESTAMP
        WHERE device_id = :did
      ''', {
        'did': id,
        'uid': body['user_id'],
        'dname': body['device_name'],
        'rid': cleanRid,
        'ip': body['ip_address'],
        'dept': body['department_id'],
        'branch': branchVal,
        'dtype': body['device_type'] ?? 'desktop',
        'os': body['os_name'] ?? 'Windows 11 Pro',
      });
      return jsonResponse({'message': 'Cập nhật thiết bị ID $id thành công'});
    } catch (e) {
      throw ApiHttpException(400, e.toString());
    }
  });

  app.delete('/api/devices/<id>', (Request req, String idStr) async {
    final id = int.tryParse(idStr) ?? 0;
    try {
      final peerRes = await db.execute(
          'SELECT peer_id, public_key FROM VpnPeers WHERE device_id = :id', {'id': id});
      if (peerRes.rows.isNotEmpty) {
        final r = peerRes.rows.first;
        await withWgLock(() => removePeerFromWg0(r.colByName('public_key')));
        await db.execute('DELETE FROM VpnPeers WHERE peer_id = :pid',
            {'pid': toInt(r.colByName('peer_id'))});
      }

      await db.execute('DELETE FROM Permissions WHERE device_id = :id', {'id': id});
      await db.execute(
          'DELETE FROM ConnectionRequests WHERE source_device_id = :id OR target_device_id = :id',
          {'id': id});
      await db.execute(
          'DELETE FROM RemoteSessions WHERE source_device_id = :id OR target_device_id = :id',
          {'id': id});
      await db.execute('UPDATE SupportRequests SET device_id = NULL WHERE device_id = :id', {'id': id});
      await db.execute('UPDATE ActivityLogs SET device_id = NULL WHERE device_id = :id', {'id': id});
      await db.execute('DELETE FROM Devices WHERE device_id = :id', {'id': id});
      return jsonResponse({'message': 'Đã xóa thiết bị ID $id và thu hồi Peer VPN thành công'});
    } catch (e) {
      throw ApiHttpException(400, e.toString());
    }
  });

  app.post('/api/devices/<id>/provision-vpn', (Request req, String idStr) async {
    await requireAdmin(req, db);
    final id = int.tryParse(idStr) ?? 0;
    final devRes = await db.execute(
        'SELECT device_id, device_name FROM Devices WHERE device_id = :id AND deleted_at IS NULL',
        {'id': id});
    if (devRes.rows.isEmpty) {
      throw ApiHttpException(404, 'Không tìm thấy thiết bị');
    }
    final r = devRes.rows.first;
    final vpn = await provisionVpnPeerForDevice(
        db, toInt(r.colByName('device_id'))!, r.colByName('device_name') ?? 'Device');
    return jsonResponse(vpn);
  });

  app.get('/api/vpn/peers', (Request req) async {
    await requireItOrAdmin(req, db);
    final res = await db.execute('''
      SELECT vp.peer_id, vp.device_id, d.device_name, vp.peer_name, vp.ip_address, vp.public_key, vp.status, vp.created_at
      FROM VpnPeers vp
      LEFT JOIN Devices d ON vp.device_id = d.device_id
      ORDER BY vp.peer_id ASC
    ''');
    return jsonResponse({
      'data': res.rows
          .map((r) => {
                'peer_id': toInt(r.colByName('peer_id')),
                'device_id': toInt(r.colByName('device_id')),
                'device_name': r.colByName('device_name'),
                'peer_name': r.colByName('peer_name'),
                'ip_address': r.colByName('ip_address'),
                'public_key': r.colByName('public_key'),
                'status': r.colByName('status'),
                'created_at': r.colByName('created_at'),
              })
          .toList(),
    });
  });
}
