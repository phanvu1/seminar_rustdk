import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/constants.dart';
import '../../core/network/api_service.dart';
import '../../models/user_model.dart';
import '../../models/department_model.dart';
import '../../models/branch_model.dart';
import '../../services/mock_data_service.dart';
import '../../shared/widgets/search_filter_bar.dart';
import '../../shared/widgets/status_badge.dart';

class UsersDeptsPage extends StatefulWidget {
  const UsersDeptsPage({Key? key}) : super(key: key);

  @override
  State<UsersDeptsPage> createState() => _UsersDeptsPageState();
}

class _UsersDeptsPageState extends State<UsersDeptsPage> with SingleTickerProviderStateMixin {
  late TabController _tabController;
  String _searchQuery = '';
  int? _selectedBranchFilter;
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _fetchData();
    });
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _fetchData() async {
    setState(() => _isLoading = true);
    final api = Provider.of<ApiService>(context, listen: false);
    await Future.wait([
      api.getUsers(),
      api.getBranches(),
      api.getDepartments(),
    ]);
    if (mounted) {
      setState(() => _isLoading = false);
    }
  }

  // --- DIALOG: THÊM NGƯỜI DÙNG ---
  void _showAddUserDialog(BuildContext context) {
    final mock = MockDataService();
    final api = Provider.of<ApiService>(context, listen: false);

    final usernameController = TextEditingController();
    final passwordController = TextEditingController(text: '123');
    final fullNameController = TextEditingController();
    final emailController = TextEditingController();
    final phoneController = TextEditingController();
    UserRole selectedRole = UserRole.it;
    int selectedDept = mock.departments.isNotEmpty ? mock.departments.first.departmentId : 1;
    int? selectedBranch = mock.branches.isNotEmpty ? mock.branches.first.branchId : null;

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
                  Icon(Icons.person_add_rounded, color: AppConstants.primaryBlue),
                  SizedBox(width: 10),
                  Expanded(child: Text('Tạo Tài Khoản Người Dùng Mới')),
                ],
              ),
              content: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: usernameController,
                              decoration: const InputDecoration(
                                labelText: 'Tên đăng nhập (Username) *',
                                hintText: 'it_nam, kt_hoa',
                                isDense: true,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextField(
                              controller: passwordController,
                              decoration: const InputDecoration(
                                labelText: 'Mật khẩu khởi tạo *',
                                hintText: 'Mặc định: 123',
                                isDense: true,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      TextField(
                        controller: fullNameController,
                        decoration: const InputDecoration(
                          labelText: 'Họ và tên đầy đủ *',
                          hintText: 'Ví dụ: Nguyễn Văn Bảo',
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: DropdownButtonFormField<UserRole>(
                              value: selectedRole,
                              decoration: const InputDecoration(labelText: 'Vai trò (Role)', isDense: true),
                              items: const [
                                DropdownMenuItem(value: UserRole.admin, child: Text('Admin (Quản trị)')),
                                DropdownMenuItem(value: UserRole.it, child: Text('IT Support (Kỹ thuật)')),
                                DropdownMenuItem(value: UserRole.employee, child: Text('Nhân viên (Client)')),
                              ],
                              onChanged: (v) {
                                if (v != null) setDialogState(() => selectedRole = v);
                              },
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: DropdownButtonFormField<int>(
                              value: selectedDept,
                              decoration: const InputDecoration(labelText: 'Phòng ban', isDense: true),
                              items: mock.departments.map((d) {
                                return DropdownMenuItem(
                                  value: d.departmentId,
                                  child: Text(d.name, overflow: TextOverflow.ellipsis),
                                );
                              }).toList(),
                              onChanged: (v) {
                                if (v != null) setDialogState(() => selectedDept = v);
                              },
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      DropdownButtonFormField<int?>(
                        value: selectedBranch,
                        decoration: const InputDecoration(labelText: 'Trụ sở làm việc', isDense: true),
                        items: [
                          const DropdownMenuItem<int?>(value: null, child: Text('Chưa gán trụ sở')),
                          ...mock.branches.map((b) => DropdownMenuItem<int?>(
                                value: b.branchId,
                                child: Text('${b.name} (${b.code})', overflow: TextOverflow.ellipsis),
                              )),
                        ],
                        onChanged: (v) => setDialogState(() => selectedBranch = v),
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: emailController,
                              decoration: const InputDecoration(labelText: 'Email công ty', hintText: 'user@vynex.vn', isDense: true),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextField(
                              controller: phoneController,
                              decoration: const InputDecoration(labelText: 'Số điện thoại', hintText: '09xx xxx xxx', isDense: true),
                            ),
                          ),
                        ],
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
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppConstants.primaryBlue,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () async {
                    if (usernameController.text.trim().isEmpty || fullNameController.text.trim().isEmpty) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Vui lòng nhập Tên đăng nhập và Họ tên!')),
                      );
                      return;
                    }
                    Navigator.pop(ctx);
                    final ok = await api.createUser({
                      'username': usernameController.text.trim(),
                      'password_hash': passwordController.text.trim().isNotEmpty ? passwordController.text.trim() : '123',
                      'full_name': fullNameController.text.trim(),
                      'role_id': selectedRole.roleId,
                      'department_id': selectedDept,
                      'branch_id': selectedBranch,
                      'email': emailController.text.trim().isNotEmpty ? emailController.text.trim() : null,
                      'phone': phoneController.text.trim().isNotEmpty ? phoneController.text.trim() : null,
                    });
                    if (!mounted) return;
                    _fetchData();
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(ok ? 'Tạo tài khoản người dùng thành công!' : 'Tạo thất bại')),
                    );
                  },
                  child: const Text('Tạo Người Dùng'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  // --- DIALOG: SỬA THÔNG TIN NGƯỜI DÙNG ---
  void _showEditUserDialog(BuildContext context, UserModel user) {
    final mock = MockDataService();
    final api = Provider.of<ApiService>(context, listen: false);

    final fullNameController = TextEditingController(text: user.fullName);
    final emailController = TextEditingController(text: user.email ?? '');
    final phoneController = TextEditingController(text: user.phone ?? '');
    UserRole selectedRole = user.role;
    int selectedDept = user.departmentId ?? (mock.departments.isNotEmpty ? mock.departments.first.departmentId : 1);
    int? selectedBranch = mock.branches.any((b) => b.branchId == user.branchId) ? user.branchId : null;

    showDialog(
      context: context,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
              title: Row(
                children: [
                  const Icon(Icons.edit_note_rounded, color: AppConstants.primaryBlue),
                  const SizedBox(width: 10),
                  Text('Sửa Thông Tin: @${user.username}'),
                ],
              ),
              content: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 500),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextField(
                        controller: fullNameController,
                        decoration: const InputDecoration(labelText: 'Họ và tên *', isDense: true),
                      ),
                      const SizedBox(height: 14),
                      DropdownButtonFormField<int?>(
                        value: selectedBranch,
                        decoration: const InputDecoration(labelText: 'Trụ sở làm việc', isDense: true),
                        items: [
                          const DropdownMenuItem<int?>(value: null, child: Text('Chưa gán trụ sở')),
                          ...mock.branches.map((b) => DropdownMenuItem<int?>(
                                value: b.branchId,
                                child: Text('${b.name} (${b.code})', overflow: TextOverflow.ellipsis),
                              )),
                        ],
                        onChanged: (v) => setDialogState(() => selectedBranch = v),
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: DropdownButtonFormField<UserRole>(
                              value: selectedRole,
                              decoration: const InputDecoration(labelText: 'Vai trò (Role)', isDense: true),
                              items: const [
                                DropdownMenuItem(value: UserRole.admin, child: Text('Admin')),
                                DropdownMenuItem(value: UserRole.it, child: Text('IT Support')),
                                DropdownMenuItem(value: UserRole.employee, child: Text('Nhân viên')),
                              ],
                              onChanged: (v) {
                                if (v != null) setDialogState(() => selectedRole = v);
                              },
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: DropdownButtonFormField<int>(
                              value: selectedDept,
                              decoration: const InputDecoration(labelText: 'Phòng ban', isDense: true),
                              items: mock.departments.map((d) {
                                return DropdownMenuItem(
                                  value: d.departmentId,
                                  child: Text(d.name, overflow: TextOverflow.ellipsis),
                                );
                              }).toList(),
                              onChanged: (v) {
                                if (v != null) setDialogState(() => selectedDept = v);
                              },
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      TextField(
                        controller: emailController,
                        decoration: const InputDecoration(labelText: 'Email', isDense: true),
                      ),
                      const SizedBox(height: 14),
                      TextField(
                        controller: phoneController,
                        decoration: const InputDecoration(labelText: 'Số điện thoại', isDense: true),
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Hủy')),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(backgroundColor: AppConstants.primaryBlue, foregroundColor: Colors.white),
                  onPressed: () async {
                    Navigator.pop(ctx);
                    final deptName = mock.departments.firstWhere((d) => d.departmentId == selectedDept, orElse: () => mock.departments.first).name;
                    String branchName = 'Chưa gán trụ sở';
                    if (selectedBranch != null && mock.branches.any((b) => b.branchId == selectedBranch)) {
                      branchName = mock.branches.firstWhere((b) => b.branchId == selectedBranch).name;
                    }
                    await api.updateUser(user.userId, {
                      'full_name': fullNameController.text.trim(),
                      'role_id': selectedRole.roleId,
                      'department_id': selectedDept,
                      'department_name': deptName,
                      'branch_id': selectedBranch ?? 0,
                      'branch_name': branchName,
                      'email': emailController.text.trim(),
                      'phone': phoneController.text.trim(),
                    });
                    if (!mounted) return;
                    _fetchData();
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Đã cập nhật thông tin người dùng thành công!')),
                    );
                  },
                  child: const Text('Lưu Thay Đổi'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  // --- DIALOG: ĐẶT LẠI MẬT KHẨU ---
  void _showResetPasswordDialog(BuildContext context, UserModel user) {
    final api = Provider.of<ApiService>(context, listen: false);
    final passController = TextEditingController(text: '123');

    showDialog(
      context: context,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        return AlertDialog(
          backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
          title: Row(
            children: [
              const Icon(Icons.key_rounded, color: Colors.amber),
              const SizedBox(width: 10),
              Text('Đặt Lại Mật Khẩu: @${user.username}'),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Người dùng: ${user.fullName}'),
              const SizedBox(height: 12),
              TextField(
                controller: passController,
                decoration: const InputDecoration(
                  labelText: 'Mật khẩu mới *',
                  hintText: 'Nhập mật khẩu mới',
                  isDense: true,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Hủy')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.amber[700], foregroundColor: Colors.white),
              onPressed: () async {
                final newPass = passController.text.trim();
                if (newPass.isEmpty) return;
                Navigator.pop(ctx);
                final ok = await api.resetPassword(user.userId, newPass);
                if (!mounted) return;
                _fetchData();
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    backgroundColor: ok ? Colors.green[700] : Colors.red[700],
                    content: Text(ok
                        ? 'Đã đặt lại mật khẩu cho @${user.username} thành công!'
                        : 'Không thể đặt lại mật khẩu cho @${user.username}!'),
                  ),
                );
              },
              child: const Text('Xác Nhận Đổi'),
            ),
          ],
        );
      },
    );
  }

  // --- TOGGLE STATUS (KHÓA / MỞ KHÓA TÀI KHOẢN THEO CHUẨN AUDIT DOANH NGHIỆP) ---
  void _toggleUserStatus(UserModel user) async {
    final api = Provider.of<ApiService>(context, listen: false);
    final newStatus = user.status == 'active' ? 'inactive' : 'active';
    
    // Cập nhật ngay trên bộ nhớ cục bộ để UI phản hồi tức thì
    final idx = MockDataService().users.indexWhere((u) => u.userId == user.userId);
    if (idx != -1) {
      final old = MockDataService().users[idx];
      MockDataService().users[idx] = old.copyWith(status: newStatus);
      setState(() {});
    }

    await api.updateUser(user.userId, {'status': newStatus});
    if (!mounted) return;
    _fetchData();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          newStatus == 'active'
              ? 'Đã kích hoạt lại tài khoản @${user.username}'
              : 'Đã tạm khóa tài khoản @${user.username} (Bảo lưu dữ liệu kiểm toán)',
        ),
      ),
    );
  }

  // --- DIALOG: THÊM PHÒNG BAN ---
  void _showAddDeptDialog(BuildContext context) {
    final mock = MockDataService();
    final api = Provider.of<ApiService>(context, listen: false);

    final nameController = TextEditingController();
    final descController = TextEditingController();
    int? selectedManagerId = mock.users.isNotEmpty ? mock.users.first.userId : null;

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
                  Icon(Icons.domain_add_rounded, color: AppConstants.primaryBlue),
                  SizedBox(width: 10),
                  Text('Thêm Phòng Ban Mới'),
                ],
              ),
              content: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 450),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: nameController,
                      decoration: const InputDecoration(
                        labelText: 'Tên phòng ban *',
                        hintText: 'Ví dụ: Phòng Nhân sự & Hành chính',
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: descController,
                      decoration: const InputDecoration(
                        labelText: 'Mô tả nhiệm vụ',
                        hintText: 'Quản lý tuyển dụng, chế độ nhân viên...',
                        isDense: true,
                      ),
                      maxLines: 2,
                    ),
                    const SizedBox(height: 14),
                    DropdownButtonFormField<int?>(
                      value: selectedManagerId,
                      decoration: const InputDecoration(labelText: 'Trưởng phòng (Người quản lý)', isDense: true),
                      items: [
                        const DropdownMenuItem(value: null, child: Text('Chưa chỉ định')),
                        ...mock.users.map((u) {
                          return DropdownMenuItem(value: u.userId, child: Text('${u.fullName} (@${u.username})'));
                        }),
                      ],
                      onChanged: (v) => setDialogState(() => selectedManagerId = v),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Hủy')),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(backgroundColor: AppConstants.primaryBlue, foregroundColor: Colors.white),
                  onPressed: () async {
                    if (nameController.text.trim().isEmpty) return;
                    Navigator.pop(ctx);
                    final mgrName = selectedManagerId != null
                        ? mock.users.firstWhere((u) => u.userId == selectedManagerId).fullName
                        : null;
                    await api.createDepartment({
                      'name': nameController.text.trim(),
                      'description': descController.text.trim(),
                      'manager_id': selectedManagerId,
                      'manager_name': mgrName,
                    });
                    if (!mounted) return;
                    _fetchData();
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Đã tạo phòng ban mới thành công!')),
                    );
                  },
                  child: const Text('Lưu Phòng Ban'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  // --- DIALOG: SỬA PHÒNG BAN ---
  void _showEditDeptDialog(BuildContext context, DepartmentModel dept) {
    final mock = MockDataService();
    final api = Provider.of<ApiService>(context, listen: false);

    final nameController = TextEditingController(text: dept.name);
    final descController = TextEditingController(text: dept.description ?? '');
    int? selectedManagerId = dept.managerId;

    showDialog(
      context: context,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
              title: Row(
                children: [
                  const Icon(Icons.edit_location_alt_rounded, color: AppConstants.primaryBlue),
                  const SizedBox(width: 10),
                  Text('Sửa Phòng Ban: ${dept.name}'),
                ],
              ),
              content: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 450),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: nameController,
                      decoration: const InputDecoration(labelText: 'Tên phòng ban *', isDense: true),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: descController,
                      decoration: const InputDecoration(labelText: 'Mô tả nhiệm vụ', isDense: true),
                      maxLines: 2,
                    ),
                    const SizedBox(height: 14),
                    DropdownButtonFormField<int?>(
                      value: selectedManagerId,
                      decoration: const InputDecoration(labelText: 'Trưởng phòng (Người quản lý)', isDense: true),
                      items: [
                        const DropdownMenuItem(value: null, child: Text('Chưa chỉ định')),
                        ...mock.users.map((u) {
                          return DropdownMenuItem(value: u.userId, child: Text('${u.fullName} (@${u.username})'));
                        }),
                      ],
                      onChanged: (v) => setDialogState(() => selectedManagerId = v),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Hủy')),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(backgroundColor: AppConstants.primaryBlue, foregroundColor: Colors.white),
                  onPressed: () async {
                    if (nameController.text.trim().isEmpty) return;
                    Navigator.pop(ctx);
                    final mgrName = selectedManagerId != null
                        ? mock.users.firstWhere((u) => u.userId == selectedManagerId).fullName
                        : null;
                    final updatedDept = DepartmentModel(
                      departmentId: dept.departmentId,
                      name: nameController.text.trim(),
                      description: descController.text.trim(),
                      managerId: selectedManagerId,
                      managerName: mgrName,
                      memberCount: dept.memberCount,
                      deviceCount: dept.deviceCount,
                    );
                    final idx = mock.departments.indexWhere((d) => d.departmentId == dept.departmentId);
                    if (idx != -1) {
                      mock.departments[idx] = updatedDept;
                      setState(() {});
                    }
                    await api.updateDepartment(dept.departmentId, {
                      'name': nameController.text.trim(),
                      'description': descController.text.trim(),
                      'manager_id': selectedManagerId,
                      'manager_name': mgrName,
                    });
                    if (!mounted) return;
                    _fetchData();
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Đã cập nhật phòng ban thành công!')),
                    );
                  },
                  child: const Text('Lưu Thay Đổi'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  // --- DIALOG: XEM DANH SÁCH THÀNH VIÊN TRONG PHÒNG BAN ---
  void _showDeptMembersDialog(BuildContext context, DepartmentModel dept) {
    final mock = MockDataService();
    final members = mock.users.where((u) => u.departmentId == dept.departmentId).toList();
    final devices = mock.devices.where((d) => d.departmentId == dept.departmentId).toList();

    showDialog(
      context: context,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        return AlertDialog(
          backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
          title: Row(
            children: [
              const Icon(Icons.people_alt_rounded, color: AppConstants.primaryBlue),
              const SizedBox(width: 10),
              Text('${dept.name} (${members.length} nhân sự)'),
            ],
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Trưởng phòng: ${dept.managerName ?? "Chưa chỉ định"}', style: const TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 10),
                  const Text('Danh sách nhân sự:', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13, color: Color(0xFF64748B))),
                  const SizedBox(height: 6),
                  if (members.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: Text('Chưa có nhân viên nào trong phòng ban này', style: TextStyle(fontStyle: FontStyle.italic, color: Color(0xFF94A3B8))),
                    )
                  else
                    ...members.map((u) => ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: CircleAvatar(
                            radius: 14,
                            backgroundColor: AppConstants.primaryBlue.withOpacity(0.2),
                            child: Text(u.fullName.isNotEmpty ? u.fullName[0] : 'U', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                          ),
                          title: Text(u.fullName, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                          subtitle: Text('@${u.username} • ${u.role.displayName}', style: const TextStyle(fontSize: 11)),
                          trailing: StatusBadge(status: u.status),
                        )),
                  const Divider(height: 24),
                  Text('Thiết bị thuộc quyền quản lý (${devices.length}):', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13, color: Color(0xFF64748B))),
                  const SizedBox(height: 6),
                  if (devices.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: Text('Chưa có máy tính nào được đăng ký', style: TextStyle(fontStyle: FontStyle.italic, color: Color(0xFF94A3B8))),
                    )
                  else
                    ...devices.map((d) => ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(d.deviceType == 'laptop' ? Icons.laptop_mac_rounded : Icons.desktop_windows_rounded, size: 20, color: AppConstants.primaryBlue),
                          title: Text(d.name, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                          subtitle: Text('ID: ${d.vynexId} • IP: ${d.ipAddress ?? "N/A"}', style: const TextStyle(fontSize: 11)),
                          trailing: StatusBadge(status: d.status),
                        )),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Đóng')),
          ],
        );
      },
    );
  }

  // --- DIALOG: THÊM / SỬA / XÓA TRỤ SỞ ---
  void _showBranchDialog(BuildContext context, {BranchModel? branch}) {
    final api = Provider.of<ApiService>(context, listen: false);
    final codeController = TextEditingController(text: branch?.code ?? '');
    final nameController = TextEditingController(text: branch?.name ?? '');
    final addressController = TextEditingController(text: branch?.address ?? '');
    final subnetController = TextEditingController(text: branch?.ipSubnet ?? '');

    showDialog(
      context: context,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        return AlertDialog(
          backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
          title: Row(
            children: [
              const Icon(Icons.location_city_rounded, color: AppConstants.primaryBlue),
              const SizedBox(width: 10),
              Text(branch == null ? 'Thêm Trụ Sở Mới' : 'Cập Nhật Trụ Sở'),
            ],
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: TextField(
                        controller: codeController,
                        decoration: const InputDecoration(
                          labelText: 'Mã trụ sở *',
                          hintText: 'BRANCH_D',
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 3,
                      child: TextField(
                        controller: subnetController,
                        decoration: const InputDecoration(
                          labelText: 'Dải IP Subnet',
                          hintText: '10.13.16.0/24',
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: nameController,
                  decoration: const InputDecoration(
                    labelText: 'Tên trụ sở *',
                    hintText: 'Ví dụ: Trụ sở D - Cần Thơ',
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: addressController,
                  decoration: const InputDecoration(
                    labelText: 'Địa chỉ',
                    hintText: 'Ví dụ: Quận Ninh Kiều, Cần Thơ',
                    isDense: true,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Hủy')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: AppConstants.primaryBlue, foregroundColor: Colors.white),
              onPressed: () async {
                if (codeController.text.trim().isEmpty || nameController.text.trim().isEmpty) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Vui lòng nhập Mã trụ sở và Tên trụ sở!')),
                  );
                  return;
                }
                Navigator.pop(ctx);
                final payload = {
                  'code': codeController.text.trim().toUpperCase(),
                  'name': nameController.text.trim(),
                  'address': addressController.text.trim(),
                  'ip_subnet': subnetController.text.trim(),
                };
                final ok = branch == null
                    ? await api.createBranch(payload)
                    : await api.updateBranch(branch.branchId, payload);
                if (!mounted) return;
                _fetchData();
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(ok ? (branch == null ? 'Đã thêm trụ sở mới!' : 'Đã cập nhật trụ sở!') : 'Thao tác thất bại!')),
                );
              },
              child: Text(branch == null ? 'Tạo Trụ Sở' : 'Lưu Thay Đổi'),
            ),
          ],
        );
      },
    );
  }

  void _confirmDeleteBranch(BuildContext context, BranchModel branch) {
    final api = Provider.of<ApiService>(context, listen: false);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Xác nhận xóa trụ sở'),
        content: Text('Xóa "${branch.name}"? Nhân sự và thiết bị thuộc trụ sở này sẽ chuyển về trạng thái "Chưa gán trụ sở".'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Hủy')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white),
            onPressed: () async {
              Navigator.pop(ctx);
              await api.deleteBranch(branch.branchId);
              if (!mounted) return;
              if (_selectedBranchFilter == branch.branchId) {
                _selectedBranchFilter = null;
              }
              _fetchData();
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('Đã xóa trụ sở ${branch.name}')),
              );
            },
            child: const Text('Xóa'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final mock = MockDataService();
    final api = Provider.of<ApiService>(context, listen: false);
    final isCompact = MediaQuery.of(context).size.width < 750;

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
                    'Nhân sự & Phòng ban (Users & Departments)',
                    style: TextStyle(
                      fontSize: isCompact ? 18 : 22,
                      fontWeight: FontWeight.bold,
                      color: isDark ? Colors.white : const Color(0xFF0F172A),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Quản lý danh sách nhân viên, tài khoản IT, phân quyền RBAC và cơ cấu tổ chức',
                    style: TextStyle(
                      fontSize: 13,
                      color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                    ),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: _isLoading ? null : () => _fetchData(),
                    icon: _isLoading
                        ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.sync_rounded, size: 16),
                    label: Text(_isLoading ? 'Đang đồng bộ...' : 'Làm Mới'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _showBranchDialog(context),
                    icon: const Icon(Icons.location_city_rounded, size: 16),
                    label: const Text('Thêm Trụ Sở'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _showAddDeptDialog(context),
                    icon: const Icon(Icons.domain_add_rounded, size: 16),
                    label: const Text('Thêm Phòng Ban'),
                  ),
                  ElevatedButton.icon(
                    onPressed: () => _showAddUserDialog(context),
                    icon: const Icon(Icons.person_add_rounded, size: 16),
                    label: const Text('Thêm Người Dùng'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppConstants.primaryBlue,
                      foregroundColor: Colors.white,
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 20),

          // Tabs
          TabBar(
            controller: _tabController,
            isScrollable: true,
            labelColor: AppConstants.primaryBlue,
            unselectedLabelColor: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
            indicatorColor: AppConstants.primaryBlue,
            tabs: [
              Tab(text: 'Danh Sách Người Dùng (${mock.users.length})'),
              Tab(text: 'Cơ Cấu Phòng Ban (${mock.departments.length})'),
              Tab(text: 'Trụ Sở / Chi Nhánh (${mock.branches.length})'),
            ],
          ),
          const SizedBox(height: 16),

          // Search + Branch Filter
          AnimatedBuilder(
            animation: _tabController,
            builder: (context, _) {
              final searchBar = SearchFilterBar(
                hintText: _tabController.index == 2
                    ? 'Tìm kiếm theo mã, tên trụ sở, địa chỉ...'
                    : 'Tìm kiếm theo tên, username, email, phòng ban, trụ sở...',
                onSearchChanged: (v) => setState(() => _searchQuery = v),
              );
              final branchDropdown = DropdownButtonFormField<int?>(
                value: _selectedBranchFilter != null &&
                        mock.branches.any((b) => b.branchId == _selectedBranchFilter)
                    ? _selectedBranchFilter
                    : null,
                decoration: const InputDecoration(
                  labelText: 'Lọc theo Trụ sở',
                  isDense: true,
                  contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  border: OutlineInputBorder(),
                ),
                items: [
                  const DropdownMenuItem<int?>(value: null, child: Text('Tất cả trụ sở')),
                  ...mock.branches.map((b) => DropdownMenuItem<int?>(
                        value: b.branchId,
                        child: Text(b.name, overflow: TextOverflow.ellipsis),
                      )),
                ],
                onChanged: (v) => setState(() => _selectedBranchFilter = v),
              );

              if (isCompact) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    searchBar,
                    if (_tabController.index == 0) ...[
                      const SizedBox(height: 10),
                      branchDropdown,
                    ],
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(child: searchBar),
                  if (_tabController.index == 0) ...[
                    const SizedBox(width: 12),
                    SizedBox(width: 240, child: branchDropdown),
                  ],
                ],
              );
            },
          ),
          const SizedBox(height: 16),

          // Tab Content
          AnimatedBuilder(
            animation: _tabController,
            builder: (context, _) {
              if (_tabController.index == 0) {
                // USERS LIST
                List<UserModel> users = List.from(mock.users);
                if (_selectedBranchFilter != null) {
                  users = users.where((u) => u.branchId == _selectedBranchFilter).toList();
                }
                if (_searchQuery.isNotEmpty) {
                  final q = _searchQuery.toLowerCase();
                  users = users.where((u) {
                    return u.fullName.toLowerCase().contains(q) ||
                        u.username.toLowerCase().contains(q) ||
                        (u.email ?? '').toLowerCase().contains(q) ||
                        (u.departmentName ?? '').toLowerCase().contains(q) ||
                        (u.branchName ?? '').toLowerCase().contains(q);
                  }).toList();
                }

                return Card(
                  color: isDark ? const Color(0xFF1E293B) : Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
                  ),
                  child: ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: users.length,
                    separatorBuilder: (context, index) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final u = users[index];
                      final avatar = CircleAvatar(
                        backgroundColor: AppConstants.primaryBlue.withOpacity(0.15),
                        foregroundColor: AppConstants.primaryBlue,
                        radius: 18,
                        child: Text(
                          u.fullName.isNotEmpty ? u.fullName[0].toUpperCase() : 'U',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      );
                      final nameAndRole = Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          Text(u.fullName, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                          PopupMenuButton<UserRole>(
                            tooltip: 'Nhấp để đổi vai trò nhanh',
                            initialValue: u.role,
                            onSelected: (newRole) async {
                              if (newRole == u.role) return;
                              final ok = await api.updateUser(u.userId, {'role_id': newRole.roleId});
                              if (ok) {
                                final idx = mock.users.indexWhere((user) => user.userId == u.userId);
                                if (idx != -1) {
                                  mock.users[idx] = mock.users[idx].copyWith(role: newRole);
                                }
                                setState(() {});
                                _fetchData();
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text('Đã cập nhật vai trò của @${u.username} thành: ${newRole.displayName}'),
                                      backgroundColor: const Color(0xFF10B981),
                                    ),
                                  );
                                }
                              }
                            },
                            itemBuilder: (context) => const [
                              PopupMenuItem(
                                value: UserRole.admin,
                                child: Row(
                                  children: [
                                    Icon(Icons.shield_rounded, size: 16, color: Color(0xFF8B5CF6)),
                                    SizedBox(width: 8),
                                    Text('Quản trị viên (Admin)'),
                                  ],
                                ),
                              ),
                              PopupMenuItem(
                                value: UserRole.it,
                                child: Row(
                                  children: [
                                    Icon(Icons.support_agent_rounded, size: 16, color: Color(0xFF0284C7)),
                                    SizedBox(width: 8),
                                    Text('Kỹ thuật viên (IT Support)'),
                                  ],
                                ),
                              ),
                              PopupMenuItem(
                                value: UserRole.employee,
                                child: Row(
                                  children: [
                                    Icon(Icons.person_rounded, size: 16, color: Color(0xFF64748B)),
                                    SizedBox(width: 8),
                                    Text('Nhân viên (Employee)'),
                                  ],
                                ),
                              ),
                            ],
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: u.role == UserRole.admin
                                    ? const Color(0xFFEDE9FE)
                                    : (u.role == UserRole.it ? const Color(0xFFE0F2FE) : const Color(0xFFF1F5F9)),
                                borderRadius: BorderRadius.circular(4),
                                border: Border.all(
                                  color: u.role == UserRole.admin
                                      ? const Color(0xFFC4B5FD)
                                      : (u.role == UserRole.it ? const Color(0xFFBAE6FD) : const Color(0xFFCBD5E1)),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    u.role.displayName,
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                      color: u.role == UserRole.admin
                                          ? const Color(0xFF6D28D9)
                                          : (u.role == UserRole.it ? const Color(0xFF0284C7) : const Color(0xFF475569)),
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  Icon(
                                    Icons.arrow_drop_down,
                                    size: 14,
                                    color: u.role == UserRole.admin
                                        ? const Color(0xFF6D28D9)
                                        : (u.role == UserRole.it ? const Color(0xFF0284C7) : const Color(0xFF475569)),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      );
                      final userInfoCol = Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          nameAndRole,
                          const SizedBox(height: 2),
                          Text('@${u.username} • ${u.email ?? "Chưa có email"}', style: const TextStyle(fontSize: 12, color: Color(0xFF64748B))),
                        ],
                      );
                      final deptInfoCol = Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(u.departmentName ?? 'Chưa phân bổ', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                          Text(
                            '${u.branchName ?? "Chưa gán trụ sở"} • SĐT: ${u.phone ?? "N/A"}',
                            style: const TextStyle(fontSize: 11, color: Color(0xFF94A3B8)),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      );
                      final actionIcons = Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Tooltip(
                            message: 'Sửa thông tin',
                            child: IconButton(
                              icon: const Icon(Icons.edit_outlined, size: 18),
                              onPressed: () => _showEditUserDialog(context, u),
                              splashRadius: 18,
                            ),
                          ),
                          Tooltip(
                            message: 'Đặt lại mật khẩu',
                            child: IconButton(
                              icon: const Icon(Icons.key_outlined, size: 18, color: Colors.amber),
                              onPressed: () => _showResetPasswordDialog(context, u),
                              splashRadius: 18,
                            ),
                          ),
                          Tooltip(
                            message: u.status == 'active' ? 'Khóa tài khoản' : 'Mở khóa tài khoản',
                            child: IconButton(
                              icon: Icon(
                                u.status == 'active' ? Icons.lock_outline_rounded : Icons.lock_open_rounded,
                                size: 18,
                                color: u.status == 'active' ? Colors.orange : Colors.green,
                              ),
                              onPressed: () => _toggleUserStatus(u),
                              splashRadius: 18,
                            ),
                          ),
                        ],
                      );

                      if (isCompact) {
                        return Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  avatar,
                                  const SizedBox(width: 12),
                                  Expanded(child: userInfoCol),
                                  const SizedBox(width: 8),
                                  StatusBadge(status: u.status),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  Expanded(child: deptInfoCol),
                                  actionIcons,
                                ],
                              ),
                            ],
                          ),
                        );
                      }

                      return Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                        child: Row(
                          children: [
                            avatar,
                            const SizedBox(width: 14),
                            Expanded(flex: 4, child: userInfoCol),
                            Expanded(flex: 3, child: deptInfoCol),
                            StatusBadge(status: u.status),
                            const SizedBox(width: 12),
                            actionIcons,
                          ],
                        ),
                      );
                    },
                  ),
                );
              } else if (_tabController.index == 1) {
                // DEPARTMENTS LIST
                final depts = mock.departments;
                return Card(
                  color: isDark ? const Color(0xFF1E293B) : Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
                  ),
                  child: ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: depts.length,
                    separatorBuilder: (context, index) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final d = depts[index];
                      final deptAvatar = Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: AppConstants.primaryBlue.withOpacity(0.1),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.corporate_fare_rounded, color: AppConstants.primaryBlue, size: 20),
                      );
                      final deptInfo = Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(d.name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                          const SizedBox(height: 3),
                          Text(d.description ?? 'Chưa có mô tả', style: const TextStyle(fontSize: 12, color: Color(0xFF64748B))),
                        ],
                      );
                      final deptActions = Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Tooltip(
                            message: 'Xem danh sách nhân sự',
                            child: IconButton(
                              icon: const Icon(Icons.people_alt_outlined, size: 18, color: AppConstants.primaryBlue),
                              onPressed: () => _showDeptMembersDialog(context, d),
                              splashRadius: 18,
                            ),
                          ),
                          Tooltip(
                            message: 'Sửa phòng ban',
                            child: IconButton(
                              icon: const Icon(Icons.edit_outlined, size: 18),
                              onPressed: () => _showEditDeptDialog(context, d),
                              splashRadius: 18,
                            ),
                          ),
                        ],
                      );

                      if (isCompact) {
                        return Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  deptAvatar,
                                  const SizedBox(width: 12),
                                  Expanded(child: deptInfo),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  Expanded(
                                    child: Wrap(
                                      spacing: 12,
                                      runSpacing: 4,
                                      children: [
                                        Text('Trưởng phòng: ${d.managerName ?? "Chưa chỉ định"}', style: const TextStyle(fontSize: 12)),
                                        Text(
                                          '${d.memberCount} thành viên  •  ${d.deviceCount} máy tính',
                                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppConstants.primaryBlue),
                                        ),
                                      ],
                                    ),
                                  ),
                                  deptActions,
                                ],
                              ),
                            ],
                          ),
                        );
                      }

                      return Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                        child: Row(
                          children: [
                            deptAvatar,
                            const SizedBox(width: 14),
                            Expanded(flex: 5, child: deptInfo),
                            Expanded(
                              flex: 3,
                              child: Text('Trưởng phòng: ${d.managerName ?? "Chưa chỉ định"}', style: const TextStyle(fontSize: 13)),
                            ),
                            Text(
                              '${d.memberCount} thành viên  •  ${d.deviceCount} máy tính',
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppConstants.primaryBlue),
                            ),
                            const SizedBox(width: 16),
                            deptActions,
                          ],
                        ),
                      );
                    },
                  ),
                );
              } else {
                // BRANCHES LIST
                List<BranchModel> branches = List.from(mock.branches);
                if (_searchQuery.isNotEmpty) {
                  final q = _searchQuery.toLowerCase();
                  branches = branches.where((b) {
                    return b.name.toLowerCase().contains(q) ||
                        b.code.toLowerCase().contains(q) ||
                        (b.address ?? '').toLowerCase().contains(q) ||
                        (b.ipSubnet ?? '').toLowerCase().contains(q);
                  }).toList();
                }

                return Card(
                  color: isDark ? const Color(0xFF1E293B) : Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
                  ),
                  child: branches.isEmpty
                      ? const Padding(
                          padding: EdgeInsets.all(24),
                          child: Center(child: Text('Không tìm thấy trụ sở phù hợp')),
                        )
                      : ListView.separated(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: branches.length,
                          separatorBuilder: (context, index) => const Divider(height: 1),
                          itemBuilder: (context, index) {
                            final b = branches[index];
                            final branchAvatar = Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: AppConstants.primaryBlue.withOpacity(0.1),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(Icons.location_city_rounded, color: AppConstants.primaryBlue, size: 20),
                            );
                            final branchInfo = Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  spacing: 8,
                                  runSpacing: 4,
                                  children: [
                                    Text(b.name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: AppConstants.primaryBlue.withOpacity(0.12),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: Text(
                                        b.code,
                                        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppConstants.primaryBlue),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  'Địa chỉ: ${b.address ?? "Chưa cập nhật"}  •  Subnet: ${b.ipSubnet ?? "N/A"}',
                                  style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                                ),
                              ],
                            );
                            final branchActions = Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Tooltip(
                                  message: 'Sửa trụ sở',
                                  child: IconButton(
                                    icon: const Icon(Icons.edit_outlined, size: 18),
                                    onPressed: () => _showBranchDialog(context, branch: b),
                                    splashRadius: 18,
                                  ),
                                ),
                                Tooltip(
                                  message: 'Xóa trụ sở',
                                  child: IconButton(
                                    icon: const Icon(Icons.delete_outline_rounded, size: 18, color: Colors.redAccent),
                                    onPressed: () => _confirmDeleteBranch(context, b),
                                    splashRadius: 18,
                                  ),
                                ),
                              ],
                            );

                            if (isCompact) {
                              return Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        branchAvatar,
                                        const SizedBox(width: 12),
                                        Expanded(child: branchInfo),
                                      ],
                                    ),
                                    const SizedBox(height: 8),
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            '${b.memberCount} nhân sự  •  ${b.deviceCount} thiết bị',
                                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppConstants.primaryBlue),
                                          ),
                                        ),
                                        branchActions,
                                      ],
                                    ),
                                  ],
                                ),
                              );
                            }

                            return Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                              child: Row(
                                children: [
                                  branchAvatar,
                                  const SizedBox(width: 14),
                                  Expanded(flex: 5, child: branchInfo),
                                  Text(
                                    '${b.memberCount} nhân sự  •  ${b.deviceCount} thiết bị',
                                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppConstants.primaryBlue),
                                  ),
                                  const SizedBox(width: 16),
                                  branchActions,
                                ],
                              ),
                            );
                          },
                        ),
                );
              }
            },
          ),
        ],
      ),
    );
  }
}
