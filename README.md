<p align="center">
  <img src="docs/assets/logo.png" alt="Linkage Logo" width="128" />
</p>

<h1 align="center">Linkage · 连动</h1>

<p align="center">
  <strong>极简工业桌面机械时计（macOS 原生 / Web 预览）</strong><br/>
  <sub>Direct Mechanical-Linkage Desktop Timer &amp; Stopwatch</sub>
</p>

<p align="center">
  <img alt="macOS" src="https://img.shields.io/badge/macOS-14.0%2B%20(Apple%20Silicon)-111317?style=flat-square&logo=apple" />
  <img alt="Web" src="https://img.shields.io/badge/Web%20Preview-HTML%20%2F%20CSS%20%2F%20JS-334155?style=flat-square" />
  <img alt="License" src="https://img.shields.io/badge/License-MIT-3B82F6?style=flat-square" />
</p>

---

受 Braun 工业设计与实体重力计时方块启发，桌面组件只保留纯表盘本体，将鼠标滚轮、触控板、键盘与实录机械音效直接连动。

## 外观一览（6 款工业主题）

<p align="center">
  <img src="docs/assets/themes-showcase.png" alt="Linkage 6款工业主题合并展示图" width="100%" />
</p>

## 交互与音效演示（60fps 声画同步）

实录表盘滚轮拨齿、内圈点击光环、顶部锁销暂停、90° 旋转切黑金主题、`60 → ∞` 正向计时与结束响铃：

<p align="center">
  <video src="docs/assets/sound-demo.mp4" controls preload="metadata" width="100%"></video>
</p>

> 如当前 Markdown 预览不支持内嵌 `<video>`，可直接点击播放 👉 **[docs/assets/sound-demo.mp4](docs/assets/sound-demo.mp4)**（建议开启声音）。

## 核心特性

- **极低内存与功耗（实测常驻 ~20 MB 内存 / ~0.1% CPU）**
  - 桌面组件模式下，被工作窗口遮挡或进入全屏应用时**自动停止表盘渲染（0 重绘）**，仅顶部菜单栏保持秒级走表与准点响铃。
  - 交互动画时全速 **120Hz**，静止自动降频 **1Hz**；菜单栏弹窗关闭即释放内存；音频引擎无声 3 秒自动休眠。
- **机械直连交互**
  - 桌面本体极简无底栏，鼠标滚轮按格（1 格 = 1 分钟）、触控板 1:1 跟手并带 Force Touch 震动。
  - 支持倒计时（`01–60` 分）、`60 → ∞` 正向计时、顶部锁销缩进暂停（零穿模）与实时时钟。
- **三通道实录机械音效**
  - 内置 26 个 48kHz WAV 样本：滚轮拨动（6 款，含麻将闷轴/木韵/雨滴等 + 柔和音阶开关）、预设落锁（5 款）、结束响铃（4 款）自由混搭，锁定态滚动依然出声。
- **双端同步**
  - macOS 原生 Swift / AppKit 应用（非激活原生毛玻璃顶栏浮窗，支持桌面层 / 悬浮层一键切换）；根目录保留 1:1 同步的 Web 版本供 Windows / 浏览器直接体验。

## 基础操作速查

完整说明与参数详解见 👉 **[中文使用说明书（docs/USER_GUIDE.md）](docs/USER_GUIDE.md)**

| 操作 | 方式 | 说明 |
| :--- | :--- | :--- |
| **暂停 / 继续** | 单击表盘圆心 / 顶部插销 / `Space` | 锁销缩进机身暂停（`PINNED`），再点弹起继续 |
| **取消并切回时钟** | 双击表盘圆心 | 立即切回实时时钟，4 秒内按 `Esc` / `Cmd+Z` 可撤销 |
| **滚轮 / 触控板调时** | 在表盘上直接滚动 | 调整 `01–60` 分，松手停顿 0.5s 后划弧自动开始 |
| **正向计时（`∞`）** | 滚过 `60` 再拨一格，或将某边设为 `0`/`∞` | 从 `00:00` 向上计时（超 1 小时显示 `HH:MM`） |
| **四边预设切换** | 点击表盘四边数字（默认 `05/15/30/60`） | 待机/暂停单击直启；运行中防误触需**双击** |
| **键盘盲操** | 点击表盘聚焦后按 `1–4` / `↑ ↓` / `Esc` | `1–4` 对应 4 个预设（`∞` 永远在最大档）；`Shift + 滚轮` 跨预设跳档 |
| **顶栏控制中心** | 点击菜单栏时间（如 `● 14:59`）或右键表盘 | 切换桌面层/悬浮层、6 款主题、三通道音色与自定义 4 边预设 |

## 原生顶栏控制中心（浅色 / 深色完整设置项）

<p align="center">
  <img src="docs/assets/preferences-macos.png" alt="Linkage macOS 原生顶栏完整设置页（浅色与深色模式）" width="100%" />
</p>

## 安装与运行

### macOS 原生版（macOS 14.0+ / Apple Silicon）

从 Releases 下载 `Linkage.app`，或本地编译打包（仅需 Xcode Command Line Tools）：

```bash
git clone https://github.com/<your-username>/linkage-timer.git
cd linkage-timer

swift run --disable-sandbox --package-path macos LinkageCoreTests   # 运行 51 项核心单测
bash macos/scripts/build_app.sh                                     # 编译并签名 macos/dist/Linkage.app
open macos/dist/Linkage.app
```

### Web / Windows 预览版

```bash
python3 -m http.server 8765
# 浏览器打开 http://127.0.0.1:8765
```

## License

[MIT License](LICENSE)
