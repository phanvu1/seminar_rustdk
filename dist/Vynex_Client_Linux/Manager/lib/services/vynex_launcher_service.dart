import 'package:flutter/foundation.dart';
import 'vynex_launcher_types.dart';
import 'vynex_launcher_io.dart'
    if (dart.library.html) 'vynex_launcher_web.dart';

export 'vynex_launcher_types.dart';

/// Dịch vụ khởi chạy Vynex Client (.exe trên Desktop hoặc giao thức vynex:// trên Web)
class VynexLauncherService {
  static String? findClientExecutable() => findClientExecutableImpl();

  static Future<VynexLaunchResult> launchClient({
    required String vynexId,
    required String token,
    int? itUserId,
    String? password,
    bool isFileTransfer = false,
    VoidCallback? onSessionClosed,
  }) {
    return launchClientImpl(
      vynexId: vynexId,
      token: token,
      itUserId: itUserId,
      password: password,
      isFileTransfer: isFileTransfer,
      onSessionClosed: onSessionClosed,
    );
  }
}
