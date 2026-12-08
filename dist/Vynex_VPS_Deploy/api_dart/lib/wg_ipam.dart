import 'dart:convert';
import 'dart:io';
import 'db.dart';
import 'security.dart';

final String wgConfigDir = Platform.environment['WG_CONFIG_DIR'] ?? '/wg-config';
final String wgConfPath = '$wgConfigDir/wg_confs/wg0.conf';
final String wgEndpoint = Platform.environment['WG_ENDPOINT'] ?? '34.87.182.49:51820';
final String wgAllowedSubnet = Platform.environment['WG_ALLOWED_SUBNET'] ?? '10.13.0.0/16';
const Set<String> reservedVpnIps = {'10.13.13.1', '10.13.13.2', '10.13.13.3'};

Future<void> _wgLockFuture = Future.value();

Future<T> withWgLock<T>(Future<T> Function() fn) {
  final next = _wgLockFuture.then((_) => fn(), onError: (_) => fn());
  _wgLockFuture = next.then((_) {}, onError: (_) {});
  return next;
}

Future<String> wgRun(List<String> args, {String? inputText}) async {
  final proc = await Process.start('wg', args);
  if (inputText != null) {
    proc.stdin.write(inputText);
  }
  await proc.stdin.close();
  final out = await utf8.decodeStream(proc.stdout);
  final err = await utf8.decodeStream(proc.stderr);
  final code = await proc.exitCode;
  if (code != 0) {
    throw ApiHttpException(500, err.trim().isNotEmpty ? err.trim() : 'wg command failed');
  }
  return out.trim();
}

Future<(Set<String>, String)> getWg0UsedIpsAndServerPub() async {
  final used = <String>{};
  String serverPub = '';
  final f = File(wgConfPath);
  if (!await f.exists()) return (used, serverPub);

  final content = await f.readAsString();
  final mPriv = RegExp(r'^PrivateKey\s*=\s*([^\s]+)', multiLine: true).firstMatch(content);
  if (mPriv != null) {
    serverPub = await wgRun(['pubkey'], inputText: '${mPriv.group(1)}\n');
  }
  for (final m in RegExp(r'^AllowedIPs\s*=\s*([^\s]+)', multiLine: true).allMatches(content)) {
    for (final part in m.group(1)!.split(',')) {
      final ip = part.trim().split('/').first;
      if (ip.isNotEmpty) used.add(ip);
    }
  }
  return (used, serverPub);
}

Future<String> allocateNextVpnIp(Db db, [Set<String>? extraUsed]) async {
  final used = <String>{...reservedVpnIps, ...?extraUsed};

  final vpRows = await db.execute('SELECT ip_address FROM VpnPeers');
  for (final r in vpRows.rows) {
    final ip = r.colByName('ip_address')?.split('/').first.trim();
    if (ip != null && ip.isNotEmpty) used.add(ip);
  }

  final devRows = await db.execute(
      'SELECT ip_address FROM Devices WHERE deleted_at IS NULL AND ip_address IS NOT NULL');
  for (final r in devRows.rows) {
    final ip = r.colByName('ip_address')?.split('/').first.trim();
    if (ip != null && ip.isNotEmpty) used.add(ip);
  }

  for (int oct3 = 13; oct3 < 255; oct3++) {
    for (int oct4 = 2; oct4 < 255; oct4++) {
      final candidate = '10.13.$oct3.$oct4';
      if (!used.contains(candidate)) return candidate;
    }
  }
  throw ApiHttpException(500, 'Đã hết dải IP VPN 10.13.0.0/16');
}

Future<void> removePeerFromWg0(String? pubKey) async {
  if (pubKey == null || pubKey.isEmpty) return;
  try {
    await wgRun(['set', 'wg0', 'peer', pubKey, 'remove']);
  } catch (_) {}
  final f = File(wgConfPath);
  if (await f.exists()) {
    final content = await f.readAsString();
    final blocks = content.split('\n[Peer]');
    final kept = <String>[blocks.first];
    for (final b in blocks.skip(1)) {
      if (!b.contains(pubKey)) kept.add(b);
    }
    await f.writeAsString('${kept.join('\n[Peer]').trimRight()}\n');
  }
}

Future<Map<String, dynamic>> provisionVpnPeerForDevice(
    Db db, int deviceId, String deviceName) {
  return withWgLock(() async {
    final (wgUsed, serverPub) = await getWg0UsedIpsAndServerPub();
    if (serverPub.isEmpty) {
      throw ApiHttpException(500, 'Không tìm thấy cấu hình server WireGuard tại $wgConfPath');
    }

    final existing = await db.execute(
      'SELECT peer_id, ip_address, public_key FROM VpnPeers WHERE device_id = :did',
      {'did': deviceId},
    );

    String nextIp;
    if (existing.rows.isNotEmpty) {
      final r = existing.rows.first;
      nextIp = r.colByName('ip_address')!;
      await removePeerFromWg0(r.colByName('public_key'));
      await db.execute('DELETE FROM VpnPeers WHERE peer_id = :pid',
          {'pid': toInt(r.colByName('peer_id'))});
    } else {
      nextIp = await allocateNextVpnIp(db, wgUsed);
    }

    final privKey = await wgRun(['genkey']);
    final pubKey = await wgRun(['pubkey'], inputText: '$privKey\n');
    final psk = await wgRun(['genpsk']);

    var safeName = deviceName.trim().replaceAll(RegExp(r'[^a-zA-Z0-9_-]+'), '_');
    if (safeName.length > 32) safeName = safeName.substring(0, 32);
    if (safeName.isEmpty) safeName = 'dev_$deviceId';
    final peerLabel = 'dev_${deviceId}_$safeName';

    final pskFile = File('${Directory.systemTemp.path}/wg_psk_${DateTime.now().microsecondsSinceEpoch}.tmp');
    try {
      await pskFile.writeAsString('$psk\n');
      await wgRun([
        'set', 'wg0',
        'peer', pubKey,
        'preshared-key', pskFile.path,
        'allowed-ips', '$nextIp/32',
      ]);
    } finally {
      if (await pskFile.exists()) await pskFile.delete();
    }

    await File(wgConfPath).writeAsString(
      '\n[Peer]\n# $peerLabel\nPublicKey = $pubKey\nPresharedKey = $psk\nAllowedIPs = $nextIp/32\n',
      mode: FileMode.append,
    );

    await db.execute('''
      INSERT INTO VpnPeers (device_id, peer_name, ip_address, public_key, preshared_key, status)
      VALUES (:did, :pname, :ip, :pub, :psk, 'active')
    ''', {
      'did': deviceId,
      'pname': peerLabel,
      'ip': nextIp,
      'pub': pubKey,
      'psk': psk,
    });
    await db.execute(
      'UPDATE Devices SET ip_address = :ip, updated_at = CURRENT_TIMESTAMP WHERE device_id = :did',
      {'ip': nextIp, 'did': deviceId},
    );

    final confContent = '''[Interface]
Address = $nextIp/16
PrivateKey = $privKey

[Peer]
PublicKey = $serverPub
PresharedKey = $psk
Endpoint = $wgEndpoint
AllowedIPs = $wgAllowedSubnet
PersistentKeepalive = 25
''';

    return {
      'device_id': deviceId,
      'peer_name': peerLabel,
      'ip_address': nextIp,
      'public_key': pubKey,
      'filename': 'vynex_$safeName.conf',
      'conf_content': confContent,
    };
  });
}
