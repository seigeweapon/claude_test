#!/bin/bash
#
# node_exporter 自动部署脚本
# 用途: 在目标机器上安装并启动 node_exporter
#

set -e

# 配置
NODE_EXPORTER_VERSION="1.8.2"
DOWNLOAD_URL="https://github.com/prometheus/node_exporter/releases/download/v${NODE_EXPORTER_VERSION}/node_exporter-${NODE_EXPORTER_VERSION}.linux-amd64.tar.gz"
INSTALL_DIR="/usr/local/bin"
SERVICE_FILE="/etc/systemd/system/node_exporter.service"
PORT=9100

echo "=== 开始安装 node_exporter v${NODE_EXPORTER_VERSION} ==="

# 1. 检查是否已安装
if [ -f "${INSTALL_DIR}/node_exporter" ]; then
    echo "node_exporter 已存在，跳过安装"
else
    # 2. 下载
    echo "下载 node_exporter..."
    tmp_dir=$(mktemp -d)
    wget -q "${DOWNLOAD_URL}" -O "${tmp_dir}/node_exporter.tar.gz"
    tar -xzf "${tmp_dir}/node_exporter.tar.gz" -C "${tmp_dir}"

    # 3. 安装
    echo "安装到 ${INSTALL_DIR}..."
    sudo cp "${tmp_dir}/node_exporter-${NODE_EXPORTER_VERSION}.linux-amd64/node_exporter" "${INSTALL_DIR}/"
    sudo chmod +x "${INSTALL_DIR}/node_exporter"

    rm -rf "${tmp_dir}"
fi

# 4. 创建 systemd 服务
echo "配置 systemd 服务..."
sudo tee "${SERVICE_FILE}" > /dev/null << EOF
[Unit]
Description=Node Exporter
After=network-online.target

[Service]
User=nobody
ExecStart=${INSTALL_DIR}/node_exporter --web.listen-address=:${PORT}
Restart=always

[Install]
WantedBy=multi-user.target
EOF

# 5. 启动服务
echo "启动 node_exporter 服务..."
sudo systemctl daemon-reload
sudo systemctl enable node_exporter
sudo systemctl restart node_exporter

# 6. 检查状态
if systemctl is-active --quiet node_exporter; then
    echo "=== node_exporter 安装成功，监听端口 ${PORT} ==="
    curl -s http://localhost:${PORT}/metrics | head -5
else
    echo "=== node_exporter 启动失败 ==="
    exit 1
fi
