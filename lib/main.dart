import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'core/constants.dart';
import 'core/theme.dart';
import 'core/network/api_service.dart';
import 'services/auth_service.dart';
import 'services/permission_service.dart';
import 'services/support_ticket_service.dart';
import 'shared/widgets/sidebar.dart';
import 'shared/widgets/top_bar.dart';
import 'features/auth/login_page.dart';
import 'features/overview_connect/overview_page.dart';
import 'features/devices/devices_page.dart';
import 'features/support_tickets/support_tickets_page.dart';
import 'features/support_tickets/employee_support_page.dart';
import 'features/permissions/permissions_page.dart';
import 'features/users_depts/users_depts_page.dart';
import 'features/reports_logs/reports_logs_page.dart';
import 'features/performance/performance_page.dart';
import 'features/settings/settings_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await ApiService().loadSavedConfig();
  runApp(const VynexApp());
}

class VynexApp extends StatefulWidget {
  const VynexApp({Key? key}) : super(key: key);

  @override
  State<VynexApp> createState() => _VynexAppState();
}

class _VynexAppState extends State<VynexApp> {
  bool _isDark = true; // Default dark theme inspired by modern RustDesk

  void _toggleTheme() {
    setState(() {
      _isDark = !_isDark;
    });
  }

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AuthService()),
        ChangeNotifierProvider(
          create: (_) => ApiService()
            ..checkHealth()
            ..getUsers()
            ..getBranches()
            ..getDepartments()
            ..getDevices(),
        ),
        ChangeNotifierProvider(create: (_) => PermissionService()),
        ChangeNotifierProvider(create: (_) => SupportTicketService()),
      ],
      child: MaterialApp(
        title: AppConstants.appFullName,
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightTheme,
        darkTheme: AppTheme.darkTheme,
        themeMode: _isDark ? ThemeMode.dark : ThemeMode.light,
        builder: (context, child) {
          return DefaultTextStyle(
            style: const TextStyle(
              fontFamily: AppTheme.defaultFont,
              fontFamilyFallback: AppTheme.fontFallbacks,
            ),
            child: child ?? const SizedBox(),
          );
        },
        home: DashboardShell(
          isDark: _isDark,
          onToggleTheme: _toggleTheme,
        ),
      ),
    );
  }
}

class DashboardShell extends StatefulWidget {
  final bool isDark;
  final VoidCallback onToggleTheme;

  const DashboardShell({
    Key? key,
    required this.isDark,
    required this.onToggleTheme,
  }) : super(key: key);

  @override
  State<DashboardShell> createState() => _DashboardShellState();
}

class _DashboardShellState extends State<DashboardShell> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  String _activeRoute = 'overview';
  bool _isSidebarCollapsed = false;

  void _navigateTo(String route) {
    setState(() {
      _activeRoute = route;
    });
  }

  @override
  Widget build(BuildContext context) {
    final auth = Provider.of<AuthService>(context);

    // If logged out -> show LoginPage
    if (!auth.isAuthenticated) {
      return const LoginPage();
    }

    final isEmployee = auth.activeRole == UserRole.employee;

    // Phân định nghiêm ngặt luồng giao diện theo Lỗi 2.4:
    // Nhân viên tuyệt đối không được truy cập Overview hoặc các màn hình quản trị
    String currentRoute = _activeRoute;
    if (isEmployee) {
      if (currentRoute != 'employee_create_ticket' && currentRoute != 'employee_my_tickets') {
        currentRoute = 'employee_my_tickets';
      }
    } else {
      if (currentRoute == 'employee_create_ticket' || currentRoute == 'employee_my_tickets') {
        currentRoute = 'overview';
      }
    }

    Widget activePage;
    if (isEmployee) {
      activePage = EmployeeSupportPage(
        viewMode: currentRoute,
        onSwitchView: _navigateTo,
      );
    } else {
      switch (currentRoute) {
        case 'overview':
          activePage = OverviewPage(onNavigate: _navigateTo);
          break;
        case 'tickets':
          activePage = const SupportTicketsPage();
          break;
        case 'devices':
          activePage = const DevicesPage();
          break;
        case 'permissions':
          activePage = const PermissionsPage();
          break;
        case 'users':
          activePage = const UsersDeptsPage();
          break;
        case 'reports':
          activePage = const ReportsLogsPage();
          break;
        case 'performance':
          activePage = const PerformancePage();
          break;
        case 'settings':
          activePage = const SettingsPage();
          break;
        default:
          activePage = OverviewPage(onNavigate: _navigateTo);
      }
    }

    final isMobile = MediaQuery.of(context).size.width < 850;

    return Scaffold(
      key: _scaffoldKey,
      drawer: isMobile
          ? Drawer(
              width: 250,
              child: SafeArea(
                child: Sidebar(
                  activeRoute: currentRoute,
                  onSelectRoute: (route) {
                    _navigateTo(route);
                    Navigator.of(context).pop();
                  },
                  isCollapsed: false,
                  isDark: widget.isDark,
                ),
              ),
            )
          : null,
      body: SafeArea(
        child: Row(
          children: [
            // Left Sidebar on Desktop/Tablet
            if (!isMobile)
              Sidebar(
                activeRoute: currentRoute,
                onSelectRoute: _navigateTo,
                isCollapsed: _isSidebarCollapsed,
                isDark: widget.isDark,
              ),

            // Main Content Area
            Expanded(
              child: Column(
                children: [
                  // TopBar Header
                  TopBar(
                    onToggleSidebar: () {
                      if (isMobile) {
                        _scaffoldKey.currentState?.openDrawer();
                      } else {
                        setState(() {
                          _isSidebarCollapsed = !_isSidebarCollapsed;
                        });
                      }
                    },
                    onToggleTheme: widget.onToggleTheme,
                    isDark: widget.isDark,
                  ),

                  // Active Page View
                  Expanded(
                    child: Container(
                      color: widget.isDark
                          ? const Color(0xFF0F172A)
                          : const Color(0xFFF1F5F9),
                      child: activePage,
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
}
