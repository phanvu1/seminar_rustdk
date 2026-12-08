import 'dart:io';
import 'package:mysql_client/mysql_client.dart';

class Db {
  late final MySQLConnectionPool pool;

  Db() {
    String host = Platform.environment['MYSQL_HOST'] ?? '127.0.0.1';
    int port = int.tryParse(Platform.environment['MYSQL_PORT'] ?? '3306') ?? 3306;
    String user = Platform.environment['MYSQL_USER'] ?? 'root';
    String pass = Platform.environment['MYSQL_PASSWORD'] ?? 'vynex123';
    String dbName = Platform.environment['MYSQL_DATABASE'] ?? 'RemoteDesktopDB_v3';

    final dbUrl = Platform.environment['DATABASE_URL'];
    if (dbUrl != null && dbUrl.isNotEmpty) {
      final cleaned = dbUrl.replaceFirst('mysql+pymysql://', 'mysql://');
      final uri = Uri.tryParse(cleaned);
      if (uri != null && uri.host.isNotEmpty) {
        host = uri.host;
        if (uri.port > 0) port = uri.port;
        if (uri.userInfo.isNotEmpty) {
          final parts = uri.userInfo.split(':');
          user = Uri.decodeComponent(parts[0]);
          if (parts.length > 1) pass = Uri.decodeComponent(parts[1]);
        }
        if (uri.pathSegments.isNotEmpty && uri.pathSegments.first.isNotEmpty) {
          dbName = uri.pathSegments.first;
        }
      }
    }

    pool = MySQLConnectionPool(
      host: host,
      port: port,
      userName: user,
      password: pass,
      databaseName: dbName,
      maxConnections: 16,
      secure: true,
    );
  }

  Future<IResultSet> execute(String sql, [Map<String, dynamic>? params]) {
    return pool.execute(sql, params);
  }

  Future<void> ensureSchema() async {
    try {
      for (final tbl in ['Users', 'Devices']) {
        final res = await execute(
          '''
          SELECT COUNT(*) AS cnt FROM INFORMATION_SCHEMA.COLUMNS
          WHERE TABLE_SCHEMA = DATABASE()
            AND TABLE_NAME = :tbl
            AND COLUMN_NAME = 'branch_id'
          ''',
          {'tbl': tbl},
        );
        final cnt = int.tryParse(res.rows.first.colByName('cnt') ?? '0') ?? 0;
        if (cnt == 0) {
          await execute('ALTER TABLE $tbl ADD COLUMN branch_id INT NULL');
        }
      }

      final permPwdCol = await execute('''
        SELECT COUNT(*) AS cnt FROM INFORMATION_SCHEMA.COLUMNS
        WHERE TABLE_SCHEMA = DATABASE()
          AND TABLE_NAME = 'Devices'
          AND COLUMN_NAME = 'encrypted_permanent_password'
      ''');
      if ((int.tryParse(permPwdCol.rows.first.colByName('cnt') ?? '0') ?? 0) == 0) {
        await execute('ALTER TABLE Devices ADD COLUMN encrypted_permanent_password TEXT NULL');
      }

      await execute('''
        CREATE TABLE IF NOT EXISTS VpnPeers (
          peer_id INT AUTO_INCREMENT PRIMARY KEY,
          device_id INT NULL UNIQUE,
          peer_name VARCHAR(64) NOT NULL,
          ip_address VARCHAR(45) NOT NULL UNIQUE,
          public_key VARCHAR(64) NOT NULL UNIQUE,
          preshared_key VARCHAR(64) NULL,
          status VARCHAR(20) NOT NULL DEFAULT 'active',
          created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
          revoked_at DATETIME NULL,
          CONSTRAINT FK_VpnPeers_Device FOREIGN KEY (device_id) REFERENCES Devices(device_id) ON DELETE SET NULL
        ) ENGINE=InnoDB
      ''');

      await execute('''
        CREATE TABLE IF NOT EXISTS TrustedCredentials (
          credential_id INT AUTO_INCREMENT PRIMARY KEY,
          it_user_id INT NOT NULL,
          device_id INT NOT NULL,
          encrypted_password TEXT NOT NULL,
          created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
          updated_at DATETIME NULL DEFAULT NULL ON UPDATE CURRENT_TIMESTAMP,
          UNIQUE KEY UQ_TrustedCred_IT_Device (it_user_id, device_id),
          CONSTRAINT FK_TrustedCred_User FOREIGN KEY (it_user_id) REFERENCES Users(user_id) ON DELETE CASCADE,
          CONSTRAINT FK_TrustedCred_Device FOREIGN KEY (device_id) REFERENCES Devices(device_id) ON DELETE CASCADE
        ) ENGINE=InnoDB
      ''');
    } catch (e) {
      stderr.writeln('[DB] ensureSchema warning: $e');
    }
  }
}

int? toInt(String? v) => v == null ? null : int.tryParse(v);
double toDouble(String? v, [double fallback = 0.0]) =>
    v == null ? fallback : (double.tryParse(v) ?? fallback);
