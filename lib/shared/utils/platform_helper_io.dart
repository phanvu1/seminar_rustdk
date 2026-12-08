import 'dart:convert';
import 'dart:io';
import 'dart:math';

bool get isWindowsPlatform => Platform.isWindows;

Future<String> saveBytesToDownloads(String fileName, List<int> bytes) async {
  final sep = Platform.pathSeparator;
  String targetDir = Directory.current.path;
  final homeDir = Platform.isWindows
      ? Platform.environment['USERPROFILE']
      : Platform.environment['HOME'];
  if (homeDir != null && homeDir.isNotEmpty) {
    final downloadsDir = Directory('$homeDir${sep}Downloads');
    if (downloadsDir.existsSync()) {
      targetDir = downloadsDir.path;
    } else {
      final docsDir = Directory('$homeDir${sep}Documents');
      if (docsDir.existsSync()) {
        targetDir = docsDir.path;
      }
    }
  }
  final outPath = '$targetDir$sep$fileName';
  await File(outPath).writeAsBytes(bytes, flush: true);
  return outPath;
}

Future<List<int>?> readLocalFileBytes(String path) async {
  final f = File(path);
  if (await f.exists()) {
    return f.readAsBytes();
  }
  return null;
}

Future<void> openFileOrFolder(String filePath, {bool folderOnly = false}) async {
  if (folderOnly) {
    if (Platform.isWindows) {
      await Process.run('explorer.exe', ['/select,', filePath]);
    } else {
      await Process.run('xdg-open', [File(filePath).parent.path]);
    }
  } else {
    if (Platform.isWindows) {
      await Process.run('cmd.exe', ['/c', 'start', '', filePath]);
    } else {
      await Process.run('xdg-open', [filePath]);
    }
  }
}

File _managerConfigFile() {
  final sep = Platform.pathSeparator;
  if (Platform.isWindows) {
    final appData = Platform.environment['APPDATA'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.current.path;
    return File('$appData${sep}Vynex${sep}vynex_manager_config.json');
  }
  final home = Platform.environment['HOME'] ?? Directory.current.path;
  return File('$home$sep.config${sep}vynex${sep}vynex_manager_config.json');
}

Future<Map<String, dynamic>?> loadSavedApiConfig() async {
  try {
    final f = _managerConfigFile();
    if (!await f.exists()) return null;
    final raw = await f.readAsString();
    final decoded = jsonDecode(raw);
    if (decoded is Map<String, dynamic>) return decoded;
  } catch (_) {}
  return null;
}

Future<void> saveSavedApiConfig(Map<String, dynamic> config) async {
  final f = _managerConfigFile();
  await f.parent.create(recursive: true);
  await f.writeAsString(jsonEncode(config), flush: true);
}

Future<void> clearSavedApiConfig() async {
  try {
    final f = _managerConfigFile();
    if (await f.exists()) await f.delete();
  } catch (_) {}
}

String _tomlQuote(String val) {
  if (!val.contains("'")) return "'$val'";
  return '"${val.replaceAll(r'\', r'\\').replaceAll('"', r'\"')}"';
}

Future<void> _upsertTomlOptions(File file, Map<String, String> updates) async {
  await file.parent.create(recursive: true);
  final existing = await file.exists() ? await file.readAsString() : '';
  final lines = existing.isEmpty ? <String>[] : existing.split(RegExp(r'\r?\n'));

  int optionsStart = -1;
  int optionsEnd = lines.length;
  for (int i = 0; i < lines.length; i++) {
    final trimmed = lines[i].trim();
    if (trimmed == '[options]') {
      optionsStart = i;
      continue;
    }
    if (optionsStart != -1 && trimmed.startsWith('[') && trimmed.endsWith(']')) {
      optionsEnd = i;
      break;
    }
  }

  if (optionsStart == -1) {
    if (lines.isNotEmpty && lines.last.trim().isNotEmpty) {
      lines.add('');
    }
    lines.add('[options]');
    for (final e in updates.entries) {
      lines.add('${e.key} = ${_tomlQuote(e.value)}');
    }
  } else {
    final seen = <String>{};
    for (int i = optionsStart + 1; i < optionsEnd; i++) {
      final line = lines[i];
      for (final key in updates.keys) {
        final pattern = RegExp('^\\s*${RegExp.escape(key)}\\s*=');
        if (pattern.hasMatch(line)) {
          lines[i] = '$key = ${_tomlQuote(updates[key]!)}';
          seen.add(key);
          break;
        }
      }
    }
    final missingLines = <String>[];
    for (final e in updates.entries) {
      if (!seen.contains(e.key)) {
        missingLines.add('${e.key} = ${_tomlQuote(e.value)}');
      }
    }
    if (missingLines.isNotEmpty) {
      lines.insertAll(optionsStart + 1, missingLines);
    }
  }

  await file.writeAsString('${lines.join('\n').trimRight()}\n', flush: true);
}

Future<Map<String, dynamic>> syncClientTomlConfig({
  required String idServer,
  required String relayServer,
  required String apiServer,
  required String key,
}) async {
  final sep = Platform.pathSeparator;
  final updates = <String, String>{
    'custom-rendezvous-server': idServer.trim(),
    'relay-server': relayServer.trim(),
    'api-server': apiServer.trim(),
    'key': key.trim(),
  };

  final updatedPaths = <String>[];
  if (Platform.isWindows) {
    final appData = Platform.environment['APPDATA'] ?? '';
    if (appData.isEmpty) {
      return {'synced': false, 'message': 'Không tìm thấy thư mục APPDATA'};
    }
    final rustDeskDir = Directory('$appData${sep}RustDesk${sep}config');
    final toml2 = File('${rustDeskDir.path}${sep}RustDesk2.toml');
    await _upsertTomlOptions(toml2, updates);
    updatedPaths.add(toml2.path);

    final toml1 = File('${rustDeskDir.path}${sep}RustDesk.toml');
    if (await toml1.exists()) {
      await _upsertTomlOptions(toml1, updates);
      updatedPaths.add(toml1.path);
    }

    // Restart running vynex.exe if active so it picks up the updated TOML immediately
    bool restarted = false;
    try {
      final procRes = await Process.run('powershell', [
        '-NoProfile',
        '-Command',
        r'(Get-Process vynex -ErrorAction SilentlyContinue | Select-Object -First 1).Path',
      ]);
      final exePath = procRes.stdout.toString().trim();
      if (exePath.isNotEmpty && await File(exePath).exists()) {
        await Process.run('taskkill', ['/IM', 'vynex.exe', '/F']);
        await Future.delayed(const Duration(milliseconds: 350));
        await Process.start(exePath, ['--tray'], mode: ProcessStartMode.detached);
        restarted = true;
      }
    } catch (_) {}

    return {
      'synced': true,
      'restarted': restarted,
      'paths': updatedPaths,
      'message': restarted
          ? 'Đã đồng bộ cấu hình sang RustDesk2.toml và khởi động lại vynex.exe'
          : 'Đã đồng bộ cấu hình sang RustDesk2.toml',
    };
  } else {
    final home = Platform.environment['HOME'] ?? '';
    if (home.isEmpty) {
      return {'synced': false, 'message': 'Không tìm thấy thư mục HOME'};
    }
    final toml2 = File('$home/.config/rustdesk/RustDesk2.toml');
    await _upsertTomlOptions(toml2, updates);
    updatedPaths.add(toml2.path);
    return {
      'synced': true,
      'restarted': false,
      'paths': updatedPaths,
      'message': 'Đã đồng bộ cấu hình sang ${toml2.path}',
    };
  }
}

String? _extractTopLevelTomlValue(String content, String key) {
  final lines = content.split(RegExp(r'\r?\n'));
  final pattern = RegExp('^\\s*${RegExp.escape(key)}\\s*=\\s*(.+)\$');
  for (final line in lines) {
    final trimmed = line.trim();
    if (trimmed.startsWith('[')) break;
    final m = pattern.firstMatch(line);
    if (m != null) {
      var val = m.group(1)!.trim();
      if ((val.startsWith("'") && val.endsWith("'") && val.length >= 2) ||
          (val.startsWith('"') && val.endsWith('"') && val.length >= 2)) {
        val = val.substring(1, val.length - 1);
      }
      return val;
    }
  }
  return null;
}

Future<void> _upsertTopLevelTomlKey(File file, String key, String value) async {
  final existing = await file.exists() ? await file.readAsString() : '';
  final lines = existing.isEmpty ? <String>[] : existing.split(RegExp(r'\r?\n'));
  final pattern = RegExp('^\\s*${RegExp.escape(key)}\\s*=');

  int firstSection = lines.length;
  int foundIdx = -1;
  for (int i = 0; i < lines.length; i++) {
    final trimmed = lines[i].trim();
    if (trimmed.startsWith('[') && trimmed.endsWith(']')) {
      firstSection = i;
      break;
    }
    if (pattern.hasMatch(lines[i])) {
      foundIdx = i;
    }
  }

  final newLine = '$key = ${_tomlQuote(value)}';
  if (foundIdx != -1) {
    lines[foundIdx] = newLine;
  } else {
    lines.insert(firstSection, newLine);
  }
  await file.writeAsString('${lines.join('\n').trimRight()}\n', flush: true);
}

String _generateRandomPermanentPassword({int length = 16}) {
  const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnpqrstuvwxyz23456789';
  final rng = Random.secure();
  return List.generate(length, (_) => chars[rng.nextInt(chars.length)]).join();
}

Future<Map<String, dynamic>?> ensureLocalClientPermanentPassword() async {
  try {
    final sep = Platform.pathSeparator;
    Directory configDir;
    if (Platform.isWindows) {
      final appData = Platform.environment['APPDATA'] ?? '';
      if (appData.isEmpty) return null;
      configDir = Directory('$appData${sep}RustDesk${sep}config');
    } else {
      final home = Platform.environment['HOME'] ?? '';
      if (home.isEmpty) return null;
      configDir = Directory('$home/.config/rustdesk');
    }

    final toml1 = File('${configDir.path}${sep}RustDesk.toml');
    if (!await toml1.exists()) return null;

    final raw1 = await toml1.readAsString();
    final rustdeskId = (_extractTopLevelTomlValue(raw1, 'id') ?? '').replaceAll(' ', '').trim();
    if (rustdeskId.isEmpty) return null;

    final existingPwd = (_extractTopLevelTomlValue(raw1, 'password') ?? '').trim();
    final savedCfg = await loadSavedApiConfig() ?? <String, dynamic>{};
    String managedPwd = (savedCfg['managed_permanent_password'] ?? '').toString().trim();

    if (existingPwd.isNotEmpty && managedPwd.isEmpty) {
      // User already configured their own permanent password in vynex.exe; leave it untouched.
      return null;
    }

    bool updatedToml = false;
    if (existingPwd.isEmpty) {
      if (managedPwd.isEmpty) {
        managedPwd = _generateRandomPermanentPassword();
      }
      await _upsertTopLevelTomlKey(toml1, 'password', managedPwd);
      final toml2 = File('${configDir.path}${sep}RustDesk2.toml');
      await _upsertTomlOptions(toml2, {'verification-method': 'both'});
      updatedToml = true;
    }

    if ((savedCfg['managed_permanent_password'] ?? '').toString().trim() != managedPwd) {
      savedCfg['managed_permanent_password'] = managedPwd;
      await saveSavedApiConfig(savedCfg);
    }

    if (updatedToml && Platform.isWindows) {
      try {
        final procRes = await Process.run('powershell', [
          '-NoProfile',
          '-Command',
          r'(Get-Process vynex -ErrorAction SilentlyContinue | Select-Object -First 1).Path',
        ]);
        final exePath = procRes.stdout.toString().trim();
        if (exePath.isNotEmpty && await File(exePath).exists()) {
          await Process.run('taskkill', ['/IM', 'vynex.exe', '/F']);
          await Future.delayed(const Duration(milliseconds: 350));
          await Process.start(exePath, ['--tray'], mode: ProcessStartMode.detached);
        }
      } catch (_) {}
    }

    return {
      'rustdesk_id': rustdeskId,
      'permanent_password': managedPwd,
    };
  } catch (_) {
    return null;
  }
}
