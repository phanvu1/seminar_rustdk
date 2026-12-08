import 'package:flutter/material.dart';
import '../../core/constants.dart';
import '../../core/network/api_service.dart';

/// Giải quyết mật khẩu máy đích theo cơ chế TOFU (Trust On First Use):
/// - Nếu đã có mật khẩu đã mã hóa trả về từ Backend (khi quyền hợp lệ) -> dùng luôn không hỏi lại.
/// - Nếu chưa từng lưu (lần đầu IT kết nối máy này) -> hỏi nhập 1 lần và lưu mã hóa lên Backend.
Future<String?> resolveTofuPassword({
  required BuildContext context,
  required int userId,
  required int deviceId,
  required String deviceName,
  String? explicitPassword,
  String? precheckedSavedPassword,
}) async {
  final cleanExplicit = (explicitPassword ?? '').trim();
  if (cleanExplicit.isNotEmpty) {
    if (deviceId > 0) {
      await ApiService().saveDeviceCredential(
        userId: userId,
        deviceId: deviceId,
        password: cleanExplicit,
      );
    }
    return cleanExplicit;
  }

  final cleanSaved = (precheckedSavedPassword ?? '').trim();
  if (cleanSaved.isNotEmpty) {
    return cleanSaved;
  }

  if (!context.mounted) return null;

  final passController = TextEditingController();
  bool rememberOnServer = true;
  bool obscure = true;

  return showDialog<String?>(
    context: context,
    builder: (ctx) {
      final isDark = Theme.of(ctx).brightness == Brightness.dark;
      return StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
            title: const Row(
              children: [
                Icon(Icons.lock_person_rounded, color: AppConstants.primaryBlue),
                SizedBox(width: 10),
                Expanded(child: Text('Xác Thực Lần Đầu (TOFU)')),
              ],
            ),
            content: SizedBox(
              width: 440,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Bạn chưa từng kết nối tới "$deviceName". Vui lòng nhập mật khẩu máy đích 1 lần:',
                    style: const TextStyle(fontSize: 13),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: passController,
                    obscureText: obscure,
                    autofocus: true,
                    decoration: InputDecoration(
                      labelText: 'Mật khẩu Vynex máy đích',
                      hintText: 'Nhập mật khẩu...',
                      isDense: true,
                      suffixIcon: IconButton(
                        icon: Icon(obscure ? Icons.visibility_off : Icons.visibility, size: 18),
                        onPressed: () => setDialogState(() => obscure = !obscure),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  CheckboxListTile(
                    value: rememberOnServer,
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: const Text(
                      'Ghi nhớ (mã hóa) cho các lần kết nối sau',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                    subtitle: const Text(
                      'Lưu ý: vynex.exe tự đổi mật khẩu 1 lần sau mỗi phiên. Máy đích cần có Mật khẩu cố định (hoặc đã mở Vynex Manager để tự đồng bộ) thì lần sau mới vào thẳng được.',
                      style: TextStyle(fontSize: 11),
                    ),
                    onChanged: (v) => setDialogState(() => rememberOnServer = v ?? true),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, null),
                child: const Text('Hủy'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, ''),
                child: const Text('Nhập trực tiếp trên Vynex'),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppConstants.primaryBlue,
                  foregroundColor: Colors.white,
                ),
                onPressed: () async {
                  final pwd = passController.text.trim();
                  if (pwd.isEmpty) return;
                  if (rememberOnServer && deviceId > 0) {
                    await ApiService().saveDeviceCredential(
                      userId: userId,
                      deviceId: deviceId,
                      password: pwd,
                    );
                  }
                  if (ctx.mounted) Navigator.pop(ctx, pwd);
                },
                child: const Text('Kết Nối Ngay'),
              ),
            ],
          );
        },
      );
    },
  );
}
