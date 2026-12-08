import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../shared/utils/platform_helper.dart';
import '../../core/constants.dart';
import '../../core/network/api_service.dart';
import '../../models/device_model.dart';
import '../../services/auth_service.dart';
import '../../services/permission_service.dart';
import '../../services/mock_data_service.dart';
import '../../services/vynex_launcher_service.dart';
import '../../shared/widgets/search_filter_bar.dart';
import '../../shared/widgets/status_badge.dart';
import '../../shared/widgets/tofu_password_dialog.dart';

class DevicesPage extends StatefulWidget {
  const DevicesPage({Key? key}) : super(key: key);

  @override
  State<DevicesPage> createState() => _DevicesPageState();
}

class _DevicesPageState extends State<DevicesPage> {
  String _searchQuery = '';
  String _branchFilter = 'all';
  String _departmentFilter = 'all';
  String _typeFilter = 'all';
  String _statusFilter = 'all';
  Timer? _refreshTimer;
  bool _isRefreshing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _fetchDevices();
      _refreshTimer = Timer.periodic(const Duration(seconds: 4), (_) {
        if (mounted) _fetchDevices(isSilent: true);
      });
    });
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    super.dispose();
  }

  Future<void> _fetchDevices({bool isSilent = false}) async {
    if (!isSilent) setState(() => _isRefreshing = true);
    final api = Provider.of<ApiService>(context, listen: false);
    await api.getDevices();
    if (mounted) {
      setState(() => _isRefreshing = false);
    }
  }

  String _formatIpWithPeer(String? ip) {
    if (ip == null || ip.isEmpty) return 'N/A';
    final trimmed = ip.trim();
    final match = RegExp(r'^10\.13\.13\.(\d+)$').firstMatch(trimmed);
    if (match != null) {
      final octet = int.tryParse(match.group(1)!);
      if (octet != null) {
        if (octet == 1) return '$trimmed (Gateway / Server)';
        return '$trimmed (Peer ${octet - 1})';
      }
    }
    return trimmed;
  }

  String _peerToVpnIp(int peer) {
    final oct3 = (peer + 1) ~/ 254;
    final oct4 = ((peer + 1) % 254) + 1;
    return '10.13.$oct3.$oct4';
  }

  String? _vpnIpToPeer(String ip) {
    final match = RegExp(r'^10\.13\.(\d+)\.(\d+)$').firstMatch(ip.trim());
    if (match == null) return null;
    final oct3 = int.tryParse(match.group(1)!);
    final oct4 = int.tryParse(match.group(2)!);
    if (oct3 == null || oct4 == null || oct4 < 1) return null;
    final peer = (oct3 * 254) + (oct4 - 1) - 1;
    return peer > 0 ? '$peer' : null;
  }

  void _showVpnConfigDialog(BuildContext context, Map<String, dynamic> vpnPeer) {
    final conf = (vpnPeer['conf_content'] ?? '').toString();
    final ipAddr = (vpnPeer['ip_address'] ?? '').toString();
    final fileName = (vpnPeer['filename'] ?? 'vynex_peer.conf').toString();

    showDialog(
      context: context,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        return AlertDialog(
          backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
          title: const Row(
            children: [
              Icon(Icons.vpn_key_rounded, color: Color(0xFF10B981)),
              SizedBox(width: 10),
              Expanded(child: Text('Đã Cấp Phát Peer WireGuard VPN')),
            ],
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'IP VPN được cấp tự động: $ipAddr',
                  style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF10B981)),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Peer đã được nạp nóng vào wg0 (0 giây gián đoạn). Lưu hoặc sao chép cấu hình dưới đây để nạp vào máy trạm:',
                  style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                ),
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1)),
                  ),
                  child: SelectableText(
                    conf,
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: conf));
                if (ctx.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Đã sao chép cấu hình WireGuard!')),
                  );
                }
              },
              icon: const Icon(Icons.copy_rounded, size: 16),
              label: const Text('Copy .conf'),
            ),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF10B981),
                foregroundColor: Colors.white,
              ),
              onPressed: () async {
                final savedPath = await saveBytesToDownloads(fileName, utf8.encode(conf));
                if (ctx.mounted) {
                  Navigator.pop(ctx);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Đã lưu file VPN tại: $savedPath'),
                      backgroundColor: const Color(0xFF10B981),
                    ),
                  );
                }
              },
              icon: const Icon(Icons.download_rounded, size: 16),
              label: Text('Lưu $fileName'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Đóng'),
            ),
          ],
        );
      },
    );
  }

  Future<void> _showAddDeviceDialog(BuildContext context) async {
    final api = Provider.of<ApiService>(context, listen: false);
    // Đồng bộ danh sách người dùng và phòng ban mới nhất từ Server
    await Future.wait([
      api.getUsers(),
      api.getBranches(),
      api.getDepartments(),
      api.getDevices(),
    ]);
    if (!mounted) return;

    final mock = MockDataService();
    final nameController = TextEditingController();
    final vynexIdController = TextEditingController();

    // Cho phép nhập tay số Peer tự do (tự động tính IP nội bộ 10.13.x.y theo cấu hình /16)
    final peerController = TextEditingController(text: '1');
    final ipController = TextEditingController(text: _peerToVpnIp(1));

    String selectedType = 'desktop';
    String selectedOs = 'Windows 11 Pro';
    bool autoProvisionVpn = true;

    // Ưu tiên chọn nhân viên mới nhất (không phải Admin)
    final nonAdmins = mock.users.where((u) => u.userId != 1).toList();
    int selectedUser = nonAdmins.isNotEmpty
        ? nonAdmins.last.userId
        : (mock.users.isNotEmpty ? mock.users.first.userId : 1);

    final initialUser = mock.users.firstWhere(
      (u) => u.userId == selectedUser,
      orElse: () => mock.users.first,
    );
    int selectedDept = initialUser.departmentId ?? (mock.departments.isNotEmpty ? mock.departments.first.departmentId : 1);
    int? selectedBranch = mock.branches.any((b) => b.branchId == initialUser.branchId)
        ? initialUser.branchId
        : (mock.branches.isNotEmpty ? mock.branches.first.branchId : null);

    showDialog(
      context: context,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
              title: const Row(
                children: [
                  Icon(Icons.add_to_queue_rounded, color: AppConstants.primaryBlue),
                  SizedBox(width: 10),
                  Expanded(child: Text('Đăng Ký Thiết Bị Mới Vào Hệ Thống')),
                ],
              ),
              content: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Tên thiết bị:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                      const SizedBox(height: 6),
                      TextField(
                        controller: nameController,
                        decoration: const InputDecoration(
                          hintText: 'Ví dụ: Máy của Bảo (Kế toán)',
                          isDense: true,
                        ),
                        onChanged: (val) {
                          final lower = val.toLowerCase();
                          if (lower.contains('ubuntu') || lower.contains('linux') || lower.contains('mai')) {
                            setDialogState(() => selectedOs = 'Ubuntu Linux 24.04 LTS');
                          } else if (lower.contains('mac') || lower.contains('apple')) {
                            setDialogState(() => selectedOs = 'macOS Sonoma / Sequoia');
                          }
                        },
                      ),
                      const SizedBox(height: 14),

                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          const Expanded(
                            child: Text(
                              'Vynex ID (Mã kết nối RustDesk/Vynex):',
                              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                            ),
                          ),
                          TextButton.icon(
                            onPressed: () {
                              setDialogState(() {
                                vynexIdController.text =
                                    '${100 + (DateTime.now().millisecond * 7) % 800} ${(DateTime.now().microsecond * 3) % 900} ${(DateTime.now().millisecond * 11) % 900}';
                              });
                            },
                            icon: const Icon(Icons.refresh, size: 14),
                            label: const Text('Tạo ID mẫu', style: TextStyle(fontSize: 11)),
                            style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        controller: vynexIdController,
                        decoration: const InputDecoration(
                          hintText: '9 chữ số hiển thị trên máy đối tác (ví dụ: 93 643 131)',
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 14),

                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('Loại máy:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                                const SizedBox(height: 6),
                                DropdownButtonFormField<String>(
                                  value: selectedType,
                                  decoration: const InputDecoration(isDense: true),
                                  items: const [
                                    DropdownMenuItem(value: 'desktop', child: Text('Desktop (Máy bàn)')),
                                    DropdownMenuItem(value: 'laptop', child: Text('Laptop (Máy xách tay)')),
                                    DropdownMenuItem(value: 'server', child: Text('Server (Máy chủ)')),
                                  ],
                                  onChanged: (v) {
                                    if (v != null) setDialogState(() => selectedType = v);
                                  },
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('Phòng ban:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                                const SizedBox(height: 6),
                                DropdownButtonFormField<int>(
                                  value: selectedDept,
                                  isExpanded: true,
                                  decoration: const InputDecoration(isDense: true),
                                  items: mock.departments.map((d) {
                                    return DropdownMenuItem<int>(
                                      value: d.departmentId,
                                      child: Text(d.name, overflow: TextOverflow.ellipsis),
                                    );
                                  }).toList(),
                                  onChanged: (v) {
                                    if (v != null) setDialogState(() => selectedDept = v);
                                  },
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),

                      const Text('Hệ điều hành (OS):', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                      const SizedBox(height: 6),
                      DropdownButtonFormField<String>(
                        value: selectedOs,
                        isExpanded: true,
                        decoration: const InputDecoration(isDense: true),
                        items: const [
                          DropdownMenuItem(value: 'Windows 11 Pro', child: Text('Windows 11 Pro')),
                          DropdownMenuItem(value: 'Ubuntu Linux 24.04 LTS', child: Text('Ubuntu Linux 24.04 LTS')),
                          DropdownMenuItem(value: 'Ubuntu Linux 22.04 LTS', child: Text('Ubuntu Linux 22.04 LTS')),
                          DropdownMenuItem(value: 'macOS Sonoma / Sequoia', child: Text('macOS Sonoma / Sequoia')),
                          DropdownMenuItem(value: 'Windows 10 Pro', child: Text('Windows 10 Pro')),
                          DropdownMenuItem(value: 'Windows Server 2022', child: Text('Windows Server 2022')),
                          DropdownMenuItem(value: 'Linux khác', child: Text('Linux khác')),
                        ],
                        onChanged: (v) {
                          if (v != null) setDialogState(() => selectedOs = v);
                        },
                      ),
                      const SizedBox(height: 14),

                      CheckboxListTile(
                        value: autoProvisionVpn,
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        title: const Text(
                          'Tự động cấp IP & tạo file WireGuard VPN mới (IPAM)',
                          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                        ),
                        subtitle: const Text(
                          'Tự chọn IP trống tiếp theo (từ 10.13.13.4+), chống trùng và nạp nóng vào wg0',
                          style: TextStyle(fontSize: 11),
                        ),
                        onChanged: (v) => setDialogState(() => autoProvisionVpn = v ?? true),
                      ),
                      if (!autoProvisionVpn) ...[
                        const SizedBox(height: 8),
                        Row(
                        children: [
                          Expanded(
                            flex: 2,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('Số Peer (Nhập tay):', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                                const SizedBox(height: 6),
                                TextField(
                                  controller: peerController,
                                  keyboardType: TextInputType.number,
                                  decoration: const InputDecoration(
                                    hintText: '7, 25, 100...',
                                    prefixText: 'Peer ',
                                    isDense: true,
                                  ),
                                  onChanged: (val) {
                                    final n = int.tryParse(val.trim());
                                    if (n != null && n > 0) {
                                      ipController.text = _peerToVpnIp(n);
                                    }
                                  },
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            flex: 3,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('Địa chỉ IP VPN nội bộ:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                                const SizedBox(height: 6),
                                TextField(
                                  controller: ipController,
                                  decoration: InputDecoration(
                                    hintText: '10.13.0.x hoặc IP bất kỳ',
                                    helperText: 'Tự động tính theo Peer hoặc nhập tay tùy ý',
                                    helperStyle: TextStyle(fontSize: 11, color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B)),
                                    isDense: true,
                                  ),
                                  onChanged: (val) {
                                    final p = _vpnIpToPeer(val);
                                    if (p != null) {
                                      peerController.text = p;
                                    }
                                  },
                                ),
                              ],
                            ),
                          ),
                        ],
                        ),
                      ],
                      const SizedBox(height: 14),

                      const Text('Gán cho nhân viên sử dụng:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                      const SizedBox(height: 6),
                      DropdownButtonFormField<int>(
                        value: selectedUser,
                        isExpanded: true,
                        decoration: const InputDecoration(isDense: true),
                        items: mock.users.map((u) {
                          return DropdownMenuItem<int>(
                            value: u.userId,
                            child: Text(
                              '${u.fullName} (@${u.username})${u.userId == 1 ? " [ADMIN]" : ""}',
                              style: TextStyle(
                                fontWeight: u.userId == 1 ? FontWeight.bold : FontWeight.normal,
                                color: u.userId == 1 ? const Color(0xFFEF4444) : null,
                              ),
                            ),
                          );
                        }).toList(),
                        onChanged: (v) {
                          if (v != null) {
                            setDialogState(() {
                              selectedUser = v;
                              final u = mock.users.firstWhere((user) => user.userId == v, orElse: () => mock.users.first);
                              if (u.departmentId != null) {
                                selectedDept = u.departmentId!;
                              }
                              if (u.branchId != null && mock.branches.any((b) => b.branchId == u.branchId)) {
                                selectedBranch = u.branchId;
                              }
                            });
                          }
                        },
                      ),
                      const SizedBox(height: 14),

                      const Text('Trụ sở lắp đặt:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                      const SizedBox(height: 6),
                      DropdownButtonFormField<int?>(
                        value: selectedBranch,
                        isExpanded: true,
                        decoration: const InputDecoration(isDense: true),
                        items: [
                          const DropdownMenuItem<int?>(value: null, child: Text('Chưa gán trụ sở')),
                          ...mock.branches.map((b) => DropdownMenuItem<int?>(
                                value: b.branchId,
                                child: Text('${b.name} (${b.code})', overflow: TextOverflow.ellipsis),
                              )),
                        ],
                        onChanged: (v) => setDialogState(() => selectedBranch = v),
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Hủy'),
                ),
                ElevatedButton(
                  onPressed: () async {
                    if (nameController.text.trim().isEmpty) return;
                    final payload = {
                      'device_name': nameController.text.trim(),
                      'rustdesk_id': vynexIdController.text.trim(),
                      'user_id': selectedUser,
                      'department_id': selectedDept,
                      'branch_id': selectedBranch,
                      'device_type': selectedType,
                      'os_name': selectedOs,
                      'ip_address': autoProvisionVpn ? null : ipController.text.trim(),
                      'auto_provision_vpn': autoProvisionVpn,
                    };
                    Map<String, dynamic>? vpnPeer;
                    if (autoProvisionVpn) {
                      final res = await api.createDeviceWithVpn(payload);
                      if (res != null && res['vpn_peer'] is Map<String, dynamic>) {
                        vpnPeer = res['vpn_peer'] as Map<String, dynamic>;
                      }
                    } else {
                      await api.createDevice(payload);
                    }
                    if (!mounted) return;
                    Navigator.pop(ctx);
                    setState(() {});
                    if (vpnPeer != null) {
                      _showVpnConfigDialog(context, vpnPeer);
                    } else {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Đã lưu và kích hoạt thiết bị thành công!'),
                          backgroundColor: Color(0xFF10B981),
                        ),
                      );
                    }
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppConstants.primaryBlue,
                    foregroundColor: Colors.white,
                  ),
                  child: const Text('Thêm Thiết Bị'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _showEditDeviceDialog(BuildContext context, DeviceModel device) async {
    final api = Provider.of<ApiService>(context, listen: false);
    await Future.wait([
      api.getUsers(),
      api.getBranches(),
      api.getDepartments(),
    ]);
    if (!mounted) return;

    final mock = MockDataService();
    final nameController = TextEditingController(text: device.name);
    final vynexIdController = TextEditingController(text: device.vynexId);
    final ipController = TextEditingController(text: device.ipAddress ?? '');
    String selectedType = device.deviceType;
    String selectedOs = device.osName ?? 'Windows 11 Pro';
    int selectedDept = device.departmentId ?? (mock.departments.isNotEmpty ? mock.departments.first.departmentId : 1);
    int? selectedBranch = mock.branches.any((b) => b.branchId == device.branchId) ? device.branchId : null;
    int selectedUser = device.userId ?? (mock.users.isNotEmpty ? mock.users.first.userId : 1);

    final initialPeer = (device.ipAddress != null ? _vpnIpToPeer(device.ipAddress!) : null) ?? '';
    final peerController = TextEditingController(text: initialPeer);

    showDialog(
      context: context,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
              title: const Row(
                children: [
                  Icon(Icons.edit_note_rounded, color: AppConstants.primaryBlue),
                  SizedBox(width: 10),
                  Expanded(child: Text('Chỉnh Sửa Thông Tin Thiết Bị')),
                ],
              ),
              content: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Tên thiết bị:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                      const SizedBox(height: 6),
                      TextField(
                        controller: nameController,
                        decoration: const InputDecoration(isDense: true),
                      ),
                      const SizedBox(height: 14),

                      const Text('Vynex ID (Mã kết nối RustDesk/Vynex):', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                      const SizedBox(height: 6),
                      TextField(
                        controller: vynexIdController,
                        decoration: const InputDecoration(isDense: true),
                      ),
                      const SizedBox(height: 14),

                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('Loại máy:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                                const SizedBox(height: 6),
                                DropdownButtonFormField<String>(
                                  value: selectedType,
                                  decoration: const InputDecoration(isDense: true),
                                  items: const [
                                    DropdownMenuItem(value: 'desktop', child: Text('Desktop (Máy bàn)')),
                                    DropdownMenuItem(value: 'laptop', child: Text('Laptop (Máy xách tay)')),
                                    DropdownMenuItem(value: 'server', child: Text('Server (Máy chủ)')),
                                  ],
                                  onChanged: (v) {
                                    if (v != null) setDialogState(() => selectedType = v);
                                  },
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('Phòng ban:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                                const SizedBox(height: 6),
                                DropdownButtonFormField<int>(
                                  value: selectedDept,
                                  isExpanded: true,
                                  decoration: const InputDecoration(isDense: true),
                                  items: mock.departments.map((d) {
                                    return DropdownMenuItem<int>(
                                      value: d.departmentId,
                                      child: Text(d.name, overflow: TextOverflow.ellipsis),
                                    );
                                  }).toList(),
                                  onChanged: (v) {
                                    if (v != null) setDialogState(() => selectedDept = v);
                                  },
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),

                      const Text('Hệ điều hành (OS):', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                      const SizedBox(height: 6),
                      DropdownButtonFormField<String>(
                        value: selectedOs,
                        isExpanded: true,
                        decoration: const InputDecoration(isDense: true),
                        items: const [
                          DropdownMenuItem(value: 'Windows 11 Pro', child: Text('Windows 11 Pro')),
                          DropdownMenuItem(value: 'Ubuntu Linux 24.04 LTS', child: Text('Ubuntu Linux 24.04 LTS')),
                          DropdownMenuItem(value: 'Ubuntu Linux 22.04 LTS', child: Text('Ubuntu Linux 22.04 LTS')),
                          DropdownMenuItem(value: 'macOS Sonoma / Sequoia', child: Text('macOS Sonoma / Sequoia')),
                          DropdownMenuItem(value: 'Windows 10 Pro', child: Text('Windows 10 Pro')),
                          DropdownMenuItem(value: 'Windows Server 2022', child: Text('Windows Server 2022')),
                          DropdownMenuItem(value: 'Linux khác', child: Text('Linux khác')),
                        ],
                        onChanged: (v) {
                          if (v != null) setDialogState(() => selectedOs = v);
                        },
                      ),
                      const SizedBox(height: 14),

                      Row(
                        children: [
                          Expanded(
                            flex: 2,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('Số Peer (Nhập tay):', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                                const SizedBox(height: 6),
                                TextField(
                                  controller: peerController,
                                  keyboardType: TextInputType.number,
                                  decoration: const InputDecoration(
                                    hintText: '7, 25, 100...',
                                    prefixText: 'Peer ',
                                    isDense: true,
                                  ),
                                  onChanged: (val) {
                                    final n = int.tryParse(val.trim());
                                    if (n != null && n > 0) {
                                      ipController.text = _peerToVpnIp(n);
                                    }
                                  },
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            flex: 3,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('Địa chỉ IP VPN nội bộ:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                                const SizedBox(height: 6),
                                TextField(
                                  controller: ipController,
                                  decoration: InputDecoration(
                                    hintText: '10.13.0.x hoặc IP bất kỳ',
                                    helperText: 'Tự động tính theo Peer hoặc nhập tay tùy ý',
                                    helperStyle: TextStyle(fontSize: 11, color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B)),
                                    isDense: true,
                                  ),
                                  onChanged: (val) {
                                    final p = _vpnIpToPeer(val);
                                    if (p != null) {
                                      peerController.text = p;
                                    }
                                  },
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),

                      const Text('Gán cho nhân viên sử dụng:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                      const SizedBox(height: 6),
                      DropdownButtonFormField<int>(
                        value: selectedUser,
                        isExpanded: true,
                        decoration: const InputDecoration(isDense: true),
                        items: mock.users.map((u) {
                          return DropdownMenuItem<int>(
                            value: u.userId,
                            child: Text(
                              '${u.fullName} (@${u.username})${u.userId == 1 ? " [ADMIN]" : ""}',
                              style: TextStyle(
                                fontWeight: u.userId == 1 ? FontWeight.bold : FontWeight.normal,
                                color: u.userId == 1 ? const Color(0xFFEF4444) : null,
                              ),
                            ),
                          );
                        }).toList(),
                        onChanged: (v) {
                          if (v != null) {
                            setDialogState(() {
                              selectedUser = v;
                              final u = mock.users.firstWhere((user) => user.userId == v, orElse: () => mock.users.first);
                              if (u.departmentId != null) {
                                selectedDept = u.departmentId!;
                              }
                              if (u.branchId != null && mock.branches.any((b) => b.branchId == u.branchId)) {
                                selectedBranch = u.branchId;
                              }
                            });
                          }
                        },
                      ),
                      const SizedBox(height: 14),

                      const Text('Thuộc Trụ sở:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                      const SizedBox(height: 6),
                      DropdownButtonFormField<int?>(
                        value: selectedBranch,
                        isExpanded: true,
                        decoration: const InputDecoration(isDense: true),
                        items: [
                          const DropdownMenuItem<int?>(value: null, child: Text('Chưa gán trụ sở')),
                          ...mock.branches.map((b) => DropdownMenuItem<int?>(
                                value: b.branchId,
                                child: Text('${b.name} (${b.code})', overflow: TextOverflow.ellipsis),
                              )),
                        ],
                        onChanged: (v) => setDialogState(() => selectedBranch = v),
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Hủy'),
                ),
                ElevatedButton(
                  onPressed: () async {
                    if (nameController.text.trim().isEmpty) return;
                    await api.updateDevice(device.deviceId, {
                      'device_name': nameController.text.trim(),
                      'rustdesk_id': vynexIdController.text.trim(),
                      'user_id': selectedUser,
                      'department_id': selectedDept,
                      'branch_id': selectedBranch ?? 0,
                      'device_type': selectedType,
                      'os_name': selectedOs,
                      'ip_address': ipController.text.trim(),
                    });
                    if (!mounted) return;
                    Navigator.pop(ctx);
                    setState(() {});
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Đã cập nhật thông tin thiết bị thành công!'),
                        backgroundColor: Color(0xFF10B981),
                      ),
                    );
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppConstants.primaryBlue,
                    foregroundColor: Colors.white,
                  ),
                  child: const Text('Lưu Thay Đổi'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _showDeleteConfirm(BuildContext context, DeviceModel device) {
    final api = Provider.of<ApiService>(context, listen: false);
    showDialog(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          title: const Text('Xác nhận xóa thiết bị'),
          content: Text('Bạn có chắc chắn muốn xóa "${device.name}" (${device.vynexId}) khỏi danh sách quản lý?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Hủy'),
            ),
            ElevatedButton(
              onPressed: () async {
                final ok = await api.deleteDevice(device.deviceId);
                if (!mounted) return;
                Navigator.pop(ctx);
                MockDataService().devices.removeWhere((d) => d.deviceId == device.deviceId);
                setState(() {});
                _fetchDevices(isSilent: true);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(ok ? 'Đã xóa thiết bị thành công!' : 'Xóa thiết bị thất bại'),
                    backgroundColor: ok ? const Color(0xFF10B981) : const Color(0xFFEF4444),
                  ),
                );
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFEF4444),
                foregroundColor: Colors.white,
              ),
              child: const Text('Xóa'),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final mock = MockDataService();

    List<DeviceModel> devices = List.from(mock.devices);

    // Apply Filters
    if (_branchFilter != 'all') {
      devices = devices.where((d) => d.branchId.toString() == _branchFilter).toList();
    }
    if (_departmentFilter != 'all') {
      devices = devices.where((d) => d.departmentId.toString() == _departmentFilter).toList();
    }
    if (_typeFilter != 'all') {
      devices = devices.where((d) => d.deviceType.toLowerCase() == _typeFilter.toLowerCase()).toList();
    }
    if (_statusFilter != 'all') {
      devices = devices.where((d) => d.status.toLowerCase() == _statusFilter.toLowerCase()).toList();
    }
    if (_searchQuery.isNotEmpty) {
      devices = devices.where((d) {
        final q = _searchQuery.toLowerCase();
        return d.name.toLowerCase().contains(q) ||
            d.vynexId.toLowerCase().contains(q) ||
            (d.userName ?? '').toLowerCase().contains(q) ||
            (d.branchName ?? '').toLowerCase().contains(q) ||
            (d.ipAddress ?? '').contains(q);
      }).toList();
    }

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
                    'Quản lý Thiết bị (Devices Management)',
                    style: TextStyle(
                      fontSize: isCompact ? 18 : 22,
                      fontWeight: FontWeight.bold,
                      color: isDark ? Colors.white : const Color(0xFF0F172A),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Toàn bộ máy trạm, máy tính xách tay và máy chủ kết nối hệ thống Vynex',
                    style: TextStyle(
                      fontSize: 13,
                      color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                    ),
                  ),
                ],
              ),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: _isRefreshing ? null : () => _fetchDevices(),
                    icon: _isRefreshing
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.sync_rounded, size: 18),
                    label: Text(_isRefreshing ? 'Đang đồng bộ...' : 'Làm Mới Trạng Thái'),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                  ),
                  ElevatedButton.icon(
                    onPressed: () => _showAddDeviceDialog(context),
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('Thêm Thiết Bị Mới'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppConstants.primaryBlue,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 20),

          // Search & Filters Row
          SearchFilterBar(
            hintText: 'Tìm theo tên máy, Vynex ID, IP, nhân viên...',
            onSearchChanged: (v) => setState(() => _searchQuery = v),
            filterActions: [
              // Branch filter
              DropdownButton<String>(
                value: _branchFilter == 'all' ||
                        mock.branches.any((b) => b.branchId.toString() == _branchFilter)
                    ? _branchFilter
                    : 'all',
                underline: const SizedBox(),
                dropdownColor: isDark ? const Color(0xFF1E293B) : Colors.white,
                items: [
                  const DropdownMenuItem(value: 'all', child: Text('Tất cả trụ sở')),
                  ...mock.branches.map(
                    (b) => DropdownMenuItem(value: b.branchId.toString(), child: Text(b.name)),
                  ),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _branchFilter = v);
                },
              ),
              const SizedBox(width: 8),

              // Dept filter
              DropdownButton<String>(
                value: _departmentFilter,
                underline: const SizedBox(),
                dropdownColor: isDark ? const Color(0xFF1E293B) : Colors.white,
                items: [
                  const DropdownMenuItem(value: 'all', child: Text('Tất cả phòng ban')),
                  ...mock.departments.map(
                    (d) => DropdownMenuItem(value: d.departmentId.toString(), child: Text(d.name)),
                  ),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _departmentFilter = v);
                },
              ),
              const SizedBox(width: 8),

              // Device Type filter
              DropdownButton<String>(
                value: _typeFilter,
                underline: const SizedBox(),
                dropdownColor: isDark ? const Color(0xFF1E293B) : Colors.white,
                items: const [
                  DropdownMenuItem(value: 'all', child: Text('Tất cả loại máy')),
                  DropdownMenuItem(value: 'desktop', child: Text('Desktop (Máy bàn)')),
                  DropdownMenuItem(value: 'laptop', child: Text('Laptop')),
                  DropdownMenuItem(value: 'server', child: Text('Server (Máy chủ)')),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _typeFilter = v);
                },
              ),
              const SizedBox(width: 8),

              // Status filter
              DropdownButton<String>(
                value: _statusFilter,
                underline: const SizedBox(),
                dropdownColor: isDark ? const Color(0xFF1E293B) : Colors.white,
                items: const [
                  DropdownMenuItem(value: 'all', child: Text('Tất cả trạng thái')),
                  DropdownMenuItem(value: 'online', child: Text('Trực tuyến (Online)')),
                  DropdownMenuItem(value: 'offline', child: Text('Ngoại tuyến (Offline)')),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _statusFilter = v);
                },
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Devices Data Table Card
          Card(
            color: isDark ? const Color(0xFF1E293B) : Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
            ),
            child: ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: devices.length,
              separatorBuilder: (context, index) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final dev = devices[index];
                IconData typeIcon = Icons.computer_rounded;
                final osLower = (dev.osName ?? '').toLowerCase();
                if (osLower.contains('ubuntu') || osLower.contains('linux')) {
                  typeIcon = Icons.terminal_rounded;
                } else if (osLower.contains('mac') || osLower.contains('apple')) {
                  typeIcon = Icons.laptop_mac_rounded;
                } else if (dev.deviceType == 'laptop') {
                  typeIcon = Icons.laptop_windows_rounded;
                } else if (dev.deviceType == 'server') {
                  typeIcon = Icons.dns_rounded;
                } else {
                  typeIcon = Icons.desktop_windows_rounded;
                }

                final iconAvatar = Stack(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: dev.isOnline
                            ? AppConstants.primaryBlue.withOpacity(0.12)
                            : Colors.grey.withOpacity(0.12),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        typeIcon,
                        color: dev.isOnline ? AppConstants.primaryBlue : Colors.grey,
                        size: 24,
                      ),
                    ),
                    Positioned(
                      right: 0,
                      bottom: 0,
                      child: Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: dev.isOnline ? const Color(0xFF10B981) : const Color(0xFF94A3B8),
                          border: Border.all(color: Colors.white, width: 1.5),
                        ),
                      ),
                    ),
                  ],
                );

                final mainInfoColumn = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      dev.name,
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Vynex ID: ${dev.vynexId}  •  IP: ${_formatIpWithPeer(dev.ipAddress)}  •  OS: ${dev.osName ?? "Windows"}',
                      style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                    ),
                  ],
                );

                final deptBranchColumn = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      dev.departmentName ?? 'Chưa gán',
                      style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${dev.branchName ?? "Chưa gán trụ sở"}  •  ${dev.userName ?? "Chung"}',
                      style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                );

                final actionsWidget = Consumer<PermissionService>(
                  builder: (context, permService, _) {
                    final auth = Provider.of<AuthService>(context);
                    final isAdmin = auth.currentUser.role == UserRole.admin || auth.activeRole == UserRole.admin;
                    final hasPerm = isAdmin || permService.hasPermission(auth.currentUser.userId, dev.deviceId);
                    final hasRequested = permService.hasRequestedPermission(dev.deviceId);
                    final isRejected = permService.isPermissionRejected(dev.deviceId);

                    return Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                              if (dev.userId == auth.currentUser.userId) ...[
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                  decoration: BoxDecoration(
                                    color: AppConstants.primaryBlue.withOpacity(0.1),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(color: AppConstants.primaryBlue.withOpacity(0.3)),
                                  ),
                                  child: const Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(Icons.person_pin_circle_rounded, size: 14, color: AppConstants.primaryBlue),
                                      SizedBox(width: 6),
                                      Text(
                                        'Máy của bạn (Thiết bị này)',
                                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppConstants.primaryBlue),
                                      ),
                                    ],
                                  ),
                                ),
                              ] else if (dev.userId == 1 && auth.currentUser.userId != 1) ...[
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFFEF2F2),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(color: const Color(0xFFFCA5A5)),
                                  ),
                                  child: const Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(Icons.shield_rounded, size: 14, color: Color(0xFFDC2626)),
                                      SizedBox(width: 6),
                                      Text(
                                        'Bảo Vệ Admin (Cấm Điều Khiển)',
                                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFFDC2626)),
                                      ),
                                    ],
                                  ),
                                ),
                              ] else ...[
                                if (!hasPerm && !isAdmin && auth.activeRole == UserRole.it) ...[
                                  ElevatedButton.icon(
                                    onPressed: () async {
                                      await permService.requestPermission(
                                        itUserId: auth.currentUser.userId,
                                        itName: auth.currentUser.fullName,
                                        deviceId: dev.deviceId,
                                        deviceName: dev.name,
                                        vynexId: dev.vynexId,
                                        reason: 'Yêu cầu quyền điều khiển từ xa thiết bị ${dev.name}',
                                      );
                                      if (!context.mounted) return;
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        const SnackBar(
                                          content: Text('Đã gửi yêu cầu xin cấp quyền tới Admin!'),
                                          backgroundColor: Color(0xFFF59E0B),
                                        ),
                                      );
                                    },
                                    icon: Icon(
                                      hasRequested
                                          ? Icons.hourglass_top_rounded
                                          : (isRejected ? Icons.error_outline_rounded : Icons.vpn_key_rounded),
                                      size: 14,
                                    ),
                                    label: Text(
                                      hasRequested
                                          ? 'Đã gửi yêu cầu'
                                          : (isRejected ? 'Bị từ chối (Gửi lại)' : 'Yêu cầu cấp quyền kết nối'),
                                    ),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: hasRequested
                                          ? const Color(0xFFD97706)
                                          : (isRejected ? const Color(0xFFEF4444) : const Color(0xFFF59E0B)),
                                      foregroundColor: Colors.white,
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                ],
                                ElevatedButton.icon(
                                  onPressed: () async {
                                    if (dev.userId == 1 && auth.currentUser.userId != 1) {
                                      showDialog(
                                        context: context,
                                        builder: (c) => AlertDialog(
                                          title: const Row(
                                            children: [
                                              Icon(Icons.shield_rounded, color: Color(0xFFEF4444)),
                                              SizedBox(width: 8),
                                              Text('Bảo Vệ Máy Quản Trị Viên'),
                                            ],
                                          ),
                                          content: const Text(
                                            'Đây là thiết bị của Quản Trị Viên (Admin).\n\n'
                                            'Chính sách bảo mật Unidirectional Guard nghiêm cấm mọi tài khoản khác điều khiển máy của Admin dưới bất kỳ hình thức nào!',
                                          ),
                                          actions: [
                                            TextButton(onPressed: () => Navigator.pop(c), child: const Text('Đã hiểu')),
                                          ],
                                        ),
                                      );
                                      return;
                                    }
                                    if (!hasPerm && !isAdmin) {
                                      await ApiService().getPermissions();
                                    }
                                    final hasPermLive = hasPerm ||
                                        isAdmin ||
                                        permService.hasPermission(auth.currentUser.userId, dev.deviceId) ||
                                        await ApiService().checkPermission(
                                          userId: auth.currentUser.userId,
                                          deviceId: dev.deviceId,
                                          rustdeskId: dev.vynexId,
                                        );
                                    if (!mounted) return;
                                    if (!hasPermLive) {
                                    showDialog(
                                      context: context,
                                      builder: (c) {
                                        final isDarkDialog = Theme.of(c).brightness == Brightness.dark;
                                        return AlertDialog(
                                          backgroundColor: isDarkDialog ? const Color(0xFF1E293B) : Colors.white,
                                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                                          title: Row(
                                            children: [
                                              const Icon(Icons.gpp_bad_rounded, color: Color(0xFFEF4444)),
                                              const SizedBox(width: 8),
                                              Text(
                                                'Chưa Có Quyền Truy Cập',
                                                style: TextStyle(
                                                  color: isDarkDialog ? Colors.white : const Color(0xFF0F172A),
                                                  fontSize: 16,
                                                  fontWeight: FontWeight.bold,
                                                ),
                                              ),
                                            ],
                                          ),
                                          content: Text(
                                            'Bạn chưa được cấp quyền điều khiển máy "${dev.name}" (${dev.vynexId}).',
                                            style: TextStyle(
                                              color: isDarkDialog ? const Color(0xFFCBD5E1) : const Color(0xFF334155),
                                              fontSize: 13,
                                            ),
                                          ),
                                          actions: [
                                            TextButton(
                                              onPressed: () => Navigator.pop(c),
                                              child: const Text('Đóng'),
                                            ),
                                            ElevatedButton.icon(
                                              onPressed: () async {
                                                await permService.requestPermission(
                                                  itUserId: auth.currentUser.userId,
                                                  itName: auth.currentUser.fullName,
                                                  deviceId: dev.deviceId,
                                                  deviceName: dev.name,
                                                  vynexId: dev.vynexId,
                                                  reason: 'Yêu cầu quyền điều khiển máy ${dev.name}',
                                                );
                                                if (!mounted) return;
                                                Navigator.pop(c);
                                                ScaffoldMessenger.of(context).showSnackBar(
                                                  const SnackBar(
                                                    content: Text('Đã gửi yêu cầu xin cấp quyền tới Admin!'),
                                                    backgroundColor: Color(0xFFF59E0B),
                                                  ),
                                                );
                                              },
                                              icon: const Icon(Icons.send_rounded, size: 14),
                                              label: const Text('Gửi yêu cầu tới Admin'),
                                              style: ElevatedButton.styleFrom(
                                                backgroundColor: AppConstants.primaryBlue,
                                                foregroundColor: Colors.white,
                                              ),
                                            ),
                                          ],
                                        );
                                      },
                                    );
                                    return;
                                  }

                                  // Kiểm tra quyền + lấy mật khẩu TOFU đã mã hóa (nếu có) từ Backend
                                  final permCheck = await ApiService().checkPermissionWithCredential(
                                    userId: auth.currentUser.userId,
                                    deviceId: dev.deviceId,
                                    rustdeskId: dev.vynexId,
                                  );

                                  if (!mounted) return;
                                  final resolvedPassword = await resolveTofuPassword(
                                    context: context,
                                    userId: auth.currentUser.userId,
                                    deviceId: dev.deviceId,
                                    deviceName: dev.name,
                                    precheckedSavedPassword: permCheck['saved_password']?.toString(),
                                  );
                                  if (resolvedPassword == null) return;

                                  final token = permService.generateSessionToken(auth.currentUser.userId, dev.deviceId);
                                  final launchResult = await VynexLauncherService.launchClient(
                                    vynexId: dev.vynexId,
                                    token: token,
                                    itUserId: auth.currentUser.userId,
                                    password: resolvedPassword.isNotEmpty ? resolvedPassword : null,
                                    onSessionClosed: () => ApiService().endAutoSession(
                                      itUserId: auth.currentUser.userId,
                                      deviceId: dev.deviceId,
                                      rustdeskId: dev.vynexId,
                                    ),
                                  );

                                  if (!mounted) return;

                                  if (launchResult.success) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text('Đã kích hoạt Vynex Client kết nối tới máy ${dev.name} qua Vynex ID ${dev.vynexId} (P2P NAT Punch & Relay)'),
                                        backgroundColor: const Color(0xFF10B981),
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
                                },
                                icon: const Icon(Icons.cast_connected, size: 14),
                                label: Text(hasPerm ? 'Kết Nối Ngay' : 'Kết Nối'),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: hasPerm ? const Color(0xFF10B981) : AppConstants.primaryBlue,
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                ),
                              ),
                              const SizedBox(width: 8),
                              if (isAdmin)
                                IconButton(
                                  icon: const Icon(Icons.vpn_key_outlined, color: Color(0xFF10B981), size: 18),
                                  tooltip: 'Cấp / Tải file cấu hình WireGuard VPN',
                                  onPressed: () async {
                                    final vpnPeer = await ApiService().provisionDeviceVpn(dev.deviceId);
                                    if (!mounted) return;
                                    if (vpnPeer != null) {
                                      _showVpnConfigDialog(context, vpnPeer);
                                    } else {
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        const SnackBar(
                                          content: Text('Không thể cấp phát Peer VPN (kiểm tra kết nối VPS).'),
                                          backgroundColor: Color(0xFFEF4444),
                                        ),
                                      );
                                    }
                                  },
                                ),
                              IconButton(
                                icon: const Icon(Icons.password_rounded, color: Colors.amber, size: 18),
                                tooltip: 'Xóa mật khẩu TOFU đã lưu (để nhập lại)',
                                onPressed: () async {
                                  final ok = await ApiService().deleteDeviceCredential(
                                    userId: auth.currentUser.userId,
                                    deviceId: dev.deviceId,
                                  );
                                  if (!mounted) return;
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(ok
                                          ? 'Đã xóa mật khẩu đã lưu của "${dev.name}". Lần kết nối tới sẽ hỏi nhập lại.'
                                          : 'Không thể xóa mật khẩu đã lưu.'),
                                    ),
                                  );
                                },
                              ),
                              IconButton(
                                icon: const Icon(Icons.edit_note_rounded, color: AppConstants.primaryBlue, size: 20),
                                tooltip: 'Chỉnh sửa thông tin thiết bị',
                                onPressed: () => _showEditDeviceDialog(context, dev),
                              ),
                              IconButton(
                                icon: const Icon(Icons.delete_outline_rounded, color: Color(0xFFEF4444), size: 18),
                                tooltip: 'Xóa thiết bị',
                                onPressed: () => _showDeleteConfirm(context, dev),
                              ),
                            ],
                          ],
                        );
                  },
                );

                if (isCompact) {
                  return Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            iconAvatar,
                            const SizedBox(width: 12),
                            Expanded(child: mainInfoColumn),
                            const SizedBox(width: 8),
                            StatusBadge(status: dev.status),
                          ],
                        ),
                        const SizedBox(height: 8),
                        deptBranchColumn,
                        const SizedBox(height: 10),
                        actionsWidget,
                      ],
                    ),
                  );
                }

                return Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      iconAvatar,
                      const SizedBox(width: 16),
                      Expanded(flex: 4, child: mainInfoColumn),
                      Expanded(flex: 3, child: deptBranchColumn),
                      StatusBadge(status: dev.status),
                      const SizedBox(width: 16),
                      actionsWidget,
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
