import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'vynex_launcher_types.dart';

String? findClientExecutableImpl() {
  if (Platform.isLinux) {
    final linuxPaths = [
      '/usr/bin/vynex',
      '/usr/local/bin/vynex',
      '/usr/bin/rustdesk',
      '/usr/local/bin/rustdesk',
      '${Platform.environment['HOME'] ?? ''}/.local/bin/vynex',
    ];
    for (final p in linuxPaths) {
      if (File(p).existsSync()) return p;
    }
    return null;
  }

  final exeNames = ['vynex.exe', 'vynex_client.exe', 'rustdesk.exe'];
  final candidateDirs = <String>[];

  try {
    final currentExeDir = File(Platform.resolvedExecutable).parent.path;
    candidateDirs.addAll([
      '$currentExeDir\\..\\Client',
      '$currentExeDir\\Client',
      currentExeDir,
      '$currentExeDir\\..\\..\\dist\\Vynex_Enterprise_Windows\\Client',
    ]);
  } catch (_) {}

  candidateDirs.addAll([
    r'D:\HKI 2026-2027\Seminar\seminar_rustdk\dist\Vynex_Enterprise_Windows\Client',
    r'D:\HKI 2026-2027\Seminar\seminar_rustdk\rustdesk\build\windows\x64\runner\Release',
    r'C:\Program Files\Vynex',
    r'C:\Program Files\RustDesk',
  ]);

  for (final dir in candidateDirs) {
    for (final exe in exeNames) {
      final path = '$dir\\$exe';
      if (File(path).existsSync()) {
        return path;
      }
    }
  }
  return null;
}

Future<VynexLaunchResult> launchClientImpl({
  required String vynexId,
  required String token,
  int? itUserId,
  String? password,
  bool isFileTransfer = false,
  VoidCallback? onSessionClosed,
}) async {
  final clientExe = findClientExecutableImpl();
  if (clientExe == null) {
    return VynexLaunchResult(
      success: false,
      message: 'Không tìm thấy file thực thi vynex.exe trên máy tính.',
    );
  }

  try {
    final workingDir = File(clientExe).parent.path;
    final cleanId = vynexId.replaceAll(' ', '');
    final actionFlag = isFileTransfer ? '--file-transfer' : '--connect';
    final args = <String>[actionFlag, cleanId];

    if (password != null && password.isNotEmpty) {
      args.addAll(['--password', password]);
    }
    args.addAll(['--token', token, '--it-user', (itUserId ?? 0).toString()]);

    final proc = await Process.start(
      clientExe,
      args,
      workingDirectory: workingDir,
      mode: ProcessStartMode.detached,
    );
    final launchedPid = proc.pid;

    if (onSessionClosed != null && Platform.isWindows) {
      Future.delayed(const Duration(seconds: 5), () async {
        // Kiểm tra xem tiến trình vừa mở (launchedPid) có đang chạy độc lập không;
        // nếu đang chạy thì theo dõi theo đúng PID (tránh bị nhiễu bởi vynex.exe --tray chạy ngầm).
        bool trackByPid = false;
        try {
          final check = await Process.run(
            'tasklist',
            ['/FI', 'PID eq $launchedPid', '/NH'],
          );
          trackByPid = check.stdout.toString().contains('$launchedPid');
        } catch (_) {}

        Timer.periodic(const Duration(seconds: 3), (timer) async {
          try {
            final res = await Process.run(
              'tasklist',
              trackByPid
                  ? ['/FI', 'PID eq $launchedPid', '/NH']
                  : ['/FI', 'IMAGENAME eq vynex.exe', '/NH'],
            );
            final out = res.stdout.toString().toLowerCase();
            final stillRunning = trackByPid
                ? out.contains('$launchedPid')
                : out.contains('vynex.exe');
            if (!stillRunning) {
              timer.cancel();
              onSessionClosed();
            }
          } catch (_) {
            timer.cancel();
          }
        });
      });
    }

    return VynexLaunchResult(
      success: true,
      message: 'Đã khởi chạy Vynex Client ($clientExe) với quyền điều khiển hợp lệ.',
    );
  } catch (e) {
    return VynexLaunchResult(
      success: false,
      message: 'Lỗi khi khởi chạy Vynex Client: $e',
    );
  }
}
