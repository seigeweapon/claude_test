# LLM分布式推理资源监控系统 - 实施计划

## 项目概述

在局域网内实现一个统一的多机器资源监控系统，专门用于监控LLM多机多卡分布式推理场景，通过Web界面实时展示各机器的GPU、显存、机间网络、机内卡间通信等资源使用情况，支持趋势图表展示。

**需求确认**
- 操作系统：Linux
- 数据存储：仅实时监控（短期保留即可）
- 技术栈：Prometheus生态
- 规模：10-50台机器
- GPU类型：NVIDIA
- 重点监控：机间网络流量、机内卡间PCIe/NVLink流量
- 流量方向：需要显示TX/RX方向
- 部署方式：直接二进制安装
- Dashboard风格：简洁实用

---

## 系统架构

```
┌─────────────┐      ┌─────────────┐      ┌─────────────┐      ┌─────────────┐
│  Machine 1  │      │  Machine 2  │ ...  │  Machine N  │      │  Monitor M  │
│  (4x GPU)   │      │  (4x GPU)   │      │  (4x GPU)   │      │             │
│             │      │             │      │             │      │             │
│ node_exporter       │ node_exporter      │ node_exporter      │ node_exporter
│ dcgm-exporter       │ dcgm-exporter      │ dcgm-exporter      │ dcgm-exporter
│  (机间网络)  │      │  (机间网络)  │      │  (机间网络)  │
│  (卡间P2P)   │      │  (卡间P2P)   │      │  (卡间P2P)   │
└──────┬──────┘      └──────┬──────┘      └──────┬──────┘      └──────┬──────┘
       │                    │                    │                    │
       └────────────────────┼────────────────────┼────────────────────┘
                            │                    │
                    ┌───────▼────────────────────▼───────┐
                    │           Prometheus Server           │
                    │         (端口: 9090)                 │
                    │   - 定期拉取各exporter指标           │
                    │   - 短期数据保留策略                │
                    └─────────────────┬───────────────────┘
                                      │
                                      │ (HTTP API)
                    ┌─────────────────▼───────────────────┐
                    │            Grafana                   │
                    │         (端口: 3000)                │
                    │   - 实时图表渲染                     │
                    └─────────────────────────────────────┘
```

---

## 技术选型

| 组件 | 选型 | 端口 | 说明 |
|------|------|------|------|
| 系统指标 | node_exporter | 9100 | CPU、内存、机间网络 |
| GPU/通信指标 | dcgm-exporter | 9400 | GPU、显存、PCIe、NVLink |
| 时序数据库 | Prometheus | 9090 | 短期数据保留 |
| 可视化 | Grafana | 3000 | 实时Dashboard |

---

## 重点监控指标（LLM分布式推理专用）

### 机间通信
| 指标 | 说明 | 方向 |
|------|------|------|
| `node_network_receive_bytes_total` | 网络入站流量 | RX（进） |
| `node_network_transmit_bytes_total` | 网络出站流量 | TX（出） |
| `node_network_receive_packets_total` | 入包数 | RX |
| `node_network_transmit_packets_total` | 出包数 | TX |

### 机内卡间通信
| 指标 | 说明 | 方向 |
|------|------|------|
| `DCGM_FI_DEV_NVLINK_RX_BYTES` | NVLink接收流量（卡间P2P，A100/H100） | RX |
| `DCGM_FI_DEV_NVLINK_TX_BYTES` | NVLink发送流量 | TX |
| `DCGM_FI_DEV_PCIE_RX_BYTES` | PCIe接收流量（GPU←CPU/其他） | RX |
| `DCGM_FI_DEV_PCIE_TX_BYTES` | PCIe发送流量（GPU→CPU/其他） | TX |
| `DCGM_FI_DEV_PCIE_REPLAY_COUNTER` | PCIe重传次数（通信质量） | - |

### GPU资源
| 指标 | 说明 |
|------|------|
| `DCGM_FI_DEV_GPU_UTIL` | GPU利用率 |
| `DCGM_FI_DEV_FB_USED` | 显存使用量 |
| `DCGM_FI_DEV_FB_TOTAL` | 显存总量 |
| `DCGM_FI_DEV_SM_CLOCK` | SM时钟频率 |
| `DCGM_FI_DEV_MEM_CLOCK` | 显存时钟频率 |

---

## 实施步骤

### Phase 1: 项目结构初始化

```
lan-monitoring/
├── config/
│   ├── prometheus.yml          # Prometheus配置
│   ├── targets/
│   │   ├── node_targets.yml    # node_exporter目标列表
│   │   └── dcgm_targets.yml    # dcgm-exporter目标列表
│   └── hosts.ini               # 被监控机器列表
├── dashboards/
│   └── llm_monitor.json        # Grafana Dashboard JSON
├── scripts/
│   ├── install_node_exporter.sh
│   ├── install_dcgm_exporter.sh
│   └── deploy_all.sh           # 一键部署所有exporter
├── README.md
```

### Phase 2: 被监控机器部署 Exporters

#### 2.1 部署 node_exporter
- 下载: node_exporter-1.8.2.linux-amd64.tar.gz
- 安装到: /usr/local/bin/node_exporter
- 创建systemd服务: /etc/systemd/system/node_exporter.service
- 开放9100端口

#### 2.2 部署 dcgm-exporter
- 安装NVIDIA DCGM: `apt install nvidia-dcgm`
- 启动: `dcgm-exporter -f /etc/dcgm-exporter/default-counters.csv --address=127.0.0.1:9400`
- 创建systemd服务
- 开放9400端口

#### 2.3 批量部署脚本
- 使用SSH + hosts.ini批量部署
- 支持非交互式安装

### Phase 3: 配置 Prometheus

#### 3.1 基础配置 (config/prometheus.yml)
```yaml
global:
  scrape_interval: 10s  # 更快刷新，10秒

scrape_configs:
  - job: 'node'
    file_sd_configs:
      - files: ['/etc/prometheus/targets/node_targets.yml']
    relabel_configs:
      - source_labels: [__address__]
        target_label: instance

  - job_name: 'dcgm'
    file_sd_configs:
      - files: ['/etc/prometheus/targets/dcgm_targets.yml']
```

#### 3.2 数据保留策略
```bash
--storage.tsdb.retention.time=6h
--storage.tsdb.retention.size=10GB
```

### Phase 4: 配置 Grafana

#### 4.1 添加数据源
- URL: `http://localhost:9090`

#### 4.2 LLM监控Dashboard设计

**顶栏变量**
- 机器选择器: `$instance`
- GPU选择器: `$gpu` (使用`label_values(DCGM_FI_DEV_GPU_UTIL, GPU)`)

**面板布局（重点突出通信）**

| 区域 | 面板 | 指标 |
|------|------|------|
| **资源概览** | GPU使用率 | `DCGM_FI_DEV_GPU_UTIL{instance="$instance",GPU="$gpu"}` |
| | 显存使用率 | `100 * (DCGM_FI_DEV_FB_USED{instance="$instance",GPU="$gpu"} / DCGM_FI_DEV_FB_TOTAL{instance="$instance",GPU="$gpu"})` |
| **机间网络** | 网络TX/RX | `rate(node_network_transmit_bytes_total{instance="$instance"}[2m])` + `rate(node_network_receive_bytes_total{instance="$instance"}[2m])` |
| | 网络包速率 | 入/出包速率 |
| **卡间通信** | NVLink TX/RX | `rate(DCGM_FI_DEV_NVLINK_TX_BYTES{instance="$instance",GPU="$gpu"}[2m])` + `rate(DCGM_FI_DEV_NVLINK_RX_BYTES{instance="$instance",GPU="$gpu"}[2m])` |
| | PCIe TX/RX | `rate(DCGM_FI_DEV_PCIE_TX_BYTES{instance="$instance",GPU="$gpu"}[2m])` + `rate(DCGM_FI_DEV_PCIE_RX_BYTES{instance="$instance",GPU="$gpu"}[2m])` |
| | PCIe重传 | `rate(DCGM_FI_DEV_PCIE_REPLAY_COUNTER{instance="$instance",GPU="$gpu"}[2m])` |
| **其他** | CPU使用率 | `100 * (1 - avg(rate(node_cpu_seconds_total{instance="$instance",mode="idle"}[5m])))` |
| | 内存使用率 | `100 * (1 - (node_memory_MemAvailable_bytes{instance="$instance"} / node_memory_MemTotal_bytes{instance="$instance"}))` |

**流量方向可视化方案：**
- 每个流量面板使用2条曲线：TX用蓝色，RX用橙色
- Grafana查询拆分：
  ```promql
  rate(DCGM_FI_DEV_PCIE_TX_BYTES{...}[2m])
  rate(DCGM_FI_DEV_PCIE_RX_BYTES{...}[2m])
  ```
- 图例显示: "TX (发送)" / "RX (接收)"

**样式设置**
- 刷新间隔: 10秒
- 时间范围: 默认最近30分钟
- 流量单位: bytes/sec → 转换为 MB/s 或 GB/s

### Phase 5: 监控中心部署

#### 5.1 安装组件
- Prometheus二进制安装
- Grafana二进制安装

#### 5.2 端口开放
- 防火墙开放: 9090, 3000

### Phase 6: 测试验证

- 各Exporter可访问
- Prometheus抓取成功
- Grafana数据显示正常
- 流量方向正确显示
- 实时更新正常

---

## 通信拓扑说明

### 典型LLM分布式推理拓扑
```
              机间网络 (InfiniBand/RoCE)
       ┌─────────────────────────────────────┐
       │                                     │
   ┌───▼───┐                           ┌───▼───┐
   │ Node1 │                           │ Node2 │
   │ GPU0─├────NVLink/P2P───────┬─────┤ GPU0 │
   │       │                     │     │       │
   │ GPU1─┴────PCIe→CPU←PCIe────┴─────┤ GPU1 │
   └───────┘                           └───────┘
```

### 指标解读
- **机间网络**: Tensor并行时，各机GPU之间的梯度同步、激活传递
- **NVLink**: 单机内多GPU P2P通信，无CPU参与，延迟最低
- **PCIe**: GPU与CPU之间或低速P2P通信，有CPU参与，延迟较高

---

## 预计工作量

- Phase 1: 项目结构初始化 - 0.5天
- Phase 2: 部署Exporters - 1天
- Phase 3: 配置Prometheus - 0.5天
- Phase 4: 配置Grafana - 1天（流量方向可视化需要更细致配置）
- Phase 5-6: 部署测试 - 0.5天
- **总计: 约3.5天**
