# LLM 分布式推理资源监控系统

基于 Prometheus + Grafana 的多机器资源监控系统，专为 LLM 分布式推理场景设计。

## 功能特点

- **机间网络流量监控**: 显示节点间的 TX/RX 流量和方向
- **机内卡间通信监控**: NVLink (A100/H100) 和 PCIe 流量，含方向标识
- **GPU 资源监控**: GPU 利用率、显存使用率
- **系统资源监控**: CPU、内存使用率
- **实时更新**: 10 秒刷新间隔
- **简洁易用**: 一键部署脚本

## 目录结构

```
lan-monitoring/
├── config/
│   ├── prometheus.yml          # Prometheus 配置
│   ├── targets/
│   │   ├── node_targets.yml    # node_exporter 目标列表
│   │   └── dcgm_targets.yml    # dcgm-exporter 目标列表
│   └── hosts.ini               # 被监控机器列表
├── dashboards/
│   └── llm_monitor.json        # Grafana Dashboard JSON
├── scripts/
│   ├── install_node_exporter.sh   # node_exporter 安装脚本
│   ├── install_dcgm_exporter.sh   # dcgm-exporter 安装脚本
│   ├── install_monitor.sh          # 监控中心安装脚本
│   └── deploy_all.sh               # 批量部署脚本
└── README.md
```

## 快速开始

### 1. 部署监控中心

在监控中心机器上运行:

```bash
sudo scripts/install_monitor.sh
```

安装完成后访问:
- Prometheus: http://localhost:9090
- Grafana: http://localhost:3000 (admin/admin)

### 2. 配置被监控主机

编辑 `config/hosts.ini`:

```ini
[node_exporter]
gpu-server-01
gpu-server-02
192.168.1.10

[dcgm_exporter]
gpu-server-01
gpu-server-02
```

### 3. 批量部署 Exporters

```bash
# 部署到所有主机
scripts/deploy_all.sh

# 或指定单台主机
scripts/deploy_all.sh -H gpu-server-01

# 仅部署 node_exporter
scripts/deploy_all.sh --node-only

# 使用非 root 用户
SSH_USER=myuser scripts/deploy_all.sh
```

### 4. 导入 Grafana Dashboard

访问 Grafana (http://localhost:3000):

1. 登录 (admin/admin)
2. 添加 Prometheus 数据源: URL = `http://localhost:9090`
3. 导入 Dashboard: 使用 `dashboards/llm_monitor.json`

或使用 API 导入:

```bash
curl -X POST http://localhost:3000/api/dashboards/db \
  -H 'Content-Type: application/json' \
  -u admin:admin \
  -d @dashboards/llm_monitor.json
```

## 关键指标

| 类别 | 指标 | 说明 |
|------|------|------|
| 机间网络 | `node_network_transmit_bytes_total` | 出站流量 (TX) |
| | `node_network_receive_bytes_total` | 入站流量 (RX) |
| NVLink | `DCGM_FI_DEV_NVLINK_TX_BYTES` | NVLink 发送 (TX) |
| | `DCGM_FI_DEV_NVLINK_RX_BYTES` | NVLink 接收 (RX) |
| PCIe | `DCGM_FI_DEV_PCIE_TX_BYTES` | PCIe 发送 (TX) |
| | `DCGM_FI_DEV_PCIE_RX_BYTES` | PCIe 接收 (RX) |
| | `DCGM_FI_DEV_PCIE_REPLAY_COUNTER` | PCIe 重传次数 |
| GPU | `DCGM_FI_DEV_GPU_UTIL` | GPU 利用率 |
| | `DCGM_FI_DEV_FB_USED` / `DCGM_FI_DEV_FB_TOTAL` | 显存使用 |
| 系统 | `node_cpu_seconds_total` | CPU 使用率 |
| | `node_memory_*_bytes` | 内存使用率 |

## 端口说明

| 端口 | 服务 |
|------|------|
| 9090 | Prometheus |
| 3000 | Grafana |
| 9100 | node_exporter |
| 9400 | dcgm-exporter |

## 技术栈

- **Prometheus 3.1.0**: 时序数据库和指标采集
- **Grafana 11.3.0**: 可视化 Dashboard
- **node_exporter 1.8.2**: 系统指标采集
- **dcgm-exporter**: NVIDIA GPU/PCIe/NVLink 指标采集

## 注意事项

1. **GPU 要求**: 需要 NVIDIA GPU 和 nvidia-smi 命令可用
2. **NVLink 指标**: 仅在支持 NVLink 的 GPU (A100/H100) 上可用
3. **数据保留**: Prometheus 默认保留 6 小时数据，最多 10GB
4. **防火墙**: 确保防火墙开放相应端口

## 故障排查

### node_exporter 无法启动
```bash
sudo journalctl -u node_exporter -n 50
```

### dcgm-exporter 无法启动
```bash
sudo journalctl -u dcgm-exporter -n 50
nvidia-smi  # 检查 GPU 是否可用
```

### Prometheus 抓取失败
1. 检查目标地址是否正确: `config/targets/*.yml`
2. 检查防火墙是否开放端口
3. 在 Prometheus UI 查看 targets 状态: http://localhost:9090/targets

### Grafana 数据无法显示
1. 检查 Prometheus 数据源是否配置正确
2. 检查 Dashboard 中的 instance 变量是否有值
3. 打开浏览器控制台查看错误信息
