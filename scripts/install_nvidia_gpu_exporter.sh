#!/bin/bash
#
# nvidia_gpu_exporter 自动部署脚本
# 用途: 安装基于 nvidia-smi 的 GPU exporter (适用于 RTX/GTX 等消费级显卡)
#

set -e

# 配置
EXPORTER_DIR="/usr/local/bin"
SERVICE_FILE="/etc/systemd/system/nvidia_gpu_exporter.service"
PORT=9400

echo "=== 开始安装 nvidia_gpu_exporter ==="

# 1. 检查 GPU 是否可用
if ! command -v nvidia-smi &> /dev/null; then
    echo "错误: 未检测到 NVIDIA GPU 或 nvidia-smi 命令"
    exit 1
fi

echo "检测到 NVIDIA GPU:"
nvidia-smi --query-gpu=name --format=csv,noheader

# 2. 创建 exporter 脚本
echo "创建 exporter 脚本..."
sudo tee "${EXPORTER_DIR}/nvidia_gpu_exporter.py" > /dev/null << 'EOF'
#!/usr/bin/env python3
"""
NVIDIA GPU Exporter for Prometheus
基于 nvidia-smi 实现的 GPU 指标导出器
适用于 RTX/GTX 等消费级显卡
"""

import subprocess
import time
import signal
import sys
from http.server import HTTPServer, BaseHTTPRequestHandler

# 缓存 metrics，避免频繁调用 nvidia-smi
METRICS_CACHE = None
CACHE_TIME = 0
CACHE_INTERVAL = 5  # 缓存5秒

def get_gpu_metrics():
    """从 nvidia-smi 获取 GPU 指标"""
    global METRICS_CACHE, CACHE_TIME, CACHE_INTERVAL

    current_time = time.time()
    if METRICS_CACHE and (current_time - CACHE_TIME) < CACHE_INTERVAL:
        return METRICS_CACHE

    try:
        # 获取 GPU 基本信息
        result = subprocess.run([
            'nvidia-smi',
            '--query-gpu=index,name,utilization.gpu,utilization.memory,memory.used,memory.total,temperature.gpu,encoder.stats.sessionCount,decoder.stats.sessionCount,power.draw',
            '--format=csv,noheader,nounits'
        ], capture_output=True, text=True, check=True)

        lines = result.stdout.strip().split('\n')
        metrics = []

        for line in lines:
            if not line.strip():
                continue
            parts = [p.strip() for p in line.split(',')]
            if len(parts) >= 9:
                gpu_id = parts[0]
                name = parts[1]
                util_gpu = parts[2]
                util_memory = parts[3]
                mem_used = parts[4]
                mem_total = parts[5]
                temp = parts[6]
                enc_sessions = parts[7]
                dec_sessions = parts[8]
                power = parts[9] if len(parts) > 9 else '0'

                # 添加指标
                metrics.extend([
                    f'nvidia_gpu_utilization{{gpu="{gpu_id}",name="{name}"}} {util_gpu}',
                    f'nvidia_memory_utilization{{gpu="{gpu_id}",name="{name}"}} {util_memory}',
                    f'nvidia_memory_used_bytes{{gpu="{gpu_id}",name="{name}"}} {int(mem_used) * 1024 * 1024}',
                    f'nvidia_memory_total_bytes{{gpu="{gpu_id}",name="{name}"}} {int(mem_total) * 1024 * 1024}',
                    f'nvidia_temperature_celsius{{gpu="{gpu_id}",name="{name}"}} {temp}',
                    f'nvidia_encoder_sessions{{gpu="{gpu_id}",name="{name}"}} {enc_sessions}',
                    f'nvidia_decoder_sessions{{gpu="{gpu_id}",name="{name}"}} {dec_sessions}',
                    f'nvidia_power_draw_watts{{gpu="{gpu_id}",name="{name}"}} {power}',
                ])

        METRICS_CACHE = metrics
        CACHE_TIME = current_time
        return metrics
    except Exception as e:
        return []

def generate_response():
    """生成 Prometheus 格式响应"""
    metrics = get_gpu_metrics()
    output = []
    output.append(f'# HELP nvidia_gpu_utilization GPU utilization percentage')
    output.append(f'# TYPE nvidia_gpu_utilization gauge')
    output.append(f'# HELP nvidia_memory_utilization Memory utilization percentage')
    output.append(f'# TYPE nvidia_memory_utilization gauge')
    output.append(f'# HELP nvidia_memory_used_bytes Memory used in bytes')
    output.append(f'# TYPE nvidia_memory_used_bytes gauge')
    output.append(f'# HELP nvidia_memory_total_bytes Memory total in bytes')
    output.append(f'# TYPE nvidia_memory_total_bytes gauge')
    output.append(f'# HELP nvidia_temperature_celsius GPU temperature in Celsius')
    output.append(f'# TYPE nvidia_temperature_celsius gauge')
    output.append(f'# HELP nvidia_encoder_sessions Number of active encoder sessions')
    output.append(f'# TYPE nvidia_encoder_sessions gauge')
    output.append(f'# HELP nvidia_decoder_sessions Number of active decoder sessions')
    output.append(f'# TYPE nvidia_decoder_sessions gauge')
    output.append(f'# HELP nvidia_power_draw_watts Power draw in watts')
    output.append(f'# TYPE nvidia_power_draw_watts gauge')
    output.extend(metrics)
    return '\n'.join(output) + '\n'

class MetricsHandler(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path == '/metrics':
            self.send_response(200)
            self.send_header('Content-Type', 'text/plain; version=0.0.4')
            self.end_headers()
            self.wfile.write(generate_response().encode())
        elif self.path == '/health':
            self.send_response(200)
            self.send_header('Content-Type', 'text/plain')
            self.end_headers()
            self.wfile.write(b'OK')
        else:
            self.send_response(404)
            self.end_headers()

    def log_message(self, format, *args):
        pass  # 禁用日志

def run_server(port):
    server = HTTPServer(('0.0.0.0', port), MetricsHandler)
    print(f"nvidia_gpu_exporter listening on port {port}")
    server.serve_forever()

def signal_handler(sig, frame):
    sys.exit(0)

if __name__ == '__main__':
    signal.signal(signal.SIGINT, signal_handler)
    signal.signal(signal.SIGTERM, signal_handler)
    run_server(int(sys.argv[1]) if len(sys.argv) > 1 else 9400)
EOF

    sudo chmod +x "${EXPORTER_DIR}/nvidia_gpu_exporter.py"

    # 检查 python3
    if ! command -v python3 &> /dev/null; then
        echo "错误: 未找到 python3，请先安装"
        exit 1
    fi

# 3. 创建 systemd 服务
echo "配置 systemd 服务..."
sudo tee "${SERVICE_FILE}" > /dev/null << EOF
[Unit]
Description=NVIDIA GPU Exporter
After=network-online.target

[Service]
User=nobody
ExecStart=/usr/bin/python3 ${EXPORTER_DIR}/nvidia_gpu_exporter.py ${PORT}
Restart=always

[Install]
WantedBy=multi-user.target
EOF

# 4. 启动服务
echo "启动 nvidia_gpu_exporter 服务..."
sudo systemctl daemon-reload
sudo systemctl enable nvidia_gpu_exporter
sudo systemctl restart nvidia_gpu_exporter

# 5. 检查状态
sleep 3
if systemctl is-active --quiet nvidia_gpu_exporter; then
    echo "=== nvidia_gpu_exporter 安装成功，监听端口 ${PORT} ==="
    curl -s http://localhost:${PORT}/metrics | head -20
else
    echo "=== nvidia_gpu_exporter 启动失败 ==="
    sudo journalctl -u nvidia_gpu_exporter -n 20 --no-pager
    exit 1
fi
