#!/bin/bash
#
# dcgm-exporter 自动部署脚本
# 用途: 安装 NVIDIA DCG 并启动 dcgm-exporter
#

set -e

# 配置
SERVICE_FILE="/etc/systemd/system/dcgm-exporter.service"
PORT=9400

echo "=== 开始安装 dcgm-exporter ==="

# 1. 检查 GPU 是否可用
if ! command -v nvidia-smi &> /dev/null; then
    echo "错误: 未检测到 NVIDIA GPU 或 nvidia-smi 命令"
    exit 1
fi

echo "检测到 NVIDIA GPU:"
nvidia-smi --query-gpu=name --format=csv,noheader

# 2. 安装 DCGM
echo "检查并安装 DCGM..."
if ! command -v dcgmi &> /dev/null; then
    echo "安装 dcgm..."
    sudo apt-get update
    sudo apt-get install -y datacenter-gpu-manager
else
    echo "DCGM 已安装"
fi

# 3. 检查/安装 dcgm-exporter
if command -v dcgm-exporter &> /dev/null; then
    echo "dcgm-exporter 已存在，跳过安装"
else
    echo "安装 dcgm-exporter..."
    sudo apt-get install -y dcgm-exporter
fi

# 4. 确保 counters 配置存在
mkdir -p /etc/dcgm-exporter
if [ ! -f "/etc/dcgm-exporter/default-counters.csv" ]; then
    sudo tee /etc/dcgm-exporter/default-counters.csv > /dev/null << EOF
# 使用默认配置，包含 GPU、显存、PCIe、NVLink 等指标
EOF
fi

# 5. 创建 systemd 服务
echo "配置 systemd 服务..."
sudo tee "${SERVICE_FILE}" > /dev/null << EOF
[Unit]
Description=DCGM Exporter
After=network-online.target nvidia-persistenced.service

[Service]
User=root
ExecStart=/usr/bin/dcgm-exporter -f /etc/dcgm-exporter/default-counters.csv --address=:${PORT}
Restart=always

[Install]
WantedBy=multi-user.target
EOF

# 6. 启动服务
echo "启动 dcgm-exporter 服务..."
sudo systemctl daemon-reload
sudo systemctl enable dcgm-exporter
sudo systemctl restart dcgm-exporter

# 7. 检查状态
sleep 3
if systemctl is-active --quiet dcgm-exporter; then
    echo "=== dcgm-exporter 安装成功，监听端口 ${PORT} ==="
    curl -s http://localhost:${PORT}/metrics | grep DCGM | head -5
else
    echo "=== dcgm-exporter 启动失败 ==="
    sudo journalctl -u dcgm-exporter -n 20 --no-pager
    exit 1
fi
