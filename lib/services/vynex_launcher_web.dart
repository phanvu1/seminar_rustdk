// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:html' as html;
import 'package:flutter/foundation.dart';
import 'vynex_launcher_types.dart';

String? findClientExecutableImpl() => 'vynex://';

Future<VynexLaunchResult> launchClientImpl({
  required String vynexId,
  required String token,
  int? itUserId,
  String? password,
  bool isFileTransfer = false,
  VoidCallback? onSessionClosed,
}) async {
  final cleanId = vynexId.replaceAll(' ', '');
  final uri = Uri(
    scheme: 'vynex',
    host: isFileTransfer ? 'file-transfer' : 'connect',
    queryParameters: {
      'id': cleanId,
      'token': token,
      'it_user': (itUserId ?? 0).toString(),
      if (password != null && password.isNotEmpty) 'password': password,
    },
  );

  try {
    final anchor = html.AnchorElement(href: uri.toString())
      ..style.display = 'none';
    html.document.body?.append(anchor);
    anchor.click();
    anchor.remove();

    return VynexLaunchResult(
      success: true,
      message:
          'Đã gọi giao thức vynex:// để mở Vynex Client trên máy của bạn (ID: $cleanId).',
    );
  } catch (e) {
    return VynexLaunchResult(
      success: false,
      message: 'Không thể kích hoạt giao thức vynex:// trên trình duyệt: $e',
    );
  }
}
