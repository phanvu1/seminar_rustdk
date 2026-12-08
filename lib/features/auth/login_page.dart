import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/constants.dart';
import '../../core/network/api_service.dart';
import '../../services/auth_service.dart';
import '../../shared/widgets/vynex_logo.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({Key? key}) : super(key: key);

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _obscurePassword = true;
  bool _isLoading = false;
  String _errorMessage = '';

  @override
  void dispose() {
    _usernameController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _handleLogin() async {
    setState(() {
      _isLoading = true;
      _errorMessage = '';
    });

    final auth = Provider.of<AuthService>(context, listen: false);
    final result = await auth.login(
      _usernameController.text.trim(),
      _passwordController.text.trim(),
    );

    if (!mounted) return;
    setState(() {
      _isLoading = false;
    });

    if (result['success'] != true) {
      setState(() {
        _errorMessage = result['message'] ?? 'Tên đăng nhập hoặc mật khẩu không chính xác.';
      });
    }
  }

  Future<void> _showServerConfigDialog() async {
    final api = Provider.of<ApiService>(context, listen: false);
    final urlCtrl = TextEditingController(text: api.baseUrl);
    bool isSyncing = false;
    String statusMsg = '';
    bool? statusOk;
    Map<String, dynamic>? syncedCfg = api.lastClientConfig;

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              title: const Row(
                children: [
                  Icon(Icons.dns_rounded, color: AppConstants.primaryBlue),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Cấu hình Server / VPS & Đồng bộ Client',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
              content: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                    const Text(
                      'Nhập địa chỉ API của VPS (ví dụ: http://34.87.182.49:8000 hoặc IP VPS mới). Hệ thống sẽ kiểm tra kết nối, lưu cấu hình và tự động đồng bộ ID/Relay/API/Key sang Vynex Client (vynex.exe).',
                      style: TextStyle(fontSize: 12, color: Color(0xFF94A3B8)),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: urlCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Server API URL',
                        hintText: 'http://34.87.182.49:8000',
                        prefixIcon: Icon(Icons.link_rounded, size: 18),
                        isDense: true,
                      ),
                    ),
                    if (statusMsg.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: (statusOk == true
                                  ? const Color(0xFF10B981)
                                  : const Color(0xFFEF4444))
                              .withOpacity(0.12),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: (statusOk == true
                                    ? const Color(0xFF10B981)
                                    : const Color(0xFFEF4444))
                                .withOpacity(0.4),
                          ),
                        ),
                        child: Text(
                          statusMsg,
                          style: TextStyle(
                            fontSize: 12,
                            color: statusOk == true
                                ? const Color(0xFF10B981)
                                : const Color(0xFFEF4444),
                          ),
                        ),
                      ),
                    ],
                    if (syncedCfg != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(0xFF0F172A).withOpacity(0.35),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Thông số Vynex Client đã nhận từ VPS:',
                              style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 4),
                            Text('• ID Server: ${syncedCfg?['id_server'] ?? ''}', style: const TextStyle(fontSize: 11)),
                            Text('• Relay Server: ${syncedCfg?['relay_server'] ?? ''}', style: const TextStyle(fontSize: 11)),
                            Text('• API Server: ${syncedCfg?['api_server'] ?? ''}', style: const TextStyle(fontSize: 11)),
                            Text(
                              '• Key: ${(syncedCfg?['key'] ?? '').toString().isEmpty ? '(trống)' : syncedCfg!['key']}',
                              style: const TextStyle(fontSize: 11),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: isSyncing
                      ? null
                      : () async {
                          await api.resetToDefaultServer();
                          urlCtrl.text = api.baseUrl;
                          setDialogState(() {
                            syncedCfg = null;
                            statusOk = true;
                            statusMsg = 'Đã khôi phục về Server mặc định (${api.baseUrl}).';
                          });
                        },
                  child: const Text('Mặc định'),
                ),
                TextButton(
                  onPressed: isSyncing ? null : () => Navigator.of(ctx).pop(),
                  child: const Text('Đóng'),
                ),
                ElevatedButton.icon(
                  onPressed: isSyncing
                      ? null
                      : () async {
                          setDialogState(() {
                            isSyncing = true;
                            statusMsg = '';
                          });
                          final res = await api.configureAndSyncServer(urlCtrl.text);
                          if (!ctx.mounted) return;
                          setDialogState(() {
                            isSyncing = false;
                            if (res['ok'] == true) {
                              statusOk = true;
                              syncedCfg = res['client_config'] as Map<String, dynamic>?;
                              final syncInfo = res['client_sync'] as Map<String, dynamic>?;
                              final syncNote = kIsWeb
                                  ? 'Đã lưu Server cho phiên Web.'
                                  : (syncInfo?['message'] ?? 'Đã lưu Server & cấu hình Client.');
                              statusMsg = 'Kết nối thành công tới ${res['url']}. $syncNote';
                            } else {
                              statusOk = false;
                              statusMsg = (res['error'] ?? 'Kết nối thất bại').toString();
                            }
                          });
                        },
                  icon: isSyncing
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.sync_rounded, size: 16),
                  label: const Text('Kiểm tra & Đồng bộ'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppConstants.primaryBlue,
                    foregroundColor: Colors.white,
                  ),
                ),
              ],
            );
          },
        );
      },
    );
    urlCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final api = Provider.of<ApiService>(context);

    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF0B132B) : const Color(0xFFF1F5F9),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Card(
              color: isDark ? const Color(0xFF1E293B) : Colors.white,
              elevation: 4,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(
                  color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Brand Header
                    const Center(child: VynexLogo(size: 44, showText: true)),
                    const SizedBox(height: 12),
                    Text(
                      'Hệ thống Quản trị & Hỗ trợ Từ xa',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 14,
                        color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                      ),
                    ),
                    const SizedBox(height: 28),

                    if (_errorMessage.isNotEmpty) ...[
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEE2E2),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFFF87171)),
                        ),
                        child: Text(
                          _errorMessage,
                          style: const TextStyle(color: Color(0xFFB91C1C), fontSize: 13, height: 1.4),
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],

                    // Username
                    const Text(
                      'Tên tài khoản',
                      style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      controller: _usernameController,
                      decoration: const InputDecoration(
                        hintText: 'Nhập username (admin / it / it2 / nhanvien)',
                        prefixIcon: Icon(Icons.person_outline_rounded, size: 20),
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Password
                    const Text(
                      'Mật khẩu',
                      style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      controller: _passwordController,
                      obscureText: _obscurePassword,
                      decoration: InputDecoration(
                        hintText: 'Nhập mật khẩu (mặc định: 123)',
                        prefixIcon: const Icon(Icons.lock_outline_rounded, size: 20),
                        suffixIcon: IconButton(
                          icon: Icon(
                            _obscurePassword ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                            size: 20,
                          ),
                          onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),

                    // Login button
                    SizedBox(
                      height: 44,
                      child: ElevatedButton(
                        onPressed: _isLoading ? null : _handleLogin,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppConstants.primaryBlue,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                          elevation: 0,
                        ),
                        child: _isLoading
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                              )
                            : const Text(
                                'Đăng Nhập Vào Hệ Thống',
                                style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
                              ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Divider(
                      height: 1,
                      color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              api.hasCustomServer ? Icons.cloud_done_rounded : Icons.dns_outlined,
                              size: 15,
                              color: api.hasCustomServer
                                  ? const Color(0xFF10B981)
                                  : (isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B)),
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                api.baseUrl,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                        TextButton.icon(
                          onPressed: _showServerConfigDialog,
                          icon: const Icon(Icons.tune_rounded, size: 15),
                          label: const Text('Đổi VPS / Đồng bộ', style: TextStyle(fontSize: 12)),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
