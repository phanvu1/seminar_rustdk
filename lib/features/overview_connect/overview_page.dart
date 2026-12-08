import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/constants.dart';
import '../../core/network/api_service.dart';
import '../../services/auth_service.dart';
import '../../services/permission_service.dart';
import '../../services/mock_data_service.dart';
import '../../services/vynex_launcher_service.dart';
import '../../shared/widgets/tofu_password_dialog.dart';

class OverviewPage extends StatefulWidget {
  final ValueChanged<String>? onNavigate;
  const OverviewPage({Key? key, this.onNavigate}) : super(key: key);

  @override
  State<OverviewPage> createState() => _OverviewPageState();
}

class _OverviewPageState extends State<OverviewPage> {
  final _remoteIdController = TextEditingController();
  final _remotePasswordController = TextEditingController();

  void _connectToRemote(String targetId, {bool isFileTransfer = false}) async {
    if (targetId.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Vui lòng nhập Vynex ID hợp lệ')),
      );
      return;
    }

    final auth = Provider.of<AuthService>(context, listen: false);
    final permService = Provider.of<PermissionService>(context, listen: false);
    final mock = MockDataService();
    final cleanTarget = targetId.replaceAll(' ', '');
    final matchDev = mock.devices.where((d) => d.vynexId.replaceAll(' ', '') == cleanTarget).toList();
    final device = matchDev.isNotEmpty ? matchDev.first : null;

    // CHẶN TỰ KẾT NỐI VÀO MÁY CỦA CHÍNH MÌNH:
    final isSelfConnect = (device != null && device.userId == auth.currentUser.userId);
    if (isSelfConnect) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Đây là thiết bị của chính bạn! Hệ thống không cho phép tự kết nối đến chính mình.'),
          backgroundColor: Color(0xFFEF4444),
        ),
      );
      return;
    }

    // BẢO VỆ TỐI CAO ADMIN (UNIDIRECTIONAL GUARD):
    // Tuyệt đối không cho phép máy khác kết nối điều khiển máy của Admin (userId == 1)
    final isTargetAdmin = (device != null && (device.userId == 1 || device.name.toLowerCase().contains('admin')));
    if (isTargetAdmin && auth.currentUser.userId != 1) {
      showDialog(
        context: context,
        builder: (ctx) {
          final isDarkDialog = Theme.of(ctx).brightness == Brightness.dark;
          return AlertDialog(
            backgroundColor: isDarkDialog ? const Color(0xFF1E293B) : Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: const Row(
              children: [
                Icon(Icons.shield_rounded, color: Color(0xFFEF4444)),
                SizedBox(width: 10),
                Text('Bảo Vệ Tối Cao Quản Trị Viên'),
              ],
            ),
            content: const Text(
              'Thiết bị này thuộc quyền sở hữu của Quản Trị Viên Tối Cao (Admin).\n\n'
              'Chính sách bảo mật Unidirectional Guard của Vynex Enterprise nghiêm cấm mọi tài khoản khác kết nối điều khiển máy tính của Admin dưới bất kỳ hình thức nào!',
              style: TextStyle(height: 1.4),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Đã hiểu'),
              ),
            ],
          );
        },
      );
      return;
    }

    // Kiểm tra quyền trên bảng Permissions (đồng bộ trực tiếp từ VPS để tránh cache cũ)
    final isAdmin = auth.currentUser.role == UserRole.admin;
    final targetDevId = device?.deviceId ?? 0;
    await ApiService().getPermissions();
    final hasPerm = isAdmin ||
        (targetDevId > 0 && permService.hasPermission(auth.currentUser.userId, targetDevId)) ||
        await ApiService().checkPermission(
          userId: auth.currentUser.userId,
          deviceId: targetDevId,
          rustdeskId: targetId,
        );
    if (!hasPerm) {
      final actionType = isFileTransfer ? 'truyền tệp' : 'điều khiển màn hình';
      showDialog(
        context: context,
        builder: (ctx) {
          final isDarkDialog = Theme.of(ctx).brightness == Brightness.dark;
          return AlertDialog(
            backgroundColor: isDarkDialog ? const Color(0xFF1E293B) : Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: Row(
              children: [
                const Icon(Icons.gpp_bad_rounded, color: Color(0xFFEF4444)),
                const SizedBox(width: 10),
                Text(
                  'Chặn Kết Nối Bảo Mật (RBAC)',
                  style: TextStyle(
                    color: isDarkDialog ? Colors.white : const Color(0xFF0F172A),
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            content: Text(
              'Bạn (${auth.currentUser.fullName}) chưa được Quản trị viên cấp quyền $actionType tới máy "${device?.name ?? targetId}" (ID: $targetId).\n\n'
              'Chính sách bảo mật Vynex RBAC yêu cầu Admin cấp quyền trước khi khởi tạo phiên.',
              style: TextStyle(
                color: isDarkDialog ? const Color(0xFFCBD5E1) : const Color(0xFF334155),
                fontSize: 13,
                height: 1.4,
              ),
            ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Đóng'),
            ),
            if (device != null)
              ElevatedButton.icon(
                onPressed: () async {
                  await permService.requestPermission(
                    itUserId: auth.currentUser.userId,
                    itName: auth.currentUser.fullName,
                    deviceId: device.deviceId,
                    deviceName: device.name,
                    vynexId: device.vynexId,
                    requestId: 0,
                    reason: 'Yêu cầu quyền $actionType tới máy ${device.name} (Vynex ID: ${device.vynexId})',
                  );
                  if (!mounted) return;
                  Navigator.pop(ctx);
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Đã gửi yêu cầu cấp quyền tới Quản trị viên (Admin)!'),
                      backgroundColor: Color(0xFFF59E0B),
                    ),
                  );
                },
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFF59E0B), foregroundColor: Colors.white),
                icon: const Icon(Icons.vpn_key_rounded, size: 16),
                label: const Text('Gửi Yêu Cầu Xin Cấp Quyền'),
              ),
          ],
        );
      },
    );
    return;
    }

    // Đã có quyền hợp lệ -> Sinh Session Token và gọi Vynex Client (.exe)
    final targetDeviceId = device?.deviceId ?? 0;
    final targetDeviceName = device?.name ?? 'Thiết bị $targetId';
    final targetVynexId = device?.vynexId ?? targetId;

    // Kiểm tra quyền + lấy mật khẩu TOFU đã mã hóa (nếu có) từ Backend
    final permCheck = await ApiService().checkPermissionWithCredential(
      userId: auth.currentUser.userId,
      deviceId: targetDeviceId,
      rustdeskId: targetVynexId,
    );

    if (!mounted) return;
    final inputPassword = _remotePasswordController.text.trim();
    final resolvedPassword = await resolveTofuPassword(
      context: context,
      userId: auth.currentUser.userId,
      deviceId: targetDeviceId,
      deviceName: targetDeviceName,
      explicitPassword: inputPassword,
      precheckedSavedPassword: permCheck['saved_password']?.toString(),
    );
    if (resolvedPassword == null) return;

    final sessionToken = permService.generateSessionToken(auth.currentUser.userId, targetDeviceId);
    final launchResult = await VynexLauncherService.launchClient(
      vynexId: targetVynexId,
      token: sessionToken,
      itUserId: auth.currentUser.userId,
      password: resolvedPassword.isNotEmpty ? resolvedPassword : null,
      isFileTransfer: isFileTransfer,
      onSessionClosed: () => ApiService().endAutoSession(
        itUserId: auth.currentUser.userId,
        deviceId: targetDeviceId,
        rustdeskId: targetVynexId,
      ),
    );

    if (!mounted) return;

    if (launchResult.success) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              const Icon(Icons.check_circle_rounded, color: Colors.white),
              const SizedBox(width: 10),
              Expanded(
                child: Text('Đã kích hoạt Vynex Client (.exe) kết nối máy $targetDeviceName ($targetVynexId)'),
              ),
            ],
          ),
          backgroundColor: const Color(0xFF10B981),
          duration: const Duration(seconds: 4),
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(launchResult.message),
          backgroundColor: const Color(0xFFEF4444),
        ),
      );
    }
  }

  @override
  void dispose() {
    _remoteIdController.dispose();
    _remotePasswordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final mock = MockDataService();
    final totalDevices = mock.devices.length;
    final onlineDevices = mock.devices.where((d) => d.isOnline).length;
    final pendingTickets = mock.supportRequests.where((t) => t.status == 'pending').length;
    final totalSessions = mock.sessions.length;

    final isCompact = MediaQuery.of(context).size.width < 700;

    return SingleChildScrollView(
      padding: EdgeInsets.all(isCompact ? 14 : 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header title
          Wrap(
            spacing: 12,
            runSpacing: 12,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Bảng điều khiển & Kết nối nhanh',
                    style: TextStyle(
                      fontSize: isCompact ? 18 : 22,
                      fontWeight: FontWeight.bold,
                      color: isDark ? Colors.white : const Color(0xFF0F172A),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Kiểm soát và hỗ trợ máy tính từ xa chuẩn RustDesk qua Web Dashboard',
                    style: TextStyle(
                      fontSize: 13,
                      color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                    ),
                  ),
                ],
              ),
              ElevatedButton.icon(
                onPressed: () => widget.onNavigate?.call('tickets'),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Tạo Yêu Cầu Hỗ Trợ'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppConstants.primaryBlue,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),

          // KPI Cards Row
          LayoutBuilder(
            builder: (context, constraints) {
              final isWide = constraints.maxWidth > 900;
              final isNarrow = constraints.maxWidth < 460;
              return GridView.count(
                crossAxisCount: isWide ? 4 : (isNarrow ? 1 : 2),
                crossAxisSpacing: 12,
                mainAxisSpacing: 12,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                childAspectRatio: isWide ? 2.3 : (isNarrow ? 3.2 : 1.7),
                children: [
                  _buildKpiCard(
                    context,
                    title: 'Tổng thiết bị',
                    value: '$totalDevices',
                    subtext: 'Đã đăng ký hệ thống',
                    icon: Icons.devices_rounded,
                    color: const Color(0xFF3B82F6),
                    isDark: isDark,
                  ),
                  _buildKpiCard(
                    context,
                    title: 'Máy trực tuyến',
                    value: '$onlineDevices',
                    subtext: 'Heartbeat < 1 phút',
                    icon: Icons.wifi_tethering_rounded,
                    color: const Color(0xFF10B981),
                    isDark: isDark,
                  ),
                  _buildKpiCard(
                    context,
                    title: 'Yêu cầu chờ xử lý',
                    value: '$pendingTickets',
                    subtext: 'Cần IT tiếp nhận ngay',
                    icon: Icons.pending_actions_rounded,
                    color: const Color(0xFFF59E0B),
                    isDark: isDark,
                  ),
                  _buildKpiCard(
                    context,
                    title: 'Phiên kết nối',
                    value: '$totalSessions',
                    subtext: 'Đã hoàn tất hỗ trợ',
                    icon: Icons.history_rounded,
                    color: const Color(0xFF8B5CF6),
                    isDark: isDark,
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 24),

          // Remote Connect Card (Full width for Management Dashboard)
          _buildRemoteConnectCard(context, isDark),

          const SizedBox(height: 24),

          // Recent sessions list card
          _buildRecentSessionsCard(context, isDark),
        ],
      ),
    );
  }

  Widget _buildKpiCard(
    BuildContext context, {
    required String title,
    required String value,
    required String subtext,
    required IconData icon,
    required Color color,
    required bool isDark,
  }) {
    return Card(
      color: isDark ? const Color(0xFF1E293B) : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: color.withOpacity(0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: color, size: 24),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                    ),
                  ),
                  Text(
                    value,
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                      color: isDark ? Colors.white : const Color(0xFF0F172A),
                    ),
                  ),
                  Text(
                    subtext,
                    style: TextStyle(
                      fontSize: 11,
                      color: isDark ? const Color(0xFF64748B) : const Color(0xFF94A3B8),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRemoteConnectCard(BuildContext context, bool isDark) {
    final mock = MockDataService();
    final auth = Provider.of<AuthService>(context, listen: false);

    return Card(
      color: isDark ? const Color(0xFF1E293B) : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF10B981).withOpacity(0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.cast_connected_rounded, color: Color(0xFF10B981), size: 20),
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'Điều khiển màn hình từ xa (Remote Control)',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),

            // Partner ID Input
            Text(
              'NHẬP VYNEX ID CỦA ĐỐI TÁC CẦN KẾT NỐI',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                letterSpacing: 0.8,
                color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
              ),
            ),
            const SizedBox(height: 8),
            LayoutBuilder(
              builder: (ctx, box) {
                final idField = TextField(
                  controller: _remoteIdController,
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, letterSpacing: 1),
                  decoration: InputDecoration(
                    hintText: 'Nhập Vynex ID (Ví dụ: 158 939 949)',
                    prefixIcon: const Icon(Icons.desktop_windows_rounded, size: 20),
                    filled: true,
                    fillColor: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
                  ),
                );
                final pwdField = TextField(
                  controller: _remotePasswordController,
                  obscureText: true,
                  style: const TextStyle(fontSize: 14),
                  decoration: InputDecoration(
                    hintText: 'Mật khẩu đối tác (Tùy chọn)',
                    prefixIcon: const Icon(Icons.lock_outline_rounded, size: 18),
                    filled: true,
                    fillColor: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
                  ),
                );
                if (box.maxWidth < 560) {
                  return Column(
                    children: [
                      idField,
                      const SizedBox(height: 10),
                      pwdField,
                    ],
                  );
                }
                return Row(
                  children: [
                    Expanded(flex: 6, child: idField),
                    const SizedBox(width: 10),
                    Expanded(flex: 4, child: pwdField),
                  ],
                );
              },
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () => _connectToRemote(_remoteIdController.text),
                    icon: const Icon(Icons.play_arrow_rounded, size: 18),
                    label: const Text('Kết Nối'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF10B981),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () => _connectToRemote(_remoteIdController.text, isFileTransfer: true),
                    icon: const Icon(Icons.folder_shared_rounded, size: 18),
                    label: const Text('Truyền Tệp'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppConstants.primaryBlue,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 20),

            // Recent devices list (chỉ hiển thị các máy thực tế khác)
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Thiết bị kết nối gần đây:',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
                TextButton(
                  onPressed: () => widget.onNavigate?.call('devices'),
                  child: const Text('Xem tất cả máy', style: TextStyle(fontSize: 12)),
                ),
              ],
            ),
            const SizedBox(height: 8),

            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: mock.devices
                  .where((dev) => dev.userId != auth.currentUser.userId)
                  .map((dev) {
                final isSelected = _remoteIdController.text == dev.vynexId;
                return InkWell(
                  onTap: () {
                    setState(() {
                      _remoteIdController.text = dev.vynexId;
                    });
                  },
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: isSelected
                            ? AppConstants.primaryBlue
                            : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
                        width: isSelected ? 2 : 1,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 9,
                          height: 9,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: dev.isOnline ? const Color(0xFF10B981) : const Color(0xFF94A3B8),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              dev.name,
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              dev.vynexId,
                              style: const TextStyle(fontSize: 11, color: Color(0xFF64748B), fontWeight: FontWeight.w500),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRecentSessionsCard(BuildContext context, bool isDark) {
    final mock = MockDataService();

    return Card(
      color: isDark ? const Color(0xFF1E293B) : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Lịch sử phiên hỗ trợ từ xa gần nhất',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                TextButton(
                  onPressed: () => widget.onNavigate?.call('reports'),
                  child: const Text('Xem toàn bộ lịch sử', style: TextStyle(fontSize: 12)),
                ),
              ],
            ),
            const SizedBox(height: 12),
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: mock.sessions.length,
              separatorBuilder: (context, index) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final s = mock.sessions[index];
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: AppConstants.primaryBlue.withOpacity(0.1),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.cast_connected, color: AppConstants.primaryBlue, size: 18),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${s.itName}  ➔  ${s.targetName} (${s.deviceName})',
                              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                            ),
                            Text(
                              'Vynex ID: ${s.vynexId} • Kết nối: ${s.connectionType.toUpperCase()} • Ghi chú: ${s.notes ?? "Không có"}',
                              style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                            ),
                          ],
                        ),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Row(
                            children: List.generate(
                              5,
                              (starIdx) => Icon(
                                Icons.star_rounded,
                                size: 14,
                                color: starIdx < (s.qualityScore ?? 5)
                                    ? const Color(0xFFFBBF24)
                                    : const Color(0xFFCBD5E1),
                              ),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Thời lượng: ${(s.durationSeconds ?? 0) ~/ 60} phút',
                            style: const TextStyle(fontSize: 11, color: Color(0xFF94A3B8)),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
