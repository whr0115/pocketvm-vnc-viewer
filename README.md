# PocketVM 本机回环 VNC Viewer

真桌面路线：Linux 侧起 X 桌面 + VNC 服务端，安卓本机用浏览器当 Viewer，
全程只走 `127.0.0.1`，不碰局域网/公网。

## 为什么这样搭

PRoot **不隔离网络命名空间**，容器里 VNC 监听的 `127.0.0.1` 就是本机的
`127.0.0.1`；`桌面 / VNC`、`start-desktop.sh`、`DESKTOP=minimal(openbox + tint2)`、
`GEOM` 也都现成。

但浏览器没有裸 TCP socket，不能直接填 `127.0.0.1:5901`，中间必须有一层
WebSocket 桥。所以链路是：

```
App 自带 Xvnc 127.0.0.1:5901（裸 RFB）
        ↓
websockify 127.0.0.1:6080  ← 新版 App 检测到页面会自动装并起
（RFB ↔ WebSocket，同时托管本 Viewer 页面）
        ↓
安卓浏览器 http://127.0.0.1:6080/  →  ws://127.0.0.1:6080/websockify
```

RFB 3.8 / None 鉴权 / SetPixelFormat(bpp32) / Raw·CopyRect·DesktopSize
都按声明的编码集合来，服务端不会塞 Tight、Cursor 之类，客户端不用改。

## 放文件

只放页面，三个文件丢进同一目录即可：

- 安卓文件管理器里：`/sdcard/PocketVM/config/vnc-viewer/`
- 容器内同一份目录挂在：`/mnt/host/config/vnc-viewer/`（工程只绑了 `/mnt/host`，没绑 `/sdcard`）

`start-desktop.sh` 是**独立兜底脚本**，新版 App 已经把桥做进去了，正常用不到它；
想手动起一套独立 X 桌面再放进去。

公共目录通常是 `noexec`，别用 `./start-desktop.sh`，也别指望 `chmod +x` 生效，
用 `bash 脚本` 解释执行即可 —— 工程里 proot/loader 留在私有目录也是同一个原因。

## 跑起来（推荐路径）

1. 把仓库 `vnc-viewer/` 下的 `index.html`、`rfb.js`、`app.js` 放进
   `/sdcard/PocketVM/config/vnc-viewer/`
2. 点 App 里「启动 VNC 桌面」，地址弹窗会给两组：`127.0.0.1:5901`（裸 RFB）
   和 `http://127.0.0.1:6080/`（浏览器）
3. 安卓浏览器开 `http://127.0.0.1:6080/`，点「连接」

## 兜底：手动跑脚本

不放页面时 App 不装也不起桥，行为不变。想自己起一套独立桌面：

```bash
# 容器内路径，不是 /sdcard/...
bash /mnt/host/config/start-desktop.sh
```

脚本默认对齐 App 的 Xvnc 端口 `5901`（不会另起一套 X 造成两套桌面并存）：

- `6080` 已监听 → 直接提示打开页面并退出，不重复起桥
- `5901` 已有 VNC → 跳过 Xvfb/openbox/x11vnc，只补 WebSocket 桥
- `5901` 空闲 → 起 `Xvfb :99` + openbox/tint2 + x11vnc，再补桥

依赖没装时脚本会列出缺什么；也可以一步到位：

```bash
INSTALL_DEPS=1 bash /mnt/host/config/start-desktop.sh
```

改分辨率：`GEOM=1600x900x24 bash /mnt/host/config/start-desktop.sh`
换端口：`VNC_PORT=5902 WS_PORT=6081 bash ...`（页面 ws 地址同源推导，改了
`WS_PORT` 就打开对应端口）

## 带什么

- 虚拟鼠标：独立触摸板（相对移动）、左/中/右键、滚轮上下、画面轻点直接定位并单击
- 功能键：Esc / Tab / Backspace / Return / Space / Ins / Del / Home / End / PgUp / PgDn / 方向键 / **F1–F12** / PrtSc / Pause / Menu
- 粘滞修饰：Shift / Ctrl / Alt / Meta / Win（点亮后一直按住，再点取消）
- 组合键：Ctrl+C / Ctrl+V / Ctrl+Z / Alt+Tab / Alt+F4 / **Ctrl+Alt+Del** / Win+D / Ctrl+Shift+Esc
- ASCII 文本输入框（回车发送）

## 已知限制（先说清）

1. **只连无密码 VNC**（`x11vnc -nopw`）。RFB 的 VNC Auth 需要 DES 挑战应答，这版没实现；
   遇到要密码的服务端会明确报错让你加 `-nopw`。端口全部只绑 `127.0.0.1`，
   符合「先不对外」的边界 —— VNC 本身没有强认证，绝不能裸暴露。
2. 客户端只声明 `Raw / CopyRect / DesktopSize` 编码。回环带宽无限所以够顺；以后真上
   局域网，再加 Tight / ZRLE 和增量压缩才省流量。
3. **中文输入**：RFB KeyEvent 发的是 X11 keysym，中文无法靠软键盘直接上屏，请用容器内
   输入法或剪贴板。ASCII 文本可直接在输入框发。
4. Android 12 的 Phantom Process Killer 会 SIGKILL 后台子进程，长时间用请让 PocketVM
   保持前台。
5. `websockify` 只做字节转发，不解析 RFB，握手和解码都在 `rfb.js`；桥可由 App 自动起，
   也可由 `start-desktop.sh` 兜底，两者不要同时起（脚本会自己让开）。

## 文件

| 文件 | 作用 |
|---|---|
| `vnc-viewer/index.html` | 页面骨架与移动端样式 |
| `vnc-viewer/rfb.js` | 无依赖 RFB 3.8 客户端（握手、Raw 解码、PointerEvent / KeyEvent） |
| `vnc-viewer/app.js` | 触摸板、按键栏、组合键、文本输入 |
| `start-desktop.sh` | 兜底：起独立 X 桌面 / x11vnc / websockify，或复用已有桌面 |
