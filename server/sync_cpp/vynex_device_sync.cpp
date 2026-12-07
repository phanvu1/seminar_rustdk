#include <mysql/mysql.h>

#include <chrono>
#include <cmath>
#include <csignal>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <iostream>
#include <sstream>
#include <string>
#include <thread>
#include <vector>

namespace {

volatile std::sig_atomic_t g_running = 1;

void handle_signal(int) {
    g_running = 0;
}

std::string get_env_or(const char* name, const char* fallback) {
    const char* val = std::getenv(name);
    return (val && *val) ? std::string(val) : std::string(fallback);
}

bool starts_with(const std::string& s, const char* prefix) {
    return s.rfind(prefix, 0) == 0;
}

std::string trim(const std::string& s) {
    size_t start = s.find_first_not_of(" \t\r\n");
    if (start == std::string::npos) return "";
    size_t end = s.find_last_not_of(" \t\r\n");
    return s.substr(start, end - start + 1);
}

bool is_valid_ipv4_literal(const std::string& ip) {
    int dots = 0;
    for (char c : ip) {
        if (c == '.') {
            dots++;
        } else if (c < '0' || c > '9') {
            return false;
        }
    }
    return dots == 3 && !ip.empty();
}

unsigned long long get_host_net_bytes() {
    std::ifstream file("/proc/net/dev");
    if (!file.is_open()) return 0;

    std::string line;
    int line_no = 0;
    unsigned long long total = 0;

    while (std::getline(file, line)) {
        line_no++;
        if (line_no <= 2) continue;
        size_t colon = line.find(':');
        if (colon == std::string::npos) continue;

        std::string iface = trim(line.substr(0, colon));
        if (iface == "lo" || starts_with(iface, "veth") ||
            starts_with(iface, "br-") || starts_with(iface, "docker")) {
            continue;
        }

        std::istringstream iss(line.substr(colon + 1));
        std::vector<std::string> cols;
        std::string tok;
        while (iss >> tok) cols.push_back(tok);

        if (cols.size() >= 9) {
            try {
                total += std::stoull(cols[0]) + std::stoull(cols[8]);
            } catch (...) {
            }
        }
    }
    return total;
}

struct WireGuardStatus {
    std::vector<std::string> online_ips;
    bool has_peers = false;
    unsigned long long total_wg_bytes = 0;
};

WireGuardStatus get_wireguard_status() {
    WireGuardStatus res;
    FILE* pipe = popen("docker exec vynex-wireguard wg show wg0 dump 2>/dev/null", "r");
    if (!pipe) return res;

    char buf[4096];
    bool first_line = true;
    long long now_sec = std::chrono::duration_cast<std::chrono::seconds>(
                            std::chrono::system_clock::now().time_since_epoch())
                            .count();

    while (fgets(buf, sizeof(buf), pipe) != nullptr) {
        if (first_line) {
            first_line = false;
            continue;  // Skip interface header line
        }
        std::string line(buf);
        std::vector<std::string> parts;
        std::stringstream ss(line);
        std::string item;
        while (std::getline(ss, item, '\t')) {
            parts.push_back(trim(item));
        }

        if (parts.size() >= 5) {
            res.has_peers = true;
            std::string allowed_ips = parts[3];
            long long handshake = 0;
            try {
                handshake = std::stoll(parts[4]);
            } catch (...) {
                handshake = 0;
            }
            size_t slash = allowed_ips.find('/');
            std::string ip = (slash == std::string::npos) ? allowed_ips : allowed_ips.substr(0, slash);
            if (handshake > 0 && (now_sec - handshake) < 180 && is_valid_ipv4_literal(ip)) {
                res.online_ips.push_back(ip);
            }
        }
        if (parts.size() >= 7) {
            try {
                res.total_wg_bytes += std::stoull(parts[5]) + std::stoull(parts[6]);
            } catch (...) {
            }
        }
    }
    pclose(pipe);
    return res;
}

class MySqlSyncClient {
public:
    MySqlSyncClient(std::string host, unsigned int port, std::string user, std::string pass, std::string db)
        : host_(std::move(host)),
          port_(port),
          user_(std::move(user)),
          pass_(std::move(pass)),
          db_(std::move(db)) {}

    ~MySqlSyncClient() { disconnect(); }

    void sync(const WireGuardStatus& status, double wg_mbps, double host_mbps) {
        if (!ensure_connected()) return;

        if (!table_ready_) {
            const char* create_sql =
                "CREATE TABLE IF NOT EXISTS SystemMetrics ("
                "id INT PRIMARY KEY, wg_mbps DOUBLE DEFAULT 0, host_mbps DOUBLE DEFAULT 0, "
                "active_wg_peers INT DEFAULT 0, updated_at DATETIME);";
            if (mysql_query(conn_, create_sql) == 0) {
                table_ready_ = true;
            }
        }

        std::ostringstream batch;
        if (!status.online_ips.empty()) {
            std::ostringstream in_clause;
            for (size_t i = 0; i < status.online_ips.size(); ++i) {
                if (i > 0) in_clause << ", ";
                in_clause << "'" << status.online_ips[i] << "'";
            }
            batch << "UPDATE Devices SET status = 'online', last_online = NOW() "
                  << "WHERE ip_address IN (" << in_clause.str() << ") AND status != 'online'; ";
            batch << "UPDATE Devices SET status = 'offline' "
                  << "WHERE ip_address NOT IN (" << in_clause.str() << ") AND status != 'offline'; ";
        } else {
            batch << "UPDATE Devices SET status = 'offline' WHERE status != 'offline'; ";
        }

        batch << "UPDATE RemoteSessions rs "
              << "JOIN Devices d ON rs.target_device_id = d.device_id "
              << "SET rs.end_time = NOW(), rs.status = 'ended', "
              << "rs.duration_seconds = TIMESTAMPDIFF(SECOND, rs.start_time, NOW()) "
              << "WHERE rs.notes LIKE 'Auto-tracked%' AND rs.end_time IS NULL AND d.status = 'offline'; ";

        char metrics_buf[256];
        std::snprintf(
            metrics_buf,
            sizeof(metrics_buf),
            "REPLACE INTO SystemMetrics (id, wg_mbps, host_mbps, active_wg_peers, updated_at) "
            "VALUES (1, %.2f, %.2f, %zu, NOW());",
            wg_mbps,
            host_mbps,
            status.online_ips.size());
        batch << metrics_buf;

        std::string sql = batch.str();
        if (mysql_query(conn_, sql.c_str()) != 0) {
            std::cerr << "[MySQL] Query error: " << mysql_error(conn_) << "\n";
            disconnect();
            return;
        }
        // Drain multi-statement results
        while (mysql_next_result(conn_) == 0) {
            MYSQL_RES* r = mysql_store_result(conn_);
            if (r) mysql_free_result(r);
        }
    }

private:
    bool ensure_connected() {
        if (conn_ && mysql_ping(conn_) == 0) return true;
        disconnect();
        conn_ = mysql_init(nullptr);
        if (!conn_) return false;
        unsigned int timeout_sec = 4;
        mysql_options(conn_, MYSQL_OPT_CONNECT_TIMEOUT, &timeout_sec);
        if (!mysql_real_connect(conn_, host_.c_str(), user_.c_str(), pass_.c_str(),
                                db_.c_str(), port_, nullptr, CLIENT_MULTI_STATEMENTS)) {
            std::cerr << "[MySQL] Connect failed: " << mysql_error(conn_) << "\n";
            disconnect();
            return false;
        }
        return true;
    }

    void disconnect() {
        if (conn_) {
            mysql_close(conn_);
            conn_ = nullptr;
        }
    }

    std::string host_;
    unsigned int port_;
    std::string user_;
    std::string pass_;
    std::string db_;
    MYSQL* conn_ = nullptr;
    bool table_ready_ = false;
};

}  // namespace

int main() {
    std::signal(SIGINT, handle_signal);
    std::signal(SIGTERM, handle_signal);

    std::string host = get_env_or("MYSQL_HOST", "127.0.0.1");
    unsigned int port = static_cast<unsigned int>(std::atoi(get_env_or("MYSQL_PORT", "3306").c_str()));
    std::string user = get_env_or("MYSQL_USER", "root");
    std::string pass = get_env_or("MYSQL_PASSWORD", "vynex123");
    std::string db = get_env_or("MYSQL_DATABASE", "RemoteDesktopDB_v3");

    MySqlSyncClient client(host, port, user, pass, db);

    bool has_prev = false;
    unsigned long long prev_wg_bytes = 0;
    unsigned long long prev_host_bytes = 0;
    auto prev_ts = std::chrono::steady_clock::now();

    std::cout << "Vynex C++ WireGuard Device & Bandwidth Sync Daemon Started (3s batch sync)" << std::endl;

    while (g_running) {
        auto now_ts = std::chrono::steady_clock::now();
        WireGuardStatus wg = get_wireguard_status();
        unsigned long long host_bytes = get_host_net_bytes();

        double wg_mbps = 0.0;
        double host_mbps = 0.0;
        if (has_prev) {
            double dt = std::chrono::duration<double>(now_ts - prev_ts).count();
            if (dt > 0.2) {
                if (wg.total_wg_bytes >= prev_wg_bytes) {
                    wg_mbps = std::round((((wg.total_wg_bytes - prev_wg_bytes) * 8.0) / dt / 1000000.0) * 100.0) / 100.0;
                }
                if (host_bytes >= prev_host_bytes) {
                    host_mbps = std::round((((host_bytes - prev_host_bytes) * 8.0) / dt / 1000000.0) * 100.0) / 100.0;
                }
            }
        }

        prev_wg_bytes = wg.total_wg_bytes;
        prev_host_bytes = host_bytes;
        prev_ts = now_ts;
        has_prev = true;

        if (wg.has_peers) {
            client.sync(wg, wg_mbps, host_mbps);
        }

        for (int i = 0; i < 30 && g_running; ++i) {
            std::this_thread::sleep_for(std::chrono::milliseconds(100));
        }
    }

    return 0;
}
