// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:convert';
import 'dart:html' as html;
import 'dart:typed_data';

bool get isWindowsPlatform => false;

Future<String> saveBytesToDownloads(String fileName, List<int> bytes) async {
  final blob = html.Blob([Uint8List.fromList(bytes)]);
  final url = html.Url.createObjectUrlFromBlob(blob);
  final anchor = html.AnchorElement(href: url)
    ..setAttribute('download', fileName)
    ..style.display = 'none';
  html.document.body?.append(anchor);
  anchor.click();
  anchor.remove();
  html.Url.revokeObjectUrl(url);
  return 'Trình duyệt Downloads/$fileName';
}

Future<List<int>?> readLocalFileBytes(String path) async => null;

Future<void> openFileOrFolder(String filePath, {bool folderOnly = false}) async {}

const _webConfigKey = 'vynex_manager_config';

Future<Map<String, dynamic>?> loadSavedApiConfig() async {
  try {
    final raw = html.window.localStorage[_webConfigKey];
    if (raw == null || raw.isEmpty) return null;
    final decoded = jsonDecode(raw);
    if (decoded is Map<String, dynamic>) return decoded;
  } catch (_) {}
  return null;
}

Future<void> saveSavedApiConfig(Map<String, dynamic> config) async {
  html.window.localStorage[_webConfigKey] = jsonEncode(config);
}

Future<void> clearSavedApiConfig() async {
  html.window.localStorage.remove(_webConfigKey);
}

Future<Map<String, dynamic>> syncClientTomlConfig({
  required String idServer,
  required String relayServer,
  required String apiServer,
  required String key,
}) async {
  return {
    'synced': false,
    'restarted': false,
    'message': 'Trình duyệt Web không thể ghi file cấu hình cục bộ của vynex.exe',
  };
}

Future<Map<String, dynamic>?> ensureLocalClientPermanentPassword() async => null;
