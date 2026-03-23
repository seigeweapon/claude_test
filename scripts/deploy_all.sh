#!/bin/bash
#
# 批量部署脚本
# 用途: 通过 SSH 批量部署 exporter 到多台机器
#

set -e

# 默认配置
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HOSTS_FILE="${SCRIPT_DIR}/../config/hosts.ini"
SSH_USER="${SSH_USER:-root}"  # 可通过环境变量覆盖
SSH_KEY="${SSH_KEY:-~/.ssh/id_rsa}"
SUDO="${SUDO:-sudo}"

# 显示帮助
show_help() {
    cat << EOF
用法: $0 [选项]

选项:
    -h, --help              显示此帮助
    -u, --user USER         SSH用户名 (默认: root)
    -k, --key KEY           SSH私钥路径 (默认: ~/.ssh/id_rsa)
    -H, --host HOST         单台主机部署
    -n, --node-only         仅部署 node_exporter
    -g, --gpu-only          仅部署 dcgm-exporter
    --no-sudo               不使用 sudo (非root用户安装)

主机配置文件: $HOSTS_FILE
格式示例:
    [node_exporter]
    host1
    host2
    192.168.1.10

    [dcgm_exporter]
    gpu-host1
    gpu-host2

环境变量:
    SSH_USER                SSH用户名
    SSH_KEY                 SSH私钥路径

EOF
}

# 解析参数
NODE_EXPORTER=true
DCGM_EXPORTER=true
HOSTS=()

while [[ $# -gt 0 ]]; do
    case $1 in
        -h|--help)
            show_help
            exit 0
            ;;
        -u|--user)
            SSH_USER="$2"
            shift 2
            ;;
        -k|--key)
            SSH_KEY="$2"
            shift 2
            ;;
        -H|--host)
            HOSTS+=("$2")
            shift 2
            ;;
        -n|--node-only)
            DCGM_EXPORTER=false
            shift
            ;;
        -g|--gpu-only)
            NODE_EXPORTER=false
            shift
            ;;
        --no-sudo)
            SUDO=""
            shift
            ;;
        *)
            echo "未知选项: $1"
            show_help
            exit 1
            ;;
    esac
done

# SSH 命令封装
ssh_exec() {
    local host=$1
    shift
    ssh -i "${SSH_KEY}" -o StrictHostKeyChecking=no "${SSH_USER}@${host}" "$@"
}

# 上传并执行脚本
deploy_script() {
    local host=$1
    local script_path=$2
    local script_name=$(basename "${script_path}")

    echo "--- 部署到 ${host} ---"

    # 上传脚本
    ssh_exec "${host}" "mkdir -p /tmp/lan-monitor"
    scp -i "${SSH_KEY}" -o StrictHostKeyChecking=no "${script_path}" "${SSH_USER}@${host}:/tmp/lan-monitor/"

    # 执行脚本
    if [ -n "${SUDO}" ]; then
        ssh_exec "${host}" "cd /tmp/lan-monitor && bash ${script_name}"
    else
        ssh_exec "${host}" "cd /tmp/lan-monitor && SUDO='' bash ${script_name}"
    fi
}

# 生成 Prometheus targets 文件
generate_targets() {
    echo "生成 Prometheus targets 文件..."

    mkdir -p "${SCRIPT_DIR}/../config/targets"

    if ${NODE_EXPORTER}; then
        local targets_file="${SCRIPT_DIR}/../config/targets/node_targets.yml"
        echo "- labels:" > "${targets_file}"
        echo "    job: node" >> "${targets_file}"
        echo "  targets:" >> "${targets_file}"
        for host in "${ALL_HOSTS[@]}"; do
            echo "    - \"${host}:9100\"" >> "${targets_file}"
        done
        echo "已生成: ${targets_file}"
    fi

    if ${DCGM_EXPORTER}; then
        local targets_file="${SCRIPT_DIR}/../config/targets/dcgm_targets.yml"
        echo "- labels:" > "${targets_file}"
        echo "    job: dcgm" >> "${targets_file}"
        echo "  targets:" >> "${targets_file}"
        for host in "${GPU_HOSTS[@]}"; do
            echo "    - \"${host}:9400\"" >> "${targets_file}"
        done
        echo "已生成: ${targets_file}"
    fi
}

# 从 hosts.ini 读取主机列表
read_hosts() {
    if [ ! -f "${HOSTS_FILE}" ]; then
        echo "警告: 主机配置文件不存在: ${HOSTS_FILE}"
        echo "请使用 -H 参数指定主机，或创建配置文件"
        return
    fi

    local current_section=""
    while IFS= read -r line; do
        # 跳过注释和空行
        [[ $line =~ ^[[:space:]]*# ]] && continue
        [[ -z "${line// }" ]] && continue

        # 检测 section
        if [[ $line =~ ^\[([^\]]+)\] ]]; then
            current_section="${BASH_REMATCH[1]}"
        elif [[ -n "${current_section}" && -n "${line// }" ]]; then
            # 添加主机到对应列表
            if [[ "${current_section}" == "node_exporter" ]]; then
                ALL_HOSTS+=("${line// }")
            elif [[ "${current_section}" == "dcgm_exporter" ]]; then
                ALL_HOSTS+=("${line// }")
                GPU_HOSTS+=("${line// }")
            fi
        fi
    done < "${HOSTS_FILE}"
}

# 主逻辑
ALL_HOSTS=()
GPU_HOSTS=()

if [ ${#HOSTS[@]} -eq 0 ]; then
    read_hosts
    if [ ${#ALL_HOSTS[@]} -eq 0 ]; then
        echo "错误: 未指定目标主机"
        show_help
        exit 1
    fi
else
    ALL_HOSTS=("${HOSTS[@]}")
    if ${DCGM_EXPORTER}; then
        GPU_HOSTS=("${HOSTS[@]}")
    fi
fi

echo "目标主机列表 (${#ALL_HOSTS[@]} 台):"
printf "  - %s\n" "${ALL_HOSTS[@]}"
echo

# 部署 node_exporter
if ${NODE_EXPORTER}; then
    echo "=== 部署 node_exporter ==="
    for host in "${ALL_HOSTS[@]}"; do
        deploy_script "${host}" "${SCRIPT_DIR}/install_node_exporter.sh"
        echo
    done
fi

# 部署 dcgm-exporter
if ${DCGM_EXPORTER}; then
    echo "=== 部署 dcgm-exporter ==="
    for host in "${GPU_HOSTS[@]}"; do
        deploy_script "${host}" "${SCRIPT_DIR}/install_dcgm_exporter.sh"
        echo
    done
fi

# 生成 Prometheus targets
generate_targets

echo "=== 部署完成 ==="
