#!/usr/bin/env bash
# PocketVM 真桌面 + 本机回环 VNC Viewer 启动脚本
#
# 用法（在 PocketVM 的 Linux 会话里）：
#   bash /mnt/host/config/start-desktop.sh
#
# 注意：
#  - 从安卓文件管理器放文件用 /sdcard/PocketVM/config/，容器内同一份目录挂在
#    /mnt/host/config/（工程只绑了 /mnt/host，没绑 /sdcard）。
#  - 公共目录通常是 noexec，别用 ./start-desktop.sh，也别指望 chmod +x 生效，
#    用 bash 解释执行即可。
#  - 新版 App 检测到 config/vnc-viewer/index.html 会自己装 websockify 并起
#    6080 → 5901；本脚本检测到 6080 已监听就只提示、不重复起桥。
# 全部端口只绑 127.0.0.1，不对局域网/公网开放。

set -u

CFG_DIR="$(cd "$(dirname "$0")" && pwd)"
WEB_DIR="${WEB_DIR:-${CFG_DIR}/vnc-viewer}"

DISPLAY_NUM="${DISPLAY_NUM:-99}"
export DISPLAY=":${DISPLAY_NUM}"
GEOM="${GEOM:-1280x720x24}"
# App 自带「桌面 / VNC」起的是 5901 的 Xvnc，默认对齐它，避免另起一套 X
VNC_PORT="${VNC_PORT:-5901}"
WS_PORT="${WS_PORT:-6080}"
DESKTOP="${DESKTOP:-minimal}"
INSTALL_DEPS="${INSTALL_DEPS:-0}"
HOST=127.0.0.1

log() { printf '[pocketvm-desktop] %s\n' "$*"; }

port_busy() { (exec 3<>"/dev/tcp/${HOST}/$1") 2>/dev/null; }

# ---- 依赖 ---------------------------------------------------------------
MISSING=""
for c in Xvfb xdpyinfo openbox x11vnc websockify; do
  command -v "$c" >/dev/null 2>&1 || MISSING="${MISSING} ${c}"
done
if [ -n "${MISSING}" ]; then
  if [ "${INSTALL_DEPS}" = "1" ]; then
    log "自动安装依赖..."
    apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y \
      xvfb x11-xserver-utils x11vnc openbox tint2 websockify \
      fonts-dejavu-core xterm || { log "安装失败"; exit 1; }
  else
    log "缺少依赖:${MISSING}"
    log "先执行一次："
    log "  apt update && apt install -y xvfb x11-xserver-utils x11vnc openbox tint2 websockify fonts-dejavu-core xterm"
    log "或： INSTALL_DEPS=1 bash $0"
    exit 1
  fi
fi

if [ ! -f "${WEB_DIR}/index.html" ]; then
  log "找不到 Viewer 页面：${WEB_DIR}/index.html"
  log "把仓库里的 vnc-viewer/ 三个文件放到 /sdcard/PocketVM/config/vnc-viewer/"
  exit 1
fi

# ---- 已有桥 / 已有桌面就别重复起 ------------------------------------------
if port_busy "${WS_PORT}"; then
  log "127.0.0.1:${WS_PORT} 已在监听（新版 App 已自带桥），直接打开"
  log "  http://127.0.0.1:${WS_PORT}/   即可，本脚本不再起第二套"
  exit 0
fi

if port_busy "${VNC_PORT}"; then
  log "检测到 127.0.0.1:${VNC_PORT} 已有 VNC 服务端（App 自带 Xvnc）"
  log "跳过 Xvfb/openbox/x11vnc，只补一个 WebSocket 桥"
  STARTED_X=0
else
  STARTED_X=1
  log "启动 Xvfb ${DISPLAY} (${GEOM}) ..."
  Xvfb "${DISPLAY}" -screen 0 "${GEOM}" -dpi 96 -nolisten tcp -ac &
  XVFB_PID=$!
  for _ in $(seq 1 100); do
    xdpyinfo -display "${DISPLAY}" >/dev/null 2>&1 && break
    sleep 0.05
  done
  if ! xdpyinfo -display "${DISPLAY}" >/dev/null 2>&1; then
    log "Xvfb 没起来，检查 GEOM / 内存"; exit 1
  fi

  openbox >/dev/null 2>&1 &
  command -v tint2 >/dev/null 2>&1 && tint2 >/dev/null 2>&1 &
  command -v xterm >/dev/null 2>&1 && xterm >/dev/null 2>&1 &

  # -localhost  只听回环；-nopw 本 Viewer 只连无密码；-forever 断线不退出
  # -noxdamage 配合 Xvfb 少花屏；-repeat 保留长按连发；-xkb 非 US 布局更稳
  x11vnc -display "${DISPLAY}" -localhost -forever -shared -nopw \
         -rfbport "${VNC_PORT}" -noxdamage -repeat -xkb -bg
  for _ in $(seq 1 100); do
    port_busy "${VNC_PORT}" && break
    sleep 0.05
  done
  if ! port_busy "${VNC_PORT}"; then
    log "x11vnc 没在 ${VNC_PORT} 上监听"; exit 1
  fi
fi

# ---- websockify：RFB ↔ WebSocket，顺带托管 Viewer 静态页 ------------------
log "启动 websockify 127.0.0.1:${WS_PORT} -> 127.0.0.1:${VNC_PORT}"
websockify --web="${WEB_DIR}" "${HOST}:${WS_PORT}" "${HOST}:${VNC_PORT}" &
WS_PID=$!

cleanup() {
  kill "${WS_PID}" 2>/dev/null || true
  if [ "${STARTED_X}" = "1" ]; then
    kill "${XVFB_PID}" 2>/dev/null || true
    pkill -f "x11vnc .*-rfbport ${VNC_PORT}" 2>/dev/null || true
  fi
}
trap cleanup EXIT INT TERM

log "----------------------------------------------------------"
log "桌面已就绪"
log "  安卓浏览器打开：  http://127.0.0.1:${WS_PORT}/"
log "  RFB 端点：        ${HOST}:${VNC_PORT}（仅回环，无密码）"
log "  分辨率改 GEOM，例如： GEOM=1600x900x24 bash $0"
log "----------------------------------------------------------"

wait "${WS_PID}"
