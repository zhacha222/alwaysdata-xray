#!/usr/bin/env bash
# =============================================================================
# alwaysdata-xray 一键安装脚本（在 alwaysdata 服务器上运行）
#
# 在 alwaysdata 免费版上部署一个 VLESS over XHTTP 节点：
# 客户端 --HTTPS 443--> alwaysdata 站点代理 --HTTP--> 本机 Xray --> 互联网
#
# 特性：
#   * 自包含：一个脚本生成全部文件（start.sh / secrets.env / link.txt）
#   * 幂等：重复运行只升级 Xray 和脚本，UUID、路径、节点链接保持不变
#   * 安全：Xray 安装包按官方 .dgst 做 SHA-256 校验；不记录访问日志
#   * 部署完成后直接打印节点链接，并保存一份到 $INSTALL_DIR/link.txt
#
# 用法（SSH 登录 alwaysdata 后）：
#   curl -fsSL https://raw.githubusercontent.com/zhacha222/alwaysdata-xray/main/install.sh | bash
# 或指定安装目录：
#   ADX_DIR=$HOME/xray bash install.sh
#
# 环境变量：
#   ADX_DIR   安装目录，默认 $HOME/xray
#   ADX_SITE  站点域名，默认 <账号名>.alwaysdata.net
#
# 注意：alwaysdata 免费版官方条款禁止代理和 24/7 常驻程序，账号可能被暂停，
#       只适合当随时可弃的备用节点。免费账号 120 天不登录后台也会被自动暂停。
# =============================================================================
set -euo pipefail
umask 077

INSTALL_DIR="${ADX_DIR:-$HOME/xray}"
ACCOUNT="$(id -un)"
SITE="${ADX_SITE:-$ACCOUNT.alwaysdata.net}"
XHTTP_MODE="packet-up"   # alwaysdata 的代理会打断 stream-up / stream-one，只能用 packet-up

mkdir -p "$INSTALL_DIR"
cd "$INSTALL_DIR"

# -----------------------------------------------------------------------------
# 1. 下载并校验 Xray（取最新版，含预发布版）
#    原因：start.sh 生成的配置里 VLESS 用户字段叫 users，
#          该写法需要较新的 Xray（>= v26.5.9），最新稳定版可能太旧。
# -----------------------------------------------------------------------------
case "$(uname -m)" in
    x86_64|amd64)  XRAY_ASSET="Xray-linux-64.zip" ;;
    aarch64|arm64) XRAY_ASSET="Xray-linux-arm64-v8a.zip" ;;
    *) echo "不支持的架构: $(uname -m)" >&2; exit 1 ;;
esac

if [[ $(curl -fsSL https://github.com/XTLS/Xray-core/releases.atom) =~ releases/tag/(v[0-9.]+) ]]; then
    XRAY_VERSION="${BASH_REMATCH[1]}"
else
    echo "无法获取最新 Xray 版本" >&2; exit 1
fi

if [[ $(./xray version 2>/dev/null) != *" ${XRAY_VERSION#v} "* ]]; then
    echo "正在安装 Xray $XRAY_VERSION ..."
    curl -fsSLO "https://github.com/XTLS/Xray-core/releases/download/$XRAY_VERSION/$XRAY_ASSET{,.dgst}"
    echo "$(sed -n 's/^SHA2-256= //p' "$XRAY_ASSET.dgst")  $XRAY_ASSET" | sha256sum -c --quiet
    unzip -oq "$XRAY_ASSET" xray
    rm -f "$XRAY_ASSET" "$XRAY_ASSET.dgst"
fi

# -----------------------------------------------------------------------------
# 2. 生成密钥（已存在则复用，保证节点链接不变）
# -----------------------------------------------------------------------------
if [ ! -f secrets.env ]; then
    printf 'UUID=%s\nXHTTP_PATH=/%s\n' "$(./xray uuid)" "$(./xray uuid | tr -d -)" > secrets.env
fi
# shellcheck disable=SC1091
. ./secrets.env

# -----------------------------------------------------------------------------
# 3. 生成 start.sh（站点以 User program 方式拉起它，它再拉起 Xray）
# -----------------------------------------------------------------------------
cat > start.sh <<'START_EOF'
#!/bin/sh
# Xray 启动脚本：由 alwaysdata 站点（User program 类型）拉起。
# $IP / $PORT 由 alwaysdata 分配并通过环境变量传入；
# UUID / XHTTP_PATH 来自同目录的 secrets.env（由 install.sh 生成）。
#
# ./start.sh --check   只校验配置、不真正监听
set -eu
cd "$(dirname "$0")"

[ "${1:-}" = "--check" ] && IP=:: PORT=1   # 校验模式占位，不监听任何端口

. ./secrets.env
: "${UUID:?secrets.env 里缺少 UUID}"
: "${XHTTP_PATH:?secrets.env 里缺少 XHTTP_PATH}"
: "${IP:?IP 未设置：start.sh 只能由 alwaysdata 站点拉起}"
: "${PORT:?PORT 未设置：start.sh 只能由 alwaysdata 站点拉起}"

config() {
    cat <<JSON_EOF
{
  "log": { "loglevel": "warning", "access": "none" },
  "inbounds": [{
    "listen": "$IP",
    "port": $PORT,
    "protocol": "vless",
    "settings": { "users": [{ "id": "$UUID" }], "decryption": "none" },
    "streamSettings": {
      "network": "xhttp",
      "xhttpSettings": { "path": "$XHTTP_PATH", "mode": "auto" },
      "sockopt": { "trustedXForwardedFor": ["X-Forwarded-For"] }
    }
  }],
  "outbounds": [{ "protocol": "freedom" }]
}
JSON_EOF
}

if [ "${1:-}" = "--check" ]; then
    config | ./xray run -test -c stdin:
else
    umask 077
    config > config.json
    exec ./xray run -c config.json
fi
START_EOF
chmod 700 start.sh

# 校验一遍配置，坏配置不上线
./start.sh --check | tail -1

# -----------------------------------------------------------------------------
# 4. 生成节点链接：打印到屏幕 + 保存到磁盘 link.txt
# -----------------------------------------------------------------------------
LINK="vless://$UUID@$SITE:443?encryption=none&security=tls&sni=$SITE&type=xhttp&host=$SITE&path=${XHTTP_PATH//\//%2F}&mode=$XHTTP_MODE#$ACCOUNT"
printf '%s\n' "$LINK" > link.txt
chmod 600 link.txt

cat <<EOF

================================================================================
✅ 部署完成，节点链接如下（已保存到 $INSTALL_DIR/link.txt）：

$LINK

以后找回链接：  cat $INSTALL_DIR/link.txt
================================================================================
还差最后一步，去 alwaysdata 面板把站点指过来（只需做一次）：
  1. Web → Sites → 编辑 $SITE
  2. 类型（Type）：User program
  3. 命令（Command）：$INSTALL_DIR/start.sh
  4. 工作目录（Working directory）：只填相对目录名「$(basename "$INSTALL_DIR")」
     ⚠️ 千万别填绝对路径！面板会自动在前面拼 /home/$ACCOUNT/，
        填绝对路径会变成 /home/$ACCOUNT/home/$ACCOUNT/... 启动直接失败。
  5. 保存并重启站点。
浏览器打开 https://$SITE/ 显示 404 是正常的（Xray 不是网页服务）。
客户端请用 Xray 内核的（v2rayNG / Happ / Streisand / v2RayTun），
sing-box 内核（Hiddify / NekoBox）对 XHTTP 支持不好，可能连不上。
================================================================================
EOF
