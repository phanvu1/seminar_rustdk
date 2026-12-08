import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../constants.dart';
import '../../shared/utils/platform_helper.dart';
import '../../services/mock_data_service.dart';
import '../../models/user_model.dart';
import '../../models/device_model.dart';
import '../../models/department_model.dart';
import '../../models/branch_model.dart';
import '../../models/support_request_model.dart';
import '../../models/permission_model.dart';
import '../../models/remote_session_model.dart';
import '../../models/notification_model.dart';
import '../../models/activity_log_model.dart';

class ApiService extends ChangeNotifier {
  static final ApiService _instance = ApiService._internal();
  factory ApiService() => _instance;
  ApiService._internal() {
    if (kIsWeb && Uri.base.host.isNotEmpty) {
      _baseUrl = 'http://${Uri.base.host}:8000';
    }
  }

  String _baseUrl = AppConstants.defaultApiBaseUrl;
  String? _jwtToken = 'jwt-token-demo';
  bool _isBackendConnected = false;
  bool _hasCustomServer = false;
  String _lastError = '';
  Map<String, dynamic>? _lastClientConfig;

  String get baseUrl => _baseUrl;
  String? get jwtToken => _jwtToken;
  bool get isBackendConnected => _isBackendConnected;
  bool get hasCustomServer => _hasCustomServer;
  String get lastError => _lastError;
  Map<String, dynamic>? get lastClientConfig => _lastClientConfig;

  String normalizeServerUrl(String raw) {
    var u = raw.trim();
    if (u.isEmpty) return _baseUrl;
    if (!u.startsWith('http://') && !u.startsWith('https://')) {
      u = 'http://$u';
    }
    return u.replaceAll(RegExp(r'/+$'), '');
  }

  List<String> _candidateUrls() {
    if (_hasCustomServer) return <String>[_baseUrl];
    return <String>[
      _baseUrl,
      if (_baseUrl != AppConstants.publicApiBaseUrl) AppConstants.publicApiBaseUrl,
      if (_baseUrl != AppConstants.vpnApiBaseUrl) AppConstants.vpnApiBaseUrl,
    ];
  }

  Future<void> loadSavedConfig() async {
    final cfg = await loadSavedApiConfig();
    if (cfg != null) {
      final savedUrl = cfg['api_base_url']?.toString().trim() ?? '';
      if (savedUrl.isNotEmpty) {
        _baseUrl = normalizeServerUrl(savedUrl);
        _hasCustomServer = cfg['custom_server_mode'] == true;
        if (cfg['client_config'] is Map) {
          _lastClientConfig = Map<String, dynamic>.from(cfg['client_config'] as Map);
        }
        notifyListeners();
      }
    }
  }

  void setBaseUrl(String url, {bool isCustom = true}) {
    _baseUrl = normalizeServerUrl(url);
    _hasCustomServer = isCustom;
    notifyListeners();
  }

  Future<void> saveCustomBaseUrl(
    String url, {
    bool isCustom = true,
    Map<String, dynamic>? clientConfig,
  }) async {
    _baseUrl = normalizeServerUrl(url);
    _hasCustomServer = isCustom;
    if (clientConfig != null) {
      _lastClientConfig = clientConfig;
    }
    final existing = await loadSavedApiConfig() ?? <String, dynamic>{};
    existing['api_base_url'] = _baseUrl;
    existing['custom_server_mode'] = _hasCustomServer;
    if (_lastClientConfig != null) {
      existing['client_config'] = _lastClientConfig;
    }
    await saveSavedApiConfig(existing);
    notifyListeners();
  }

  Future<void> resetToDefaultServer() async {
    _hasCustomServer = false;
    _lastClientConfig = null;
    _baseUrl = (kIsWeb && Uri.base.host.isNotEmpty)
        ? 'http://${Uri.base.host}:8000'
        : AppConstants.defaultApiBaseUrl;
    await clearSavedApiConfig();
    notifyListeners();
  }

  Future<Map<String, dynamic>> testServerConnection(String rawUrl) async {
    final url = normalizeServerUrl(rawUrl);
    try {
      final res = await http.get(Uri.parse('$url/')).timeout(const Duration(seconds: 4));
      return {
        'ok': res.statusCode == 200,
        'url': url,
        'status': res.statusCode,
        'error': res.statusCode == 200 ? '' : 'HTTP ${res.statusCode}',
      };
    } catch (e) {
      return {
        'ok': false,
        'url': url,
        'status': 0,
        'error': e.toString(),
      };
    }
  }

  Future<Map<String, dynamic>?> fetchClientConfig(String rawUrl) async {
    final url = normalizeServerUrl(rawUrl);
    try {
      final res = await http
          .get(Uri.parse('$url/api/client-config'), headers: _buildHeaders())
          .timeout(const Duration(seconds: 4));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic>) {
          return decoded;
        }
      }
    } catch (e) {
      debugPrint('[ApiService] fetchClientConfig error on $url: $e');
    }
    return null;
  }

  Future<Map<String, dynamic>> configureAndSyncServer(
    String rawUrl, {
    bool isCustom = true,
  }) async {
    final testRes = await testServerConnection(rawUrl);
    final url = testRes['url'] as String;
    if (testRes['ok'] != true) {
      return {
        'ok': false,
        'url': url,
        'error': 'Không kết nối được tới $url (${testRes['error']})',
      };
    }

    final clientCfg = await fetchClientConfig(url);
    await saveCustomBaseUrl(url, isCustom: isCustom, clientConfig: clientCfg);
    await checkHealth();

    Map<String, dynamic>? syncRes;
    if (clientCfg != null && !kIsWeb) {
      syncRes = await syncClientTomlConfig(
        idServer: (clientCfg['id_server'] ?? '').toString(),
        relayServer: (clientCfg['relay_server'] ?? '').toString(),
        apiServer: (clientCfg['api_server'] ?? url).toString(),
        key: (clientCfg['key'] ?? '').toString(),
      );
    }

    return {
      'ok': true,
      'url': url,
      'client_config': clientCfg,
      'client_sync': syncRes,
    };
  }

  void setJwtToken(String? token) {
    _jwtToken = (token != null && token.isNotEmpty) ? token : 'jwt-token-demo';
    notifyListeners();
  }

  Map<String, String> _buildHeaders() {
    final token = (_jwtToken != null && _jwtToken!.isNotEmpty) ? _jwtToken! : 'jwt-token-demo';
    return <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json',
      'Authorization': 'Bearer $token',
    };
  }

  // --- HEALTH CHECK ---
  Future<bool> checkHealth() async {
    final urlsToTry = _candidateUrls();

    for (final url in urlsToTry) {
      try {
        final uri = Uri.parse('$url/');
        final res = await http.get(uri).timeout(const Duration(seconds: 2));
        if (res.statusCode == 200) {
          _baseUrl = url;
          _isBackendConnected = true;
          _lastError = '';
          notifyListeners();
          return true;
        }
      } catch (e) {
        _lastError = e.toString();
      }
    }

    _isBackendConnected = false;
    notifyListeners();
    return false;
  }

  // --- AUTH ---
  Future<Map<String, dynamic>> login(String username, String password) async {
    final cleanU = username.trim().toLowerCase();
    final cleanP = password.trim();

    final urlsToTry = _candidateUrls();

    for (final url in urlsToTry) {
      try {
        final uri = Uri.parse('$url/api/auth/login');
        final res = await http
            .post(uri, headers: _buildHeaders(), body: jsonEncode({'username': cleanU, 'password': cleanP}))
            .timeout(AppConstants.apiTimeout);

        if (res.statusCode == 200) {
          final data = jsonDecode(utf8.decode(res.bodyBytes));
          _baseUrl = url;
          _isBackendConnected = true;
          _jwtToken = data['token'] ?? 'jwt-vynex-token';

          // Tải toàn bộ danh sách mới nhất từ DB
          await getUsers();
          await getBranches();
          await getDepartments();
          await getDevices();
          await getPermissions();

          notifyListeners();
          return {
            'success': true,
            'data': data,
            'token': _jwtToken,
            'user': data['user'],
            'isFallback': false,
          };
        } else if (res.statusCode == 403) {
          // Tài khoản bị khóa / ngừng kích hoạt -> CHẶN ĐĂNG NHẬP, BÁO LỖI
          final data = jsonDecode(utf8.decode(res.bodyBytes));
          return {
            'success': false,
            'isLocked': true,
            'message': data['detail'] ?? 'Tài khoản này đang bị khóa. Vui lòng liên hệ Admin để mở khóa.',
          };
        } else if (res.statusCode == 401) {
          final data = jsonDecode(utf8.decode(res.bodyBytes));
          return {
            'success': false,
            'isLocked': false,
            'message': data['detail'] ?? 'Sai tên đăng nhập hoặc mật khẩu.',
          };
        }
      } catch (e) {
        debugPrint('[ApiService] login network exception on $url: $e');
      }
    }

    // Không cho phép đăng nhập offline khi không kết nối được máy chủ (chống bypass VPN / Admin Peer Binding)
    _isBackendConnected = false;
    notifyListeners();

    return {
      'success': false,
      'isLocked': false,
      'message': 'Không thể kết nối đến máy chủ. Vui lòng bật VPN và thử lại.',
    };
  }

  // --- USERS ---
  Future<List<UserModel>> getUsers() async {
    try {
      final uri = Uri.parse('$_baseUrl/api/users');
      final res = await http.get(uri, headers: _buildHeaders()).timeout(AppConstants.apiTimeout);
      if (res.statusCode == 200) {
        final json = jsonDecode(utf8.decode(res.bodyBytes));
        final list = (json['data'] as List).map((e) => UserModel.fromJson(e)).toList();
        if (list.isNotEmpty) {
          MockDataService().users = list;
        }
        _isBackendConnected = true;
        notifyListeners();
        return list;
      }
    } catch (e) {
      debugPrint('[ApiService] getUsers fallback due to: $e');
    }
    _isBackendConnected = false;
    notifyListeners();
    return MockDataService().users;
  }

  Future<bool> createUser(Map<String, dynamic> data) async {
    try {
      final uri = Uri.parse('$_baseUrl/api/users');
      final res = await http
          .post(uri, headers: _buildHeaders(), body: jsonEncode(data))
          .timeout(AppConstants.apiTimeout);
      if (res.statusCode == 200 || res.statusCode == 201) {
        _isBackendConnected = true;
        await getUsers();
        return true;
      }
    } catch (e) {
      debugPrint('[ApiService] createUser fallback due to: $e');
    }
    // Fallback: Add to mock service
    final newId = MockDataService().users.length + 1;
    final newUser = UserModel(
      userId: newId,
      username: data['username'] ?? 'user_$newId',
      fullName: data['full_name'] ?? 'User $newId',
      role: data['role_id'] == 1 ? UserRole.admin : (data['role_id'] == 2 ? UserRole.it : UserRole.employee),
      email: data['email'],
      phone: data['phone'],
      departmentId: data['department_id'],
      branchId: data['branch_id'],
    );
    MockDataService().users.add(newUser);
    notifyListeners();
    return true;
  }

  Future<bool> updateUser(int id, Map<String, dynamic> data) async {
    final urlsToTry = _candidateUrls();

    for (final url in urlsToTry) {
      try {
        final uri = Uri.parse('$url/api/users/$id');
        final res = await http
            .put(uri, headers: _buildHeaders(), body: jsonEncode(data))
            .timeout(AppConstants.apiTimeout);
        if (res.statusCode == 200) {
          _baseUrl = url;
          _isBackendConnected = true;
          await getUsers();
          return true;
        }
      } catch (e) {
        debugPrint('[ApiService] updateUser fallback on $url due to: $e');
      }
    }
    // Fallback MockDataService
    final idx = MockDataService().users.indexWhere((u) => u.userId == id);
    if (idx != -1) {
      final old = MockDataService().users[idx];
      MockDataService().users[idx] = UserModel(
        userId: old.userId,
        username: old.username,
        fullName: data['full_name'] ?? old.fullName,
        role: data['role_id'] != null
            ? (data['role_id'] == 1 ? UserRole.admin : (data['role_id'] == 2 ? UserRole.it : UserRole.employee))
            : old.role,
        departmentId: data['department_id'] ?? old.departmentId,
        departmentName: data['department_name'] ?? old.departmentName,
        branchId: data['branch_id'] ?? old.branchId,
        branchName: data['branch_name'] ?? old.branchName,
        email: data['email'] ?? old.email,
        phone: data['phone'] ?? old.phone,
        status: data['status'] ?? old.status,
        lastLogin: old.lastLogin,
      );
      notifyListeners();
    }
    return true;
  }

  Future<bool> resetPassword(int id, String newPassword) async {
    final cleanP = newPassword.trim();
    if (cleanP.isEmpty) return false;

    final urlsToTry = _candidateUrls();

    for (final url in urlsToTry) {
      try {
        final uri = Uri.parse('$url/api/users/$id/password');
        final res = await http
            .put(uri, headers: _buildHeaders(), body: jsonEncode({'new_password': cleanP}))
            .timeout(AppConstants.apiTimeout);
        if (res.statusCode == 200) {
          _baseUrl = url;
          _isBackendConnected = true;
          await getUsers();
          return true;
        }
      } catch (e) {
        debugPrint('[ApiService] resetPassword on $url error: $e');
      }
    }
    // Thử thêm đường dẫn updateUser truyền thống
    return updateUser(id, {'password_hash': cleanP});
  }

  Future<bool> deleteUser(int id) async {
    try {
      final uri = Uri.parse('$_baseUrl/api/users/$id');
      final res = await http.delete(uri, headers: _buildHeaders()).timeout(AppConstants.apiTimeout);
      if (res.statusCode == 200) {
        _isBackendConnected = true;
        await getUsers();
        return true;
      }
    } catch (e) {
      debugPrint('[ApiService] deleteUser fallback due to: $e');
    }
    MockDataService().users.removeWhere((u) => u.userId == id);
    notifyListeners();
    return true;
  }

  // --- DEVICES ---
  Future<List<DeviceModel>> getDevices() async {
    try {
      final uri = Uri.parse('$_baseUrl/api/devices');
      final res = await http.get(uri, headers: _buildHeaders()).timeout(AppConstants.apiTimeout);
      if (res.statusCode == 200) {
        final json = jsonDecode(utf8.decode(res.bodyBytes));
        final list = (json['data'] as List).map((e) => DeviceModel.fromJson(e)).toList();
        MockDataService().devices = list;
        _isBackendConnected = true;
        notifyListeners();
        return list;
      }
    } catch (e) {
      debugPrint('[ApiService] getDevices fallback due to: $e');
    }
    _isBackendConnected = false;
    notifyListeners();
    return MockDataService().devices;
  }

  Future<bool> createDevice(Map<String, dynamic> data) async {
    try {
      final uri = Uri.parse('$_baseUrl/api/devices');
      final res = await http
          .post(uri, headers: _buildHeaders(), body: jsonEncode(data))
          .timeout(AppConstants.apiTimeout);
      if (res.statusCode == 200 || res.statusCode == 201) {
        _isBackendConnected = true;
        await getDevices();
        return true;
      }
    } catch (e) {
      debugPrint('[ApiService] createDevice fallback due to: $e');
    }
    final newId = MockDataService().devices.length + 1;
    final dev = DeviceModel(
      deviceId: newId,
      vynexId: data['rustdesk_id'] ?? data['vynex_id'] ?? '${(100 + newId * 13)} ${(200 + newId * 17)} ${(300 + newId * 19)}',
      name: data['device_name'] ?? 'Thiết bị mới #$newId',
      userId: data['user_id'],
      departmentId: data['department_id'],
      branchId: data['branch_id'],
      deviceType: data['device_type'] ?? 'desktop',
      ipAddress: data['ip_address'] ?? '10.13.13.${2 + newId}',
      status: 'online',
      lastHeartbeat: DateTime.now(),
      lastOnline: DateTime.now(),
    );
    MockDataService().devices.add(dev);
    notifyListeners();
    return true;
  }

  Future<Map<String, dynamic>?> createDeviceWithVpn(Map<String, dynamic> data) async {
    try {
      final uri = Uri.parse('$_baseUrl/api/devices');
      final res = await http
          .post(uri, headers: _buildHeaders(), body: jsonEncode(data))
          .timeout(const Duration(seconds: 10));
      if (res.statusCode == 200 || res.statusCode == 201) {
        final decoded = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
        _isBackendConnected = true;
        await getDevices();
        return decoded;
      }
    } catch (e) {
      debugPrint('[ApiService] createDeviceWithVpn error: $e');
    }
    return null;
  }

  Future<Map<String, dynamic>?> provisionDeviceVpn(int deviceId) async {
    try {
      final uri = Uri.parse('$_baseUrl/api/devices/$deviceId/provision-vpn');
      final res = await http
          .post(uri, headers: _buildHeaders())
          .timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
        _isBackendConnected = true;
        await getDevices();
        return decoded;
      }
    } catch (e) {
      debugPrint('[ApiService] provisionDeviceVpn error: $e');
    }
    return null;
  }

  Future<bool> updateDevice(int id, Map<String, dynamic> data) async {
    try {
      final uri = Uri.parse('$_baseUrl/api/devices/$id');
      final res = await http
          .put(uri, headers: _buildHeaders(), body: jsonEncode(data))
          .timeout(AppConstants.apiTimeout);
      if (res.statusCode == 200) {
        _isBackendConnected = true;
        await getDevices();
        return true;
      }
    } catch (e) {
      debugPrint('[ApiService] updateDevice fallback due to: $e');
    }
    final idx = MockDataService().devices.indexWhere((d) => d.deviceId == id);
    if (idx != -1) {
      final old = MockDataService().devices[idx];
      MockDataService().devices[idx] = old.copyWith(
        name: data['device_name'] ?? old.name,
        ipAddress: data['ip_address'] ?? old.ipAddress,
        departmentId: data['department_id'] ?? old.departmentId,
        branchId: data['branch_id'] ?? old.branchId,
      );
      notifyListeners();
    }
    return true;
  }

  Future<bool> deleteDevice(int id) async {
    try {
      final uri = Uri.parse('$_baseUrl/api/devices/$id');
      final res = await http.delete(uri, headers: _buildHeaders()).timeout(AppConstants.apiTimeout);
      if (res.statusCode == 200) {
        _isBackendConnected = true;
        MockDataService().devices.removeWhere((d) => d.deviceId == id);
        notifyListeners();
        await getDevices();
        return true;
      }
    } catch (e) {
      debugPrint('[ApiService] deleteDevice fallback due to: $e');
    }
    MockDataService().devices.removeWhere((d) => d.deviceId == id);
    notifyListeners();
    return true;
  }

  // --- SUPPORT REQUESTS ---
  Future<List<SupportRequestModel>> getSupportRequests() async {
    try {
      final uri = Uri.parse('$_baseUrl/api/support-requests');
      final res = await http.get(uri, headers: _buildHeaders()).timeout(AppConstants.apiTimeout);
      if (res.statusCode == 200) {
        final json = jsonDecode(utf8.decode(res.bodyBytes));
        final list = (json['data'] as List).map((e) => SupportRequestModel.fromJson(e)).toList();
        _isBackendConnected = true;
        notifyListeners();
        return list;
      }
    } catch (e) {
      debugPrint('[ApiService] getSupportRequests fallback: $e');
    }
    _isBackendConnected = false;
    notifyListeners();
    return MockDataService().supportRequests;
  }

  Future<bool> createSupportRequest(SupportRequestModel req) async {
    try {
      final uri = Uri.parse('$_baseUrl/api/support-requests');
      final res = await http
          .post(uri, headers: _buildHeaders(), body: jsonEncode(req.toJson()))
          .timeout(AppConstants.apiTimeout);
      if (res.statusCode == 200 || res.statusCode == 201) {
        _isBackendConnected = true;
        return true;
      }
    } catch (e) {
      debugPrint('[ApiService] createSupportRequest fallback: $e');
    }
    // Smart Fallback nếu API chưa kết nối
    if (!MockDataService().supportRequests.any((t) => t.requestId == req.requestId)) {
      MockDataService().supportRequests.insert(0, req);
    }
    MockDataService().notifications.insert(
          0,
          NotificationModel(
            notificationId: MockDataService().notifications.length + 1,
            userId: 2, // notify IT
            title: 'Yêu cầu hỗ trợ mới #${req.requestId}',
            content: '${req.employeeName}: "${req.title}"',
            type: 'support_request',
            referenceId: req.requestId,
            createdAt: DateTime.now(),
          ),
        );
    notifyListeners();
    return true;
  }

  Future<bool> acceptSupportRequest(int requestId, int itId) async {
    try {
      final uri = Uri.parse('$_baseUrl/api/support-requests/$requestId/accept?it_id=$itId');
      final res = await http.put(uri, headers: _buildHeaders()).timeout(AppConstants.apiTimeout);
      if (res.statusCode == 200) {
        _isBackendConnected = true;
        return true;
      }
    } catch (e) {
      debugPrint('[ApiService] acceptSupportRequest fallback: $e');
    }
    return true;
  }

  Future<bool> rejectSupportRequest(
    int requestId, 
    String reason, {
    int? itUserId, 
    bool isAdmin = false,
  }) async {
    try {
      var urlStr = '$_baseUrl/api/support-requests/$requestId/reject?reason=${Uri.encodeComponent(reason)}&is_admin=$isAdmin';
      if (itUserId != null) {
        urlStr += '&it_id=$itUserId';
      }
      final uri = Uri.parse(urlStr);
      final res = await http.put(uri, headers: _buildHeaders()).timeout(AppConstants.apiTimeout);
      if (res.statusCode == 200) {
        _isBackendConnected = true;
        return true;
      }
    } catch (e) {
      debugPrint('[ApiService] rejectSupportRequest fallback: $e');
    }
    return true;
  }

  Future<bool> cancelSupportRequest(int requestId) async {
    try {
      final uri = Uri.parse('$_baseUrl/api/support-requests/$requestId/cancel');
      final res = await http.put(uri, headers: _buildHeaders()).timeout(AppConstants.apiTimeout);
      if (res.statusCode == 200) {
        _isBackendConnected = true;
        return true;
      }
    } catch (e) {
      debugPrint('[ApiService] cancelSupportRequest fallback: $e');
    }
    return true;
  }

  Future<bool> completeSupportRequest(int requestId) async {
    try {
      final uri = Uri.parse('$_baseUrl/api/support-requests/$requestId/complete');
      final res = await http.put(uri, headers: _buildHeaders()).timeout(AppConstants.apiTimeout);
      if (res.statusCode == 200) {
        _isBackendConnected = true;
        return true;
      }
    } catch (e) {
      debugPrint('[ApiService] completeSupportRequest fallback: $e');
    }
    return true;
  }

  Future<bool> rateSupportRequest(int requestId, int rating, String feedback) async {
    try {
      final uri = Uri.parse('$_baseUrl/api/support-requests/$requestId/rate');
      final res = await http.post(
        uri,
        headers: _buildHeaders(),
        body: jsonEncode({'rating': rating, 'feedback': feedback}),
      ).timeout(AppConstants.apiTimeout);
      if (res.statusCode == 200) {
        _isBackendConnected = true;
        return true;
      }
    } catch (e) {
      debugPrint('[ApiService] rateSupportRequest fallback: $e');
    }
    return true;
  }

  // --- PERMISSIONS ---
  Future<List<PermissionModel>> getPermissions() async {
    try {
      final uri = Uri.parse('$_baseUrl/api/permissions');
      final res = await http.get(uri, headers: _buildHeaders()).timeout(AppConstants.apiTimeout);
      if (res.statusCode == 200) {
        final json = jsonDecode(utf8.decode(res.bodyBytes));
        final list = (json['data'] as List).map((e) => PermissionModel.fromJson(e)).toList();
        _isBackendConnected = true;
        notifyListeners();
        return list;
      }
    } catch (e) {
      debugPrint('[ApiService] getPermissions fallback: $e');
    }
    _isBackendConnected = false;
    notifyListeners();
    return MockDataService().permissions;
  }

  Future<bool> grantPermission(PermissionModel permission) async {
    try {
      final uri = Uri.parse('$_baseUrl/api/permissions');
      final res = await http
          .post(uri, headers: _buildHeaders(), body: jsonEncode(permission.toJson()))
          .timeout(AppConstants.apiTimeout);
      if (res.statusCode == 200 || res.statusCode == 201) {
        _isBackendConnected = true;
        return true;
      }
    } catch (e) {
      debugPrint('[ApiService] grantPermission fallback: $e');
    }
    MockDataService().permissions.insert(0, permission);
    MockDataService().notifications.insert(
          0,
          NotificationModel(
            notificationId: MockDataService().notifications.length + 1,
            userId: permission.userId,
            title: 'Admin đã cấp quyền máy ${permission.deviceName}',
            content: 'Thời hạn: ${permission.expiryLabel} - Quyền: ${permission.permissionType.toUpperCase()}',
            type: 'permission_granted',
            referenceId: permission.permissionId,
            createdAt: DateTime.now(),
          ),
        );
    notifyListeners();
    return true;
  }

  Future<bool> revokePermission(int permissionId) async {
    try {
      final uri = Uri.parse('$_baseUrl/api/permissions/$permissionId/revoke');
      final res = await http.put(uri, headers: _buildHeaders()).timeout(AppConstants.apiTimeout);
      if (res.statusCode == 200) {
        _isBackendConnected = true;
        return true;
      }
    } catch (e) {
      debugPrint('[ApiService] revokePermission fallback: $e');
    }
    final index = MockDataService().permissions.indexWhere((p) => p.permissionId == permissionId);
    if (index != -1) {
      final existing = MockDataService().permissions[index];
      MockDataService().permissions[index] = existing.copyWith(
        revokedAt: DateTime.now(),
        status: false,
        notes: '${existing.notes ?? ""} (Đã thu hồi bởi Admin lúc ${DateTime.now().hour}:${DateTime.now().minute})',
      );
    }
    notifyListeners();
    return true;
  }

  Future<bool> rejectPermissionRequest({
    required int notificationId,
    required int itUserId,
    required int deviceId,
    String? reason,
  }) async {
    final urlsToTry = _candidateUrls();

    final body = {
      'notification_id': notificationId,
      'it_user_id': itUserId,
      'device_id': deviceId,
      'reason': reason ?? 'Admin từ chối yêu cầu cấp quyền',
    };

    for (final url in urlsToTry) {
      try {
        final uri = Uri.parse('$url/api/permissions/reject');
        final res = await http
            .post(uri, headers: _buildHeaders(), body: jsonEncode(body))
            .timeout(AppConstants.apiTimeout);
        if (res.statusCode == 200) {
          _baseUrl = url;
          _isBackendConnected = true;
          return true;
        }
      } catch (e) {
        debugPrint('[ApiService] rejectPermissionRequest error on $url: $e');
      }
    }
    return false;
  }

  // --- SESSIONS ---
  Future<List<RemoteSessionModel>> getSessions() async {
    try {
      final uri = Uri.parse('$_baseUrl/api/sessions');
      final res = await http.get(uri, headers: _buildHeaders()).timeout(AppConstants.apiTimeout);
      if (res.statusCode == 200) {
        final json = jsonDecode(utf8.decode(res.bodyBytes));
        final list = (json['data'] as List).map((e) => RemoteSessionModel.fromJson(e)).toList();
        _isBackendConnected = true;
        notifyListeners();
        return list;
      }
    } catch (e) {
      debugPrint('[ApiService] getSessions fallback: $e');
    }
    _isBackendConnected = false;
    notifyListeners();
    return MockDataService().sessions;
  }

  Future<bool> logSession(RemoteSessionModel session) async {
    try {
      final uri = Uri.parse('$_baseUrl/api/sessions');
      final res = await http
          .post(uri, headers: _buildHeaders(), body: jsonEncode(session.toJson()))
          .timeout(AppConstants.apiTimeout);
      if (res.statusCode == 200 || res.statusCode == 201) {
        _isBackendConnected = true;
        return true;
      }
    } catch (e) {
      debugPrint('[ApiService] logSession fallback: $e');
    }
    MockDataService().sessions.insert(0, session);
    notifyListeners();
    return true;
  }

  // --- ACTIVITY LOGS (AUDIT) ---
  Future<List<ActivityLogModel>> getActivityLogs() async {
    try {
      final uri = Uri.parse('$_baseUrl/api/activity-logs');
      final res = await http.get(uri, headers: _buildHeaders()).timeout(AppConstants.apiTimeout);
      if (res.statusCode == 200) {
        final json = jsonDecode(utf8.decode(res.bodyBytes));
        final list = (json['data'] as List).map((e) => ActivityLogModel.fromJson(e)).toList();
        MockDataService().activityLogs = list;
        _isBackendConnected = true;
        notifyListeners();
        return list;
      }
    } catch (e) {
      debugPrint('[ApiService] getActivityLogs fallback: $e');
    }
    return MockDataService().activityLogs;
  }

  // --- BRANCHES (TRỤ SỞ) ---
  Future<List<BranchModel>> getBranches() async {
    try {
      final uri = Uri.parse('$_baseUrl/api/branches');
      final res = await http.get(uri, headers: _buildHeaders()).timeout(AppConstants.apiTimeout);
      if (res.statusCode == 200) {
        final json = jsonDecode(utf8.decode(res.bodyBytes));
        final list = (json['data'] as List).map((e) => BranchModel.fromJson(e)).toList();
        MockDataService().branches = list;
        _isBackendConnected = true;
        notifyListeners();
        return list;
      }
    } catch (e) {
      debugPrint('[ApiService] getBranches fallback: $e');
    }
    return MockDataService().branches;
  }

  Future<bool> createBranch(Map<String, dynamic> data) async {
    try {
      final uri = Uri.parse('$_baseUrl/api/branches');
      final res = await http
          .post(uri, headers: _buildHeaders(), body: jsonEncode(data))
          .timeout(AppConstants.apiTimeout);
      if (res.statusCode == 200 || res.statusCode == 201) {
        _isBackendConnected = true;
        await getBranches();
        return true;
      }
    } catch (e) {
      debugPrint('[ApiService] createBranch fallback: $e');
    }
    final newId = MockDataService().branches.isEmpty
        ? 1
        : MockDataService().branches.map((b) => b.branchId).reduce((a, b) => a > b ? a : b) + 1;
    MockDataService().branches.add(BranchModel(
      branchId: newId,
      code: (data['code'] ?? 'BRANCH_$newId').toString().toUpperCase(),
      name: data['name'] ?? 'Trụ sở #$newId',
      address: data['address'],
      ipSubnet: data['ip_subnet'],
    ));
    notifyListeners();
    return true;
  }

  Future<bool> updateBranch(int id, Map<String, dynamic> data) async {
    try {
      final uri = Uri.parse('$_baseUrl/api/branches/$id');
      final res = await http
          .put(uri, headers: _buildHeaders(), body: jsonEncode(data))
          .timeout(AppConstants.apiTimeout);
      if (res.statusCode == 200) {
        _isBackendConnected = true;
        await getBranches();
        return true;
      }
    } catch (e) {
      debugPrint('[ApiService] updateBranch fallback: $e');
    }
    final idx = MockDataService().branches.indexWhere((b) => b.branchId == id);
    if (idx != -1) {
      final old = MockDataService().branches[idx];
      MockDataService().branches[idx] = BranchModel(
        branchId: old.branchId,
        code: (data['code'] ?? old.code).toString().toUpperCase(),
        name: data['name'] ?? old.name,
        address: data['address'] ?? old.address,
        ipSubnet: data['ip_subnet'] ?? old.ipSubnet,
        memberCount: old.memberCount,
        deviceCount: old.deviceCount,
      );
      notifyListeners();
    }
    return true;
  }

  Future<bool> deleteBranch(int id) async {
    try {
      final uri = Uri.parse('$_baseUrl/api/branches/$id');
      final res = await http.delete(uri, headers: _buildHeaders()).timeout(AppConstants.apiTimeout);
      if (res.statusCode == 200) {
        _isBackendConnected = true;
        await getBranches();
        await getUsers();
        await getDevices();
        return true;
      }
    } catch (e) {
      debugPrint('[ApiService] deleteBranch fallback: $e');
    }
    MockDataService().branches.removeWhere((b) => b.branchId == id);
    notifyListeners();
    return true;
  }

  // --- DEPARTMENTS ---
  Future<List<DepartmentModel>> getDepartments() async {
    try {
      final uri = Uri.parse('$_baseUrl/api/departments');
      final res = await http.get(uri, headers: _buildHeaders()).timeout(AppConstants.apiTimeout);
      if (res.statusCode == 200) {
        final json = jsonDecode(utf8.decode(res.bodyBytes));
        final list = (json['data'] as List).map((e) => DepartmentModel.fromJson(e)).toList();
        if (list.isNotEmpty) {
          MockDataService().departments = list;
          _isBackendConnected = true;
          notifyListeners();
          return list;
        }
      }
    } catch (e) {
      debugPrint('[ApiService] getDepartments fallback: $e');
    }
    return MockDataService().departments;
  }

  Future<bool> createDepartment(Map<String, dynamic> data) async {
    try {
      final uri = Uri.parse('$_baseUrl/api/departments');
      final res = await http
          .post(uri, headers: _buildHeaders(), body: jsonEncode(data))
          .timeout(AppConstants.apiTimeout);
      if (res.statusCode == 200 || res.statusCode == 201) {
        _isBackendConnected = true;
        await getDepartments();
        return true;
      }
    } catch (e) {
      debugPrint('[ApiService] createDepartment fallback: $e');
    }
    final newId = MockDataService().departments.length + 1;
    final dept = DepartmentModel(
      departmentId: newId,
      name: data['name'] ?? 'Phòng ban #$newId',
      description: data['description'],
      managerId: data['manager_id'],
      managerName: data['manager_name'],
      memberCount: 0,
      deviceCount: 0,
    );
    MockDataService().departments.add(dept);
    notifyListeners();
    return true;
  }

  Future<bool> updateDepartment(int id, Map<String, dynamic> data) async {
    try {
      final uri = Uri.parse('$_baseUrl/api/departments/$id');
      final res = await http
          .put(uri, headers: _buildHeaders(), body: jsonEncode(data))
          .timeout(AppConstants.apiTimeout);
      if (res.statusCode == 200) {
        _isBackendConnected = true;
        await getDepartments();
        return true;
      }
    } catch (e) {
      debugPrint('[ApiService] updateDepartment fallback: $e');
    }
    final idx = MockDataService().departments.indexWhere((d) => d.departmentId == id);
    if (idx != -1) {
      final old = MockDataService().departments[idx];
      MockDataService().departments[idx] = DepartmentModel(
        departmentId: old.departmentId,
        name: data['name'] ?? old.name,
        description: data['description'] ?? old.description,
        managerId: data['manager_id'] ?? old.managerId,
        managerName: data['manager_name'] ?? old.managerName,
        memberCount: old.memberCount,
        deviceCount: old.deviceCount,
      );
      notifyListeners();
    }
    return true;
  }

  Future<bool> deleteDepartment(int id) async {
    try {
      final uri = Uri.parse('$_baseUrl/api/departments/$id');
      final res = await http.delete(uri, headers: _buildHeaders()).timeout(AppConstants.apiTimeout);
      if (res.statusCode == 200) {
        _isBackendConnected = true;
        await getDepartments();
        return true;
      }
    } catch (e) {
      debugPrint('[ApiService] deleteDepartment fallback: $e');
    }
    MockDataService().departments.removeWhere((d) => d.departmentId == id);
    notifyListeners();
    return true;
  }

  // --- NOTIFICATIONS (THEO TAB 2, TAB 3 & LỖI 2.2) ---
  Future<List<NotificationModel>> getNotifications({int? userId, UserRole? role}) async {
    try {
      final roleStr = role == UserRole.admin
          ? 'admin'
          : (role == UserRole.it ? 'it' : 'employee');
      final uri = Uri.parse('$_baseUrl/api/notifications?user_id=${userId ?? 0}&role=$roleStr');
      final res = await http.get(uri, headers: _buildHeaders()).timeout(AppConstants.apiTimeout);
      if (res.statusCode == 200) {
        final json = jsonDecode(utf8.decode(res.bodyBytes));
        final list = (json['data'] as List).map((e) => NotificationModel.fromJson(e)).toList();
        _isBackendConnected = true;
        notifyListeners();
        return list;
      }
    } catch (e) {
      debugPrint('[ApiService] getNotifications fallback: $e');
    }

    // FALLBACK LỌC CHUẨN 3 VAI TRÒ (RBAC NOTIFICATIONS):
    final allNotifs = MockDataService().notifications;
    if (role == UserRole.admin) {
      // 1. Admin: Nhận và xem được mọi thông báo trong hệ thống
      return List<NotificationModel>.from(allNotifs);
    } else if (role == UserRole.it) {
      // 2. IT Staff: Chỉ nhận thông báo yêu cầu hỗ trợ mới từ nhân viên,
      // thông báo Admin cấp/thu hồi quyền, và thông báo liên quan trực tiếp đến phiên của IT
      return allNotifs.where((n) {
        if (n.type == 'support_request') return true;
        if (n.type == 'permission_granted' || n.type == 'permission_revoked') {
          return userId == null || n.userId == userId || n.userId == 2;
        }
        if (n.type == 'session_started' || n.type == 'session_ended') {
          return userId == null || n.userId == userId || n.userId == 2;
        }
        if (n.type == 'permission_request') {
          return n.userId == userId;
        }
        return false;
      }).toList();
    } else {
      // 3. Nhân viên: CHỈ nhận thông báo phản hồi về trạng thái yêu cầu của chính mình
      return allNotifs.where((n) {
        return userId != null && n.userId == userId;
      }).toList();
    }
  }

  Future<bool> sendNotification(NotificationModel notif) async {
    try {
      final uri = Uri.parse('$_baseUrl/api/notifications');
      await http.post(
        uri,
        headers: _buildHeaders(),
        body: jsonEncode(notif.toJson()),
      ).timeout(AppConstants.apiTimeout);
    } catch (_) {}
    MockDataService().notifications.insert(0, notif);
    notifyListeners();
    return true;
  }

  Future<void> markNotificationAsRead(int id) async {
    try {
      final uri = Uri.parse('$_baseUrl/api/notifications/$id/read');
      await http.put(uri, headers: _buildHeaders()).timeout(AppConstants.apiTimeout);
    } catch (_) {}
    final idx = MockDataService().notifications.indexWhere((n) => n.notificationId == id);
    if (idx != -1) {
      MockDataService().notifications[idx] = MockDataService().notifications[idx].copyWith(isRead: true);
      notifyListeners();
    }
  }

  Future<void> markAllNotificationsAsRead({int? userId}) async {
    try {
      final uri = Uri.parse('$_baseUrl/api/notifications/read-all${userId != null ? '?user_id=$userId' : ''}');
      await http.put(uri, headers: _buildHeaders()).timeout(AppConstants.apiTimeout);
    } catch (_) {}
    for (int i = 0; i < MockDataService().notifications.length; i++) {
      if (userId == null || MockDataService().notifications[i].userId == userId) {
        MockDataService().notifications[i] = MockDataService().notifications[i].copyWith(isRead: true);
      }
    }
    notifyListeners();
  }

  // --- SYSTEM PERFORMANCE & MONITORING ---
  Future<bool> checkPermission({required int userId, int deviceId = 0, String rustdeskId = ''}) async {
    final res = await checkPermissionWithCredential(
      userId: userId,
      deviceId: deviceId,
      rustdeskId: rustdeskId,
    );
    return res['allowed'] == true;
  }

  Future<Map<String, dynamic>> checkPermissionWithCredential({
    required int userId,
    int deviceId = 0,
    String rustdeskId = '',
  }) async {
    try {
      final cleanRid = rustdeskId.replaceAll(' ', '');
      final uri = Uri.parse('$_baseUrl/api/permissions/check?user_id=$userId&device_id=$deviceId&rustdesk_id=$cleanRid');
      final res = await http.get(uri, headers: _buildHeaders()).timeout(AppConstants.apiTimeout);
      if (res.statusCode == 200) {
        return jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
      }
    } catch (_) {}
    return {'allowed': false, 'has_saved_password': false, 'saved_password': null};
  }

  Future<bool> saveDeviceCredential({
    required int userId,
    required int deviceId,
    required String password,
  }) async {
    try {
      final uri = Uri.parse('$_baseUrl/api/devices/$deviceId/credential');
      final res = await http
          .post(
            uri,
            headers: _buildHeaders(),
            body: jsonEncode({'user_id': userId, 'password': password}),
          )
          .timeout(AppConstants.apiTimeout);
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  Future<bool> deleteDeviceCredential({
    required int userId,
    required int deviceId,
  }) async {
    try {
      final uri = Uri.parse('$_baseUrl/api/devices/$deviceId/credential?user_id=$userId');
      final res = await http.delete(uri, headers: _buildHeaders()).timeout(AppConstants.apiTimeout);
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  Future<void> syncLocalClientPermanentPassword() async {
    if (kIsWeb) return;
    try {
      final info = await ensureLocalClientPermanentPassword();
      if (info == null) return;
      final rid = (info['rustdesk_id'] ?? '').toString().trim();
      final pwd = (info['permanent_password'] ?? '').toString().trim();
      if (rid.isEmpty || pwd.isEmpty) return;

      await http
          .post(
            Uri.parse('$_baseUrl/api/devices/sync-permanent-password'),
            headers: _buildHeaders(),
            body: jsonEncode({'rustdesk_id': rid, 'permanent_password': pwd}),
          )
          .timeout(AppConstants.apiTimeout);
    } catch (e) {
      debugPrint('[ApiService] syncLocalClientPermanentPassword warning: $e');
    }
  }

  Future<void> endAutoSession({int itUserId = 0, int deviceId = 0, String rustdeskId = ''}) async {
    try {
      final cleanRid = rustdeskId.replaceAll(' ', '');
      final uri = Uri.parse('$_baseUrl/api/sessions/end-auto?it_user_id=$itUserId&device_id=$deviceId&rustdesk_id=$cleanRid');
      await http.post(uri, headers: _buildHeaders()).timeout(AppConstants.apiTimeout);
    } catch (_) {}
  }

  Future<Map<String, dynamic>?> getSystemPerformance() async {
    try {
      final sw = Stopwatch()..start();
      final uri = Uri.parse('$_baseUrl/api/system/performance');
      final res = await http.get(uri, headers: _buildHeaders()).timeout(AppConstants.apiTimeout);
      sw.stop();
      if (res.statusCode == 200) {
        final data = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
        data['api_rtt_ms'] = sw.elapsedMilliseconds;
        return data;
      }
    } catch (_) {}
    return null;
  }

  Future<Map<String, dynamic>> runQuickBenchmark({int totalRequests = 40, int concurrency = 10}) async {
    final latencies = <int>[];
    int errors = 0;
    final wall = Stopwatch()..start();
    final batches = (totalRequests / concurrency).ceil();
    for (int b = 0; b < batches; b++) {
      final count = ((b + 1) * concurrency > totalRequests) ? (totalRequests - b * concurrency) : concurrency;
      await Future.wait(List.generate(count, (_) async {
        final sw = Stopwatch()..start();
        try {
          final uri = Uri.parse('$_baseUrl/api/system/performance');
          final res = await http.get(uri, headers: _buildHeaders()).timeout(AppConstants.apiTimeout);
          sw.stop();
          latencies.add(sw.elapsedMilliseconds);
          if (res.statusCode >= 500) errors++;
        } catch (_) {
          sw.stop();
          latencies.add(sw.elapsedMilliseconds);
          errors++;
        }
      }));
    }
    wall.stop();
    latencies.sort();
    final avg = latencies.isEmpty ? 0.0 : latencies.reduce((a, b) => a + b) / latencies.length;
    final p50 = latencies.isEmpty ? 0 : latencies[(latencies.length * 0.50).floor().clamp(0, latencies.length - 1)];
    final p95 = latencies.isEmpty ? 0 : latencies[(latencies.length * 0.95).floor().clamp(0, latencies.length - 1)];
    final wallSec = wall.elapsedMilliseconds / 1000.0;
    return {
      'requests': totalRequests,
      'concurrency': concurrency,
      'errors': errors,
      'avg_ms': avg.toStringAsFixed(1),
      'p50_ms': p50,
      'p95_ms': p95,
      'max_ms': latencies.isEmpty ? 0 : latencies.last,
      'rps': wallSec > 0 ? (totalRequests / wallSec).toStringAsFixed(1) : '0',
    };
  }
}
