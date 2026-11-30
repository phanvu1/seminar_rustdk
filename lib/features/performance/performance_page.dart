import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/constants.dart';
import '../../core/network/api_service.dart';

class PerformancePage extends StatefulWidget {
  const PerformancePage({Key? key}) : super(key: key);

  @override
  State<PerformancePage> createState() => _PerformancePageState();
}

class _PerformancePageState extends State<PerformancePage> {
  Map<String, dynamic>? _metrics;
  Map<String, dynamic>? _benchResult;
  bool _loading = true;
  bool _benchmarking = false;
  bool _autoRefresh = true;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _fetchMetrics();
    _timer = Timer.periodic(const Duration(seconds: 3), (_) {
      if (_autoRefresh && mounted) _fetchMetrics();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _fetchMetrics() async {
    final api = Provider.of<ApiService>(context, listen: false);
    final res = await api.getSystemPerformance();
    if (!mounted) return;
    setState(() {
      _metrics = res;
      _loading = false;
    });
  }

  Future<void> _runBenchmark() async {
    setState(() => _benchmarking = true);
    final api = Provider.of<ApiService>(context, listen: false);
    final res = await api.runQuickBenchmark(totalRequests: 50, concurrency: 10);
    if (!mounted) return;
    setState(() {
      _benchResult = res;
      _benchmarking = false;
    });
  }

  String _formatUptime(int seconds) {
    final h = seconds ~/ 3600;
    final m = (seconds % 3600) ~/ 60;
    final s = seconds % 60;
    return '${h}h ${m}m ${s}s';
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final borderColor = isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
    final subText = isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);

    final counts = (_metrics?['counts'] as Map?) ?? {};

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Hiệu năng & Giám sát Hệ thống',
                      style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'Theo dõi độ trễ API/MySQL, tài nguyên VPS và chạy kiểm thử tải trực tiếp',
                      style: TextStyle(fontSize: 13, color: Colors.grey),
                    ),
                  ],
                ),
              ),
              Row(
                children: [
                  Switch(
                    value: _autoRefresh,
                    onChanged: (v) => setState(() => _autoRefresh = v),
                    activeColor: AppConstants.primaryBlue,
                  ),
                  const Text('Tự động (3s)', style: TextStyle(fontSize: 13)),
                  const SizedBox(width: 12),
                  OutlinedButton.icon(
                    onPressed: _fetchMetrics,
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: const Text('Làm mới'),
                  ),
                  const SizedBox(width: 12),
                  ElevatedButton.icon(
                    onPressed: _benchmarking ? null : _runBenchmark,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppConstants.primaryBlue,
                      foregroundColor: Colors.white,
                    ),
                    icon: _benchmarking
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : const Icon(Icons.speed_rounded, size: 18),
                    label: Text(_benchmarking ? 'Đang đo...' : 'Chạy Benchmark (50 req)'),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 20),

          if (_loading)
            const Center(child: Padding(padding: EdgeInsets.all(40), child: CircularProgressIndicator()))
          else if (_metrics == null)
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(color: cardBg, borderRadius: BorderRadius.circular(12), border: Border.all(color: borderColor)),
              child: const Text('Không thể lấy dữ liệu giám sát từ VPS. Vui lòng kiểm tra kết nối VPN và quyền Admin.'),
            )
          else ...[
            // 4 KPI Cards
            Row(
              children: [
                _kpiCard('Độ trễ API / DB', '${_metrics!['api_rtt_ms'] ?? '-'} ms', 'DB: ${_metrics!['db_latency_ms']} ms', Icons.timer_rounded, AppConstants.primaryBlue, cardBg, borderColor, subText),
                const SizedBox(width: 16),
                _kpiCard('Thiết bị Online', '${counts['devices_online'] ?? 0} / ${counts['devices_total'] ?? 0}', 'Offline: ${counts['devices_offline'] ?? 0}', Icons.devices_rounded, AppConstants.statusOnline, cardBg, borderColor, subText),
                const SizedBox(width: 16),
                _kpiCard('Phiên đang kết nối', '${counts['active_sessions'] ?? 0}', 'Quyền đang hiệu lực: ${counts['active_permissions'] ?? 0}', Icons.screen_share_rounded, AppConstants.secondaryBlue, cardBg, borderColor, subText),
                const SizedBox(width: 16),
                _kpiCard('RAM & CPU Load', '${_metrics!['memory_percent'] ?? 0}%', 'Load 1m: ${_metrics!['cpu_load_1m']} (${_metrics!['cpu_cores']} cores)', Icons.memory_rounded, AppConstants.statusPending, cardBg, borderColor, subText),
              ],
            ),
            const SizedBox(height: 20),

            // Server Resource Details
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(color: cardBg, borderRadius: BorderRadius.circular(12), border: Border.all(color: borderColor)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Thông số Control Plane (VPS vynex_api + vynex_db)', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 32,
                    runSpacing: 12,
                    children: [
                      _infoChip('Uptime API', _formatUptime((_metrics!['uptime_seconds'] ?? 0) as int)),
                      _infoChip('RAM sử dụng', '${_metrics!['memory_used_mb']} / ${_metrics!['memory_total_mb']} MB'),
                      _infoChip('Tổng tài khoản', '${counts['users_total'] ?? 0}'),
                      _infoChip('Ticket chờ duyệt', '${counts['pending_tickets'] ?? 0}'),
                      _infoChip('Cập nhật lúc', '${_metrics!['timestamp'] ?? '-'}'.split('.').first.replaceAll('T', ' ')),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),

            // Capacity Estimation Card
            Builder(builder: (context) {
              final activeSess = (counts['active_sessions'] ?? 0) as int;
              final onlineDev = (counts['devices_online'] ?? 0) as int;
              const maxRelay1080p = 25;
              final benchRps = _benchResult != null ? (double.tryParse('${_benchResult!['rps']}') ?? 15.0) : 15.0;
              final estControlDevices = (benchRps * 5).round();
              final relayRatio = (activeSess / maxRelay1080p).clamp(0.0, 1.0);
              return Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(color: cardBg, borderRadius: BorderRadius.circular(12), border: Border.all(color: borderColor)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Ước tính Khả năng Chịu tải & Ngưỡng Phiên Tối đa', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 32,
                      runSpacing: 12,
                      children: [
                        _infoChip('Control Plane (API + DB)', '$onlineDev / ~$estControlDevices máy active (${benchRps.toStringAsFixed(1)} req/s)'),
                        _infoChip('Relay hbbr (1080p ~4 Mbps)', '$activeSess / ~25 phiên đồng thời (VPS 100 Mbps)'),
                        _infoChip('WireGuard Direct (10.13.0.x)', '~20–25 phiên 1080p (~40–50 phiên 720p)'),
                        _infoChip('P2P Internet thuần', 'Không giới hạn bởi băng thông VPS'),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: LinearProgressIndicator(
                              value: relayRatio,
                              minHeight: 8,
                              backgroundColor: borderColor,
                              valueColor: AlwaysStoppedAnimation<Color>(
                                relayRatio > 0.8 ? AppConstants.statusRejected : AppConstants.statusOnline,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Text(
                          'Tải Data Plane: $activeSess/$maxRelay1080p phiên (${(relayRatio * 100).toStringAsFixed(0)}%)',
                          style: TextStyle(fontSize: 12, color: subText, fontWeight: FontWeight.w500),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            }),
          ],

          if (_benchResult != null) ...[
            const SizedBox(height: 20),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(color: cardBg, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppConstants.primaryBlue)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Kết quả Benchmark API trực tiếp (50 requests, concurrency=10)', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 32,
                    runSpacing: 12,
                    children: [
                      _infoChip('Throughput', '${_benchResult!['rps']} req/s'),
                      _infoChip('Avg Latency', '${_benchResult!['avg_ms']} ms'),
                      _infoChip('P50 Latency', '${_benchResult!['p50_ms']} ms'),
                      _infoChip('P95 Latency', '${_benchResult!['p95_ms']} ms'),
                      _infoChip('Max Latency', '${_benchResult!['max_ms']} ms'),
                      _infoChip('Lỗi', '${_benchResult!['errors']} / ${_benchResult!['requests']}'),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _kpiCard(String title, String value, String sub, IconData icon, Color color, Color cardBg, Color borderColor, Color subText) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(color: cardBg, borderRadius: BorderRadius.circular(12), border: Border.all(color: borderColor)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, color: color, size: 22),
                const SizedBox(width: 8),
                Expanded(child: Text(title, style: TextStyle(fontSize: 13, color: subText, fontWeight: FontWeight.w500))),
              ],
            ),
            const SizedBox(height: 10),
            Text(value, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            Text(sub, style: TextStyle(fontSize: 12, color: subText)),
          ],
        ),
      ),
    );
  }

  Widget _infoChip(String label, String val) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 12, color: Colors.grey)),
        const SizedBox(height: 2),
        Text(val, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
      ],
    );
  }
}
