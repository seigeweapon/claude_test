#!/bin/bash
#
# 监控中心安装脚本
# 用途: 安装 Prometheus 和 Grafana
#

set -e

# 配置
PROMETHEUS_VERSION="3.1.0"
GRAFANA_VERSION="11.3.0"
INSTALL_DIR="/usr/local/bin"
CONFIG_DIR="/etc/prometheus"
DATA_DIR="/var/lib/prometheus"
GRAFANA_DATA_DIR="/var/lib/grafana"
GRAFANA_PLUGINS_DIR="/var/lib/grafana/plugins"
GRAFANA_LOGS_DIR="/var/log/grafana"

# 颜色输出
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

log_info() {
    echo -e "${GREEN}=== $1 ===${NC}"
}

log_warn() {
    echo -e "${YELLOW}=== $1 ===${NC}"
}

# 检查是否为root
check_root() {
    if [[ $EUID -ne 0 ]]; then
        echo "错误: 此脚本需要 root 权限运行"
        echo "请使用: sudo $0"
        exit 1
    fi
}

# 创建用户
create_user() {
    if ! id prometheus &>/dev/null; then
        log_info "创建 prometheus 用户"
        useradd --no-create-home --shell /bin/false prometheus
    fi

    if ! id grafana &>/dev/null; then
        log_info "创建 grafana 用户"
        useradd --no-create-home --shell /bin/false grafana
    fi
}

# 安装 Prometheus
install_prometheus() {
    log_info "安装 Prometheus v${PROMETHEUS_VERSION}"

    # 检查是否已安装
    if [ -f "${INSTALL_DIR}/prometheus" ]; then
        local installed_ver=$(${INSTALL_DIR}/prometheus --version 2>&1 | head -1 | grep -oP 'version \K[0-9.]+')
        log_warn "Prometheus 已安装 (版本: ${installed_ver})"
        read -p "是否重新安装? (y/N): " reinstall
        if [[ ! "${reinstall}" =~ ^[Yy]$ ]]; then
            return
        fi
    fi

    # 下载
    tmp_dir=$(mktemp -d)
    log_info "下载 Prometheus..."
    wget -q "https://github.com/prometheus/prometheus/releases/download/v${PROMETHEUS_VERSION}/prometheus-${PROMETHEUS_VERSION}.linux-amd64.tar.gz" -O "${tmp_dir}/prometheus.tar.gz"
    tar -xzf "${tmp_dir}/prometheus.tar.gz" -C "${tmp_dir}"

    # 创建目录
    mkdir -p "${CONFIG_DIR}" "${DATA_DIR}"

    # 安装二进制文件
    log_info "安装二进制文件..."
    cp "${tmp_dir}/prometheus-${PROMETHEUS_VERSION}.linux-amd64/prometheus" "${INSTALL_DIR}/"
    cp "${tmp_dir}/prometheus-${PROMETHEUS_VERSION}.linux-amd64/promtool" "${INSTALL_DIR}/"
    chmod +x "${INSTALL_DIR}/prometheus" "${INSTALL_DIR}/promtool"

    # 复制配置文件从当前项目
    if [ -f "$(dirname "$0")/../config/prometheus.yml" ]; then
        log_info "复制项目配置文件..."
        cp "$(dirname "$0")/../config/prometheus.yml" "${CONFIG_DIR}/prometheus.yml"
    else
        log_warn "未找到项目配置文件，使用默认配置"
        cp "${tmp_dir}/prometheus-${PROMETHEUS_VERSION}.linux-amd64/prometheus.yml" "${CONFIG_DIR}/prometheus.yml"
    fi

    # 复制 console 模板
    cp -r "${tmp_dir}/prometheus-${PROMETHEUS_VERSION}.linux-amd64/consoles" "${CONFIG_DIR}/"
    cp -r "${tmp_dir}/prometheus-${PROMETHEUS_VERSION}.linux-amd64/console_libraries" "${CONFIG_DIR}/"

    # 设置权限
    chown -R prometheus:prometheus "${CONFIG_DIR}" "${DATA_DIR}"

    rm -rf "${tmp_dir}"

    # 创建 systemd 服务
    log_info "创建 systemd 服务..."
    cat > /etc/systemd/system/prometheus.service << 'EOF'
[Unit]
Description=Prometheus Time Series Collection and Processing Service
Wants=network-online.target
After=network-online.target

[Service]
User=prometheus
Group=prometheus
Type=simple
ExecStart=/usr/local/bin/prometheus \
  --config.file=/etc/prometheus/prometheus.yml \
  --storage.tsdb.path=/var/lib/prometheus \
  --storage.tsdb.retention.time=6h \
  --storage.tsdb.retention.size=10GB \
  --web.console.templates=/etc/prometheus/consoles \
  --web.console.libraries=/etc/prometheus/console_libraries \
  --web.listen-address=:9090

Restart=always

[Install]
WantedBy=multi-user.target
EOF

    systemctl daemon-reload
    systemctl enable prometheus
    systemctl restart prometheus

    log_info "Prometheus 安装完成，监听端口 9090"
}

# 安装 Grafana
install_grafana() {
    log_info "安装 Grafana v${GRAFANA_VERSION}"

    # 检查是否已安装
    if [ -f "${INSTALL_DIR}/grafana-server" ]; then
        local installed_ver=$("${INSTALL_DIR}/grafana-server" -v 2>&1 | grep -oP 'version \K[0-9.]+')
        log_warn "Grafana 已安装 (版本: ${installed_ver})"
        read -p "是否重新安装? (y/N): " reinstall
        if [[ ! "${reinstall}" =~ ^[Yy]$ ]]; then
            return
        fi
    fi

    # 下载
    tmp_dir=$(mktemp -d)
    log_info "下载 Grafana..."
    wget -q "https://dl.grafana.com/oss/release/grafana-${GRAFANA_VERSION}.linux-amd64.tar.gz" -O "${tmp_dir}/grafana.tar.gz"
    tar -xzf "${tmp_dir}/grafana.tar.gz" -C "${tmp_dir}"

    # 创建目录
    mkdir -p "${GRAFANA_DATA_DIR}" "${GRAFANA_PLUGINS_DIR}" "${GRAFANA_LOGS_DIR}"

    # 安装
    log_info "安装二进制文件..."
    cp "${tmp_dir}/grafana-${GRAFANA_VERSION}.linux-amd64/bin/grafana-server" "${INSTALL_DIR}/"
    cp "${tmp_dir}/grafana-${GRAFANA_VERSION}.linux-amd64/bin/grafana-cli" "${INSTALL_DIR}/"
    chmod +x "${INSTALL_DIR}/grafana-server" "${INSTALL_DIR}/grafana-cli"

    # 复制配置文件（使用默认，大部分通过UI配置）
    if [ ! -f "/etc/grafana/grafana.ini" ]; then
        mkdir -p /etc/grafana
        cp "${tmp_dir}/grafana-${GRAFANA_VERSION}.linux-amd64/conf/grafana.ini" /etc/grafana/grafana.ini
    fi

    # 设置权限
    chown -R grafana:grafana "${GRAFANA_DATA_DIR}" "${GRAFANA_PLUGINS_DIR}" "${GRAFANA_LOGS_DIR}"

    rm -rf "${tmp_dir}"

    # 创建 systemd 服务
    log_info "创建 systemd 服务..."
    cat > /etc/systemd/system/grafana.service << 'EOF'
[Unit]
Description=Grafana
After=network-online.target

[Service]
User=grafana
Group=grafana
Type=simple
ExecStart=/usr/local/bin/grafana-server \
  --config=/etc/grafana/grafana.ini \
  --homepath=/usr/local/share/grafana \
  --data=${GRAFANA_DATA_DIR} \
  --logs=${GRAFANA_LOGS_DIR} \
  --plugins=${GRAFANA_PLUGINS_DIR}

Restart=always

[Install]
WantedBy=multi-user.target
EOF

    systemctl daemon-reload
    systemctl enable grafana
    systemctl restart grafana

    log_info "Grafana 安装完成，监听端口 3000"
}

# 导入 Dashboard
import_dashboard() {
    log_info "导入 Grafana Dashboard"

    local dashboard_file="$(dirname "$0")/../dashboards/llm_monitor.json"
    if [ ! -f "${dashboard_file}" ]; then
        log_warn "未找到 Dashboard 文件: ${dashboard_file}"
        return
    fi

    # 等待 Grafana 启动
    sleep 5

    # 使用 API 导入 (需要 Grafana 默认账号 admin/admin)
    log_info "使用 Grafana API 导入 Dashboard..."
    log_warn "请手动导入 Dashboard，或使用以下命令:"
    echo "  curl -X POST http://localhost:3000/api/dashboards/db \\"
    echo "    -H 'Content-Type: application/json' \\"
    echo "    -u admin:admin \\"
    echo "    -d @${dashboard_file}"
}

# 配置防火墙
configure_firewall() {
    log_info "配置防火墙规则"

    if command -v firewall-cmd &> /dev/null; then
        firewall-cmd --permanent --add-port=9090/tcp || true
        firewall-cmd --permanent --add-port=3000/tcp || true
        firewall-cmd --reload || true
    elif command -v ufw &> /dev/null; then
        ufw allow 9090/tcp || true
        ufw allow 3000/tcp || true
    else
        log_warn "未检测到防火墙，请手动开放端口 9090 和 3000"
    fi
}

# 主函数
main() {
    check_root

    log_info "开始安装监控中心组件"

    create_user
    install_prometheus
    install_grafana
    configure_firewall
    import_dashboard

    log_info "监控中心安装完成"
    echo
    echo "访问地址:"
    echo "  Prometheus: http://localhost:9090"
    echo "  Grafana:     http://localhost:3000 (admin/admin)"
    echo
}

main "$@"
