# PocketVM 本机回环 VNC Viewer

真桌面路线：Linux 侧起 Xvfb + openbox/tint2 + x11vnc，安卓本机用浏览器当 Viewer，
全程只走 `127.0.0.1`，不碰局域网/公网。

## 为什么这样搭

你仓库里最难的一段其实已经铺好了：PRoot **不隔离网络命名空间**，容器里 VNC 监听的
`127.0.0.1` 就是本机的 `127.0.0.1`，同一台设备上的 VNC 客户端可直接连；
`桌面 / VNC` 菜单、`start-desktop.sh`、`DESKTOP=minimal(openbox + tint2)`、`GEOM` 也都现成。
所以这里不重写 RFB 服务端，只补两样：**WebSocket 桥** 和 **带虚拟鼠标 / 功能键的 Viewer 页面**。

链路：

```
Xvfb :99 → openbox / tint2 → x11vnc 127.0.0.1:5900
                              ↓
                    websockify 127.0.0.1:6080
                    （RFB ↔ WebSocket，同时托管本 Viewer 页面）
                              ↓
              安卓浏览器 http://127.0.0.1:6080/
```

RVnc（RealVNC Viewer）本身也是 Viewer，你 App 里「连接 RVNC」会先查
`com.realvnc.viewer.android`；这套页面就是给它做一个**自带虚拟鼠标和全功能键栏**的本机替代。

## 放文件

解压后：

- `start-desktop.sh` → `/sdcard/PocketVM/config/start-desktop.sh`（覆盖前先备份原脚本）
- `vnc-viewer/`（3 个文件）→ `/sdcard/PocketVM/config/vnc-viewer/`

`/sdcard` 通常是 `noexec`，别把可执行文件放那儿，也别用 `./start-desktop.sh`；
用 `bash 脚本` 解释执行即可 —— 你工程里 proot/loader 留在私有目录也是同一个原因。

## 跑起来

在 PocketVM「启动 Linux」的会话里：

```bash
apt update
apt install -y xvfb x11-xserver-utils x11vnc openbox tint2 websockify fonts-dejavu-core xterm
```

（仓库已把国内 https 源、DNS、CA 证书写进安装流程，`apt update` 能真正跑完。）
也可以偷懒：`INSTALL_DEPS=1 bash /sdcard/PocketVM/config/start-desktop.sh`

然后：

```bash
bash /sdcard/PocketVM/config/start-desktop.sh
```

安卓浏览器打开 `http://127.0.0.1:6080/`，点「连接」。

- 脚本会先探测 5900：**如果你原来点 App 里「桌面 / VNC」已经起了 X，就跳过 Xvfb/openbox/x11vnc，只补一个 WebSocket 桥**，不打架。
- 改分辨率：`GEOM=1600x900x24 bash /sdcard/PocketVM/config/start-desktop.sh`
- 换端口：`VNC_PORT=5901 WS_PORT=6081 bash ...`（页面里的 ws 地址是同源推导，改了 WS_PORT 打开对应端口即可）

## 带什么

- 虚拟鼠标：独立触摸板（相对移动）、左/中/右键、滚轮上下、画面轻点直接定位并单击
- 功能键：Esc / Tab / Backspace / Return / Space / Ins / Del / Home / End / PgUp / PgDn / 方向键 / **F1–F12** / PrtSc / Pause / Menu
- 粘滞修饰：Shift / Ctrl / Alt / Meta / Win（点亮后一直按住，再点取消）
- 组合键：Ctrl+C / Ctrl+V / Ctrl+Z / Alt+Tab / Alt+F4 / **Ctrl+Alt+Del** / Win+D / Ctrl+Shift+Esc
- ASCII 文本输入框（回车发送）

## 已知限制（先说清）

1. **只连无密码 VNC**（`x11vnc -nopw`）。RFB 的 VNC Auth 需要 DES 挑战应答，这版没实现；
   遇到要密码的服务端会明确报错让你加 `-nopw` 或改用 RealVNC Viewer。端口全部只绑
   `127.0.0.1`，符合你「先不对外」的边界 —— VNC 本身没有强认证，绝不能裸暴露。
2. 客户端只声明 `Raw / CopyRect / DesktopSize` 编码。回环带宽无限所以够顺；以后真上
   局域网，再加 Tight / ZRLE 和增量压缩才省流量。
3. **中文输入**：RFB KeyEvent 发的是 X11 keysym，中文无法靠软键盘直接上屏，请用容器内
   输入法或剪贴板。ASCII 文本可直接在输入框发。
4. Android 12 的 Phantom Process Killer 会 SIGKILL 后台子进程，长时间用请让 PocketVM
   保持前台。
5. WebSocket 桥依赖 `websockify`；它只做字节转发，不解析 RFB，握手和解码都在 `rfb.js`。

## 文件

| 文件 | 作用 |
|---|---|
| `start-desktop.sh` | 起 X 桌面 / x11vnc / websockify，或复用已有桌面 |
| `vnc-viewer/index.html` | 页面骨架与移动端样式 |
| `vnc-viewer/rfb.js` | 无依赖 RFB 3.8 客户端（握手、Raw 解码、PointerEvent / KeyEvent） |
| `vnc-viewer/app.js` | 触摸板、按键栏、组合键、文本输入 |
