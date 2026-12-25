#!/bin/bash

red='\033[0;31m'
green='\033[0;32m'
yellow='\033[0;33m'
plain='\033[0m'

cur_dir=$(pwd)

# check root
[[ $EUID -ne 0 ]] && echo -e "${red}错误：${plain} 必须使用root用户运行此脚本！\n" && exit 1

# check os
if [[ -f /etc/redhat-release ]]; then
    release="centos"
elif cat /etc/issue | grep -Eqi "debian"; then
    release="debian"
elif cat /etc/issue | grep -Eqi "ubuntu"; then
    release="ubuntu"
elif cat /etc/issue | grep -Eqi "centos|red hat|redhat"; then
    release="centos"
elif cat /proc/version | grep -Eqi "debian"; then
    release="debian"
elif cat /proc/version | grep -Eqi "ubuntu"; then
    release="ubuntu"
elif cat /proc/version | grep -Eqi "centos|red hat|redhat"; then
    release="centos"
else
    echo -e "${red}未检测到系统版本，请联系脚本作者！${plain}\n" && exit 1
fi

arch=$(arch)

if [[ $arch == "x86_64" || $arch == "x64" || $arch == "amd64" ]]; then
    arch="amd64"
elif [[ $arch == "aarch64" || $arch == "arm64" ]]; then
    arch="arm64"
elif [[ $arch == "s390x" ]]; then
    arch="s390x"
else
    arch="amd64"
    echo -e "${red}检测架构失败，使用默认架构: ${arch}${plain}"
fi

echo "架构: ${arch}"

if [ $(getconf WORD_BIT) != '32' ] && [ $(getconf LONG_BIT) != '64' ]; then
    echo "本软件不支持 32 位系统(x86)，请使用 64 位系统(x86_64)，如果检测有误，请联系作者"
    exit 1
fi

os_version=""

# os version
if [[ -f /etc/os-release ]]; then
    os_version=$(awk -F'[= ."]' '/VERSION_ID/{print $3}' /etc/os-release)
fi
if [[ -z "$os_version" && -f /etc/lsb-release ]]; then
    os_version=$(awk -F'[= ."]+' '/DISTRIB_RELEASE/{print $2}' /etc/lsb-release)
fi

if [[ x"${release}" == x"centos" ]]; then
    if [[ ${os_version} -le 6 ]]; then
        echo -e "${red}请使用 CentOS 7 或更高版本的系统！${plain}\n" && exit 1
    fi
elif [[ x"${release}" == x"ubuntu" ]]; then
    if [[ ${os_version} -lt 16 ]]; then
        echo -e "${red}请使用 Ubuntu 16 或更高版本的系统！${plain}\n" && exit 1
    fi
elif [[ x"${release}" == x"debian" ]]; then
    if [[ ${os_version} -lt 8 ]]; then
        echo -e "${red}请使用 Debian 8 或更高版本的系统！${plain}\n" && exit 1
    fi
fi

install_base() {
    if [[ x"${release}" == x"centos" ]]; then
        yum install wget curl tar -y
    else
        apt install wget curl tar -y
    fi
}

#This function will be called when user installed x-ui out of sercurity
config_after_install() {
    echo -e "${yellow}出于安全考虑，安装/更新完成后建议立即设置端口与账户密码${plain}"
    read -r -p "确认是否继续?[y/n]: " config_confirm
    if [[ x"${config_confirm}" == x"y" || x"${config_confirm}" == x"Y" ]]; then
        read -r -p "请设置您的账户名: " config_account
        echo -e "${yellow}您的账户名将设定为: ${config_account}${plain}"
        # -s：不回显密码，避免明文出现在终端、录屏与 tmux 回滚缓冲里。
        read -r -s -p "请设置您的账户密码: " config_password
        echo
        if [[ -z "${config_password}" ]]; then
            echo -e "${red}密码为空，已跳过账户设置${plain}"
        else
            # 全部展开加引号：密码中的空格、* 、$ 等字符不会被分词或通配符展开。
            /usr/local/x-ui/x-ui setting -username "${config_account}" -password "${config_password}"
            echo -e "${yellow}账户密码设定完成${plain}"
        fi
        read -r -p "请设置面板访问端口: " config_port
        if [[ -n "${config_port}" ]]; then
            echo -e "${yellow}您的面板访问端口将设定为: ${config_port}${plain}"
            /usr/local/x-ui/x-ui setting -port "${config_port}"
            echo -e "${yellow}面板端口设定完成${plain}"
        fi
    else
        echo -e "${yellow}已跳过。首次启动时面板会自动生成一个随机管理员密码，${plain}"
        echo -e "${yellow}并打印到日志中，使用 ${green}journalctl -u x-ui -n 50${yellow} 查看。${plain}"
    fi
}

install_x-ui() {
    systemctl stop x-ui
    cd /usr/local/

    # 镜像前缀支持：用户在大陆环境下可 export MIRROR=https://ghproxy.com/
    # 或 MIRROR=https://mirror.ghproxy.com/ 加速 github.com / raw.githubusercontent.com 下载。
    # 留空表示直连 GitHub。
    MIRROR="${MIRROR:-}"
    if [[ -n "$MIRROR" && "${MIRROR: -1}" != "/" ]]; then
        MIRROR="${MIRROR}/"
    fi
    if [[ -n "$MIRROR" ]]; then
        echo -e "${yellow}已启用镜像前缀: ${MIRROR}${plain}"
    fi

    if [ $# == 0 ]; then
        last_version=$(curl -Ls "https://api.github.com/repos/chaogei/x-ui/releases/latest" | grep '"tag_name":' | sed -E 's/.*"([^"]+)".*/\1/')
        if [[ ! -n "$last_version" ]]; then
            echo -e "${red}检测 x-ui 版本失败，可能是超出 Github API 限制，请稍后再试，或手动指定 x-ui 版本安装${plain}"
            exit 1
        fi
        echo -e "检测到 x-ui 最新版本：${last_version}，开始安装"
        # -N（时间戳增量）与 -O 组合无效，wget 会直接忽略 -N；去掉避免误导。
        wget -O /usr/local/x-ui-linux-${arch}.tar.gz "${MIRROR}https://github.com/chaogei/x-ui/releases/download/${last_version}/x-ui-linux-${arch}.tar.gz"
        if [[ $? -ne 0 ]]; then
            echo -e "${red}下载 x-ui 失败，请确保你的服务器能够下载 Github 的文件（或使用 MIRROR=https://ghproxy.com/ 重试）${plain}"
            exit 1
        fi
    else
        last_version=$1
        url="${MIRROR}https://github.com/chaogei/x-ui/releases/download/${last_version}/x-ui-linux-${arch}.tar.gz"
        echo -e "开始安装 x-ui v$1"
        wget -O /usr/local/x-ui-linux-${arch}.tar.gz "${url}"
        if [[ $? -ne 0 ]]; then
            echo -e "${red}下载 x-ui v$1 失败，请确保此版本存在${plain}"
            exit 1
        fi
    fi

    if [[ -e /usr/local/x-ui/ ]]; then
        rm /usr/local/x-ui/ -rf
    fi

    tar zxvf x-ui-linux-${arch}.tar.gz
    rm x-ui-linux-${arch}.tar.gz -f
    cd x-ui
    chmod +x x-ui

    # 下载并释放 sing-box 内核（若安装包未自带）。
    if [[ ! -x "bin/sing-box-linux-${arch}" ]]; then
        mkdir -p bin
        # 钉死兼容版本而不是拉 latest：sing-box 1.13.0 移除了面板配置仍在下发的
        # legacy inbound 字段（sniff 等）与 block/dns outbound，1.14.0 移除了
        # legacy DNS 格式——追新装上的内核会让全部入站启动即死。
        # 配置生成迁移到 rule actions 之前，只能装 1.12.x 及更早。
        # 可用 SINGBOX_VERSION=v1.x.y 显式覆盖（自担兼容性）。
        singbox_tag="${SINGBOX_VERSION:-v1.12.25}"
        singbox_ver=${singbox_tag#v}
        singbox_pkg="sing-box-${singbox_ver}-linux-${arch}.tar.gz"
        singbox_url="${MIRROR}https://github.com/SagerNet/sing-box/releases/download/${singbox_tag}/${singbox_pkg}"
        echo -e "正在下载 sing-box ${singbox_tag}..."
        wget -O /tmp/${singbox_pkg} "${singbox_url}"
        if [[ $? -ne 0 ]]; then
            echo -e "${red}下载 sing-box 失败${plain}"
            exit 1
        fi
        tar -xzf /tmp/${singbox_pkg} -C /tmp
        cp /tmp/sing-box-${singbox_ver}-linux-${arch}/sing-box bin/sing-box-linux-${arch}
        rm -rf /tmp/sing-box-${singbox_ver}-linux-${arch} /tmp/${singbox_pkg}
    fi
    chmod +x bin/sing-box-linux-${arch}
    cp -f x-ui.service /etc/systemd/system/
    wget -O /usr/bin/x-ui "${MIRROR}https://raw.githubusercontent.com/chaogei/x-ui/main/x-ui.sh"
    chmod +x /usr/local/x-ui/x-ui.sh
    chmod +x /usr/bin/x-ui
    # 数据目录只允许 root 访问：里面是 bcrypt 哈希与 session secret。
    mkdir -p /etc/x-ui
    chmod 700 /etc/x-ui
    config_after_install
    echo -e "如果是全新安装，默认网页端口为 ${green}54321${plain}，请确保该端口未被占用且已放行。"
    echo -e "若安装时未设置账号，面板会在首次启动时生成一个随机管理员密码并写入日志："
    echo -e "  ${green}journalctl -u x-ui -n 50${plain}"
    systemctl daemon-reload
    systemctl enable x-ui
    systemctl start x-ui
    echo -e "${green}x-ui v${last_version}${plain} 安装完成，面板已启动，"
    echo -e ""
    echo -e "x-ui 管理脚本使用方法: "
    echo -e "----------------------------------------------"
    echo -e "x-ui              - 显示管理菜单 (功能更多)"
    echo -e "x-ui start        - 启动 x-ui 面板"
    echo -e "x-ui stop         - 停止 x-ui 面板"
    echo -e "x-ui restart      - 重启 x-ui 面板"
    echo -e "x-ui status       - 查看 x-ui 状态"
    echo -e "x-ui enable       - 设置 x-ui 开机自启"
    echo -e "x-ui disable      - 取消 x-ui 开机自启"
    echo -e "x-ui log          - 查看 x-ui 日志"
    echo -e "x-ui update       - 更新 x-ui 面板"
    echo -e "x-ui install      - 安装 x-ui 面板"
    echo -e "x-ui uninstall    - 卸载 x-ui 面板"
    echo -e "----------------------------------------------"
}

echo -e "${green}开始安装${plain}"
install_base
install_x-ui $1
