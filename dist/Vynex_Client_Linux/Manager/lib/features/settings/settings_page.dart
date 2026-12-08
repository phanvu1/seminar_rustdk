import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/constants.dart';
import '../../core/network/api_service.dart';
import '../../services/auth_service.dart';
import '../../services/mock_data_service.dart';
import '../../shared/widgets/status_badge.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({Key? key}) : super(key: key);

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late TextEditingController _apiUrlController;
  int _sessionTimeoutMinutes = 30;
  int _maxLoginAttempts = 5;
  bool _enableAutoHeartbeat = true;
  bool _enableSmartRelay = true;
  bool _isChecking = false;

  @override
  void initState() {
    super.initState();
    final api = Provider.of<ApiService>(context, listen: false);
    _apiUrlController = TextEditingController(text: api.baseUrl);
  }

  @override
  void dispose() {
    _apiUrlController.dispose();
    super.dispose();
  }

  Future<void> _testConnection() async {
    setState(() => _isChecking = true);
    final api = Provider.of<ApiService>(context, listen: false);
    final res = await api.testServerConnection(_apiUrlController.text);
    if (!mounted) return;
    setState(() => _isChecking = false);

    final ok = res['ok'] == true;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? 'Kết nối API Server thành công (${res['url']})!'
              : 'Không thể kết nối tới ${res['url']} (${res['error']}).',
        ),
        backgroundColor: ok ? const Color(0xFF10B981) : const Color(0xFFF59E0B),
      ),
    );
  }

  Future<void> _saveAndSyncServer() async {
    setState(() => _isChecking = true);
    final api = Provider.of<ApiService>(context, listen: false);
    final res = await api.configureAndSyncServer(_apiUrlController.text);
    if (!mounted) return;
    setState(() => _isChecking = false);

    if (res['ok'] == true) {
      _apiUrlController.text = (res['url'] ?? api.baseUrl).toString();
      final syncInfo = res['client_sync'] as Map<String, dynamic>?;
      final syncNote = kIsWeb
          ? 'Đã lưu cấu hình Server cho Web.'
          : (syncInfo?['message'] ?? 'Đã lưu Server & đồng bộ sang Vynex Client.');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Đã áp dụng ${res['url']}. $syncNote'),
          backgroundColor: const Color(0xFF10B981),
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text((res['error'] ?? 'Không thể kết nối Server mới').toString()),
          backgroundColor: const Color(0xFFEF4444),
        ),
      );
    }
  }

  Future<void> _resetDefaultServer() async {
    final api = Provider.of<ApiService>(context, listen: false);
    await api.resetToDefaultServer();
    if (!mounted) return;
    _apiUrlController.text = api.baseUrl;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Đã khôi phục Server mặc định (${api.baseUrl}).'),
        backgroundColor: const Color(0xFF3B82F6),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final api = Provider.of<ApiService>(context);
    final auth = Provider.of<AuthService>(context);
    final isAdmin = auth.currentUser.role == UserRole.admin;
    final mock = MockDataService();
    final isCompact = MediaQuery.of(context).size.width < 700;

    return SingleChildScrollView(
      padding: EdgeInsets.all(isCompact ? 14 : 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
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
                    'Cấu hình Hệ thống & Máy chủ (Settings)',
                    style: TextStyle(
                      fontSize: isCompact ? 18 : 22,
                      fontWeight: FontWeight.bold,
                      color: isDark ? Colors.white : const Color(0xFF0F172A),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Quản lý thông số máy chủ Rendezvous/Relay, API Gateway và chính sách bảo mật',
                    style: TextStyle(
                      fontSize: 13,
                      color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                    ),
                  ),
                ],
              ),
              ElevatedButton.icon(
                onPressed: () {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Đã lưu toàn bộ cấu hình hệ thống!'),
                      backgroundColor: Color(0xFF10B981),
                    ),
                  );
                },
                icon: const Icon(Icons.save_rounded, size: 18),
                label: const Text('Lưu Thay Đổi'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppConstants.primaryBlue,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),

          // Server Status Cards (HBBS & HBBR)
          Text(
            'TRẠNG THÁI MÁY CHỦ HỖ TRỢ TỪ XA (HBBS / HBBR)',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.bold,
              letterSpacing: 0.8,
              color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
            ),
          ),
          const SizedBox(height: 8),

          if (isCompact)
            Column(
              children: mock.serverMetrics.map((srv) {
                return Card(
                  margin: const EdgeInsets.only(bottom: 12),
                  color: isDark ? const Color(0xFF1E293B) : Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Row(
                                children: [
                                  Container(
                                    width: 8,
                                    height: 8,
                                    decoration: const BoxDecoration(
                                      color: Color(0xFF10B981),
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      srv.serverName,
                                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            StatusBadge(status: srv.status, isSmall: true),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Text('Host: ${srv.host}:${srv.port}  •  Phiên bản: ${srv.version}', style: const TextStyle(fontSize: 12, color: Color(0xFF64748B))),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('CPU: ${srv.cpuUsage}%', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                                  const SizedBox(height: 4),
                                  LinearProgressIndicator(
                                    value: (srv.cpuUsage ?? 10) / 100,
                                    color: const Color(0xFF3B82F6),
                                    backgroundColor: Colors.grey.withOpacity(0.2),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('RAM: ${srv.ramUsage}%', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                                  const SizedBox(height: 4),
                                  LinearProgressIndicator(
                                    value: (srv.ramUsage ?? 20) / 100,
                                    color: const Color(0xFF10B981),
                                    backgroundColor: Colors.grey.withOpacity(0.2),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              }).toList(),
            )
          else
            Row(
              children: mock.serverMetrics.map((srv) {
              return Expanded(
                child: Card(
                  margin: const EdgeInsets.only(right: 16),
                  color: isDark ? const Color(0xFF1E293B) : Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Row(
                              children: [
                                Container(
                                  width: 8,
                                  height: 8,
                                  decoration: const BoxDecoration(
                                    color: Color(0xFF10B981),
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(srv.serverName, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                              ],
                            ),
                            StatusBadge(status: srv.status, isSmall: true),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Text('Host: ${srv.host}:${srv.port}  •  Phiên bản: ${srv.version}', style: const TextStyle(fontSize: 12, color: Color(0xFF64748B))),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('CPU: ${srv.cpuUsage}%', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                                  const SizedBox(height: 4),
                                  LinearProgressIndicator(
                                    value: (srv.cpuUsage ?? 10) / 100,
                                    color: const Color(0xFF3B82F6),
                                    backgroundColor: Colors.grey.withOpacity(0.2),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('RAM: ${srv.ramUsage}%', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                                  const SizedBox(height: 4),
                                  LinearProgressIndicator(
                                    value: (srv.ramUsage ?? 20) / 100,
                                    color: const Color(0xFF10B981),
                                    backgroundColor: Colors.grey.withOpacity(0.2),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }).toList(),
          ),

          const SizedBox(height: 24),

          // API Gateway & Smart Fallback Config
          Card(
            color: isDark ? const Color(0xFF1E293B) : Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
            ),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      const Icon(Icons.api_rounded, color: AppConstants.primaryBlue),
                      const Text(
                        'Cấu hình Kết nối API Backend & Cơ chế Smart Fallback',
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                      ),
                      StatusBadge(
                        status: api.isBackendConnected ? 'online' : 'pending',
                        customLabel: api.isBackendConnected ? 'FastAPI Live (Port 8000)' : 'Chế độ Demo Fallback',
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Hệ thống tự động thăm dò kết nối tới Backend FastAPI. Nếu server chưa khởi động hoặc chưa mở DB, Vynex tự động kích hoạt bộ đệm Smart Fallback để bạn demo đầy đủ tính năng mà không bị ngắt quãng.',
                    style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      SizedBox(
                        width: isCompact ? double.infinity : 360,
                        child: TextField(
                          controller: _apiUrlController,
                          readOnly: !isAdmin,
                          decoration: const InputDecoration(
                            labelText: 'Server API Base URL',
                            hintText: 'http://34.87.182.49:8000',
                            isDense: true,
                          ),
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: _isChecking ? null : _testConnection,
                        icon: _isChecking
                            ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.network_check_rounded, size: 16),
                        label: const Text('Kiểm Tra'),
                      ),
                      if (isAdmin) ...[
                        ElevatedButton.icon(
                          onPressed: _isChecking ? null : _saveAndSyncServer,
                          icon: const Icon(Icons.sync_rounded, size: 16),
                          label: const Text('Lưu & Đồng bộ Client'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppConstants.primaryBlue,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          ),
                        ),
                        TextButton(
                          onPressed: _isChecking ? null : _resetDefaultServer,
                          child: const Text('Mặc định'),
                        ),
                      ],
                    ],
                  ),
                  if (!isAdmin) ...[
                    const SizedBox(height: 10),
                    const Text(
                      'Chỉ Quản trị viên (Admin) mới có quyền đổi Server / VPS sau khi đăng nhập. Để chuyển VPS trước khi đăng nhập, vui lòng dùng nút "Đổi VPS / Đồng bộ" tại màn hình Đăng nhập.',
                      style: TextStyle(fontSize: 12, color: Color(0xFFF59E0B)),
                    ),
                  ],
                  if (api.lastClientConfig != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                        ),
                      ),
                      child: Wrap(
                        spacing: 16,
                        runSpacing: 4,
                        children: [
                          Text('ID: ${api.lastClientConfig?['id_server'] ?? ''}', style: const TextStyle(fontSize: 12)),
                          Text('Relay: ${api.lastClientConfig?['relay_server'] ?? ''}', style: const TextStyle(fontSize: 12)),
                          Text('API: ${api.lastClientConfig?['api_server'] ?? ''}', style: const TextStyle(fontSize: 12)),
                          Text('Key: ${api.lastClientConfig?['key'] ?? ''}', style: const TextStyle(fontSize: 12)),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),

          const SizedBox(height: 24),

          // Security & Timeout Parameters
          Card(
            color: isDark ? const Color(0xFF1E293B) : Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
            ),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Chính sách Bảo mật & Thời gian chờ phiên (Security Policies)',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Timeout phiên điều khiển từ xa (phút):', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                            const SizedBox(height: 6),
                            DropdownButtonFormField<int>(
                              value: _sessionTimeoutMinutes,
                              decoration: const InputDecoration(isDense: true),
                              items: const [
                                DropdownMenuItem(value: 15, child: Text('15 phút')),
                                DropdownMenuItem(value: 30, child: Text('30 phút (Mặc định)')),
                                DropdownMenuItem(value: 60, child: Text('60 phút')),
                                DropdownMenuItem(value: 120, child: Text('120 phút (2 giờ)')),
                              ],
                              onChanged: (v) {
                                if (v != null) setState(() => _sessionTimeoutMinutes = v);
                              },
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Giới hạn số lần đăng nhập sai tối đa:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                            const SizedBox(height: 6),
                            DropdownButtonFormField<int>(
                              value: _maxLoginAttempts,
                              decoration: const InputDecoration(isDense: true),
                              items: const [
                                DropdownMenuItem(value: 3, child: Text('3 lần (Khóa sau 3 lần)')),
                                DropdownMenuItem(value: 5, child: Text('5 lần (Khuyên dùng)')),
                                DropdownMenuItem(value: 10, child: Text('10 lần')),
                              ],
                              onChanged: (v) {
                                if (v != null) setState(() => _maxLoginAttempts = v);
                              },
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  SwitchListTile(
                    title: const Text('Tự động Heartbeat Ping định kỳ 15 giây với HBBS Server', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
                    subtitle: const Text('Cập nhật trạng thái Online/Offline theo thời gian thực', style: TextStyle(fontSize: 12)),
                    value: _enableAutoHeartbeat,
                    activeColor: AppConstants.primaryBlue,
                    contentPadding: EdgeInsets.zero,
                    onChanged: (v) => setState(() => _enableAutoHeartbeat = v),
                  ),
                  SwitchListTile(
                    title: const Text('Tự động chuyển tiếp Relay HBBR khi kết nối Direct P2P thất bại', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
                    subtitle: const Text('Bảo đảm phiên hỗ trợ luôn thông suốt qua NAT firewall', style: TextStyle(fontSize: 12)),
                    value: _enableSmartRelay,
                    activeColor: AppConstants.primaryBlue,
                    contentPadding: EdgeInsets.zero,
                    onChanged: (v) => setState(() => _enableSmartRelay = v),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
