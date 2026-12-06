<p align="center">
  <img src="docs/assets/logo.png" alt="Linkage Logo" width="132" />
</p>

<h1 align="center">Linkage · 连动</h1>

<p align="center">
  <strong>机械直连 · 极简工业桌面时计（macOS 原生 / Web 跨平台预览）</strong><br/>
  <sub>Direct Mechanical-Linkage Desktop Timer &amp; Stopwatch · 20 MB RAM · 0.1% CPU · 3-Channel Studio Mechanical SFX</sub>
</p>

<p align="center">
  <img alt="Platform" src="https://img.shields.io/badge/macOS-14.0%2B%20(Apple%20Silicon)-111317?style=flat-square&logo=apple" />
  <img alt="Memory" src="https://img.shields.io/badge/Memory-20%20MB%20Footprint-FF5A1F?style=flat-square" />
  <img alt="CPU" src="https://img.shields.io/badge/Idle%20CPU-0.1%25-22C55E?style=flat-square" />
  <img alt="Audio" src="https://img.shields.io/badge/SFX-26%20Studio%2048kHz%20WAVs-D4AF68?style=flat-square" />
  <img alt="License" src="https://img.shields.io/badge/License-MIT-3B82F6?style=flat-square" />
</p>

---

**Linkage（连动）** 是一款受 Braun 工业设计与实体重力计时方块启发的**极简桌面机械时计**。  
它的核心理念是 **「机械直连」**——桌面组件上只留表盘本体，没有冗余按钮或悬浮条；鼠标滚轮、触控板与键盘的每一次微操作，都 1:1 映射到表盘内部的齿轮、卡扣、顶部锁销与实录机械音效。

## 6 款工业主题与实时状态一览

<p align="center">
  <img src="docs/assets/themes-showcase.png" alt="Linkage 6款工业主题合并展示图" width="100%" />
</p>

> 内置 **TE-01 黑钛橙**、**NOIR-AU 黑金**、**WALNUT 实木**、**BRAUN-66 铝灰**、**OSC-74 示波绿**、**MONO-00 纯黑白** 六套工业外观，覆盖倒计时（`LOCKED`）、`∞` 正向计时（`COUNT UP`）、顶部锁销暂停（`PINNED`）与实时时钟（`NEUTRAL`）四种核心态。

---

## 核心爽点：三通道实录机械音效（建议戴耳机试听）

声音是 **Linkage** 最核心的触感灵魂之一。所有音效均由 Python 声学合成脚本生成 **26 个 48kHz / 16-bit 独立 WAV 样本**，在 macOS 原生 `AVAudioEngine` / Web Audio 中分三路独立混搭：

- **① 滚轮拨动通道（6 款）**：`麻将闷轴` · `木韵闷轴` · `雨滴石子` · `深木极闷` · `钢琴卡扣` · `原版卡扣`，支持独立开关 **柔和音阶爬升** 与 **48ms 防爆音上限**。
- **② 预设切换 / 到达设定点通道（5 款）**：`弱点终结` · `重物落桌` · `落桌和弦` · `机械重扣` · `钢琴卡扣`，滚到预设位时干脆落锁并重置音阶。
- **③ 计时结束响铃通道（4 款）**：`颂钵铜铃` · `轻叩桌面` · `暖木三音` · `仪器双鸣`。
- **滚动即出声**：声音永远忠实跟随滚轮与触控板本身的转动——即使当前处于运行锁定态或预设卡扣 0.2s 阻尼期内，拨动滚轮依然保持清脆的机械拨齿声，并配合触控板 Force Touch 震动反馈。

> 🎧 **音效实录试听（9.6s 连续演示）**：`麻将闷轴爬升 → 弱点终结` · `雨滴石子 → 重物落桌` · `木韵闷轴 → 落桌和弦` · `顶部锁销按下/弹起` · `颂钵铜铃`  
> 点击查看 / 播放音频演示视频 👉 **[docs/assets/sound-demo.mp4](docs/assets/sound-demo.mp4)**（GitHub 页面上传后可直接内联播放声音）

<p align="center">
  <img src="docs/assets/hero.png" alt="Linkage 主界面与三通道音色控制台" width="100%" />
</p>

---

## 基础与进阶操作速查（完整说明见 [使用说明书](docs/USER_GUIDE.md)）

| 操作 | 触发方式 | 效果 |
| :--- | :--- | :--- |
| **暂停 / 继续** | **单击表盘圆心** / **单击顶部插销** / 按 `Space` | 顶部机械锁销缩进机身锁死暂停（`PINNED`），再点一次弹起继续 |
| **取消计时切回时钟** | **双击表盘圆心** | 立即取消当前计时并切回实时时钟（4 秒内按 `Esc` / `Cmd+Z` 可撤销） |
| **滚轮 / 触控板调时** | 在表盘上滚动（`01–60` 分） | 鼠标滚轮 1 格 = 1 分钟；触控板 1:1 丝滑跟手；松手停顿 0.5s 后自动划弧锁入运行 |
| **正向计时（`∞`）** | 滚过 `60` 再多拨一格 **或** 自定义某边为 `0` / `∞` | 进入 `∞` 正向秒表，从 `00:00` 向上计时（超 1 小时显示 `HH:MM`） |
| **跨预设快跳** | `Shift` + 鼠标滚轮 | 直接在 4 个预设与 `∞` 之间逐档跳转 |
| **四边预设直达** | 点击表盘四边数字（默认 `05 / 15 / 30 / 60`） | 待机/暂停时**单击即启**；运行中防误触**需双击确认**（单点仅微颤回弹） |
| **键盘盲操** | 点击聚焦表盘后按 `1–4` / `↑ ↓` / `Space` / `Esc` | `1–4` 按从小到大对应 4 个预设（`∞` 永远在最大档）；`Esc` / `Cmd+Z` 撤销 |
| **拖动摆位** | 按住表盘任意处拖动 | 自由贴合桌面角落，松手带轻微落桌反馈并记住位置 |
| **切换层与设置** | 点击顶部菜单栏时间（如 `● 14:59`）或右键表盘 | 随时切换**桌面组件层 / 置顶悬浮层**、主题、三通道音色与自定义 4 边时间 |

---

## 原生级轻量性能（macOS 实测）

通过 **Wallpaper 级桌面遮挡自动停绘** + **动静双频刷新（120Hz ↔ 1Hz）** + **弹窗懒加载** + **音频引擎空闲 3 秒自动休眠**：

- **物理内存（`phys_footprint`）**：常驻仅 **~20 MB**（GPU 图形内存低至 ~1.1 MB）
- **后台 CPU 占用**：**~0.1%**
- **桌面遮挡停绘**：处于「桌面组件层」且被工作窗口盖住或进入全屏应用时，桌面表盘自动停止渲染（0 重绘），**仅顶部菜单栏保持秒级走表与准点响铃**，露出桌面瞬间同步最新时间。
- **纯顶栏原生浮窗**：菜单栏面板采用非激活 `.popover` 毛玻璃浮窗，展开时不抢占左上角当前应用焦点，关闭即释放视图内存。

---

## 安装与运行

### 1. macOS 原生应用（Apple Silicon / macOS 14+）

方式一：直接从 GitHub **Releases** 下载 `Linkage.app` 拖入「应用程序」文件夹即可使用。  
方式二：本地从源码一键编译打包（仅需 Xcode Command Line Tools，无需完整 Xcode）：

```bash
git clone https://github.com/<your-username>/linkage-timer.git
cd linkage-timer

# 1. 运行核心状态机单元测试（51 项断言）
swift run --disable-sandbox --package-path macos LinkageCoreTests

# 2. 编译 Release 并打包签名 macos/dist/Linkage.app
bash macos/scripts/build_app.sh

# 3. 启动桌面组件
open macos/dist/Linkage.app
```

### 2. Web / Windows 跨平台预览版

仓库根目录保留了与 macOS 原生功能 1:1 同步的纯 HTML/CSS/JS 版本，方便直接在任意系统（含 Windows）浏览器体验，也为后续 Windows 原生/桌面端移植保留完整资产：

```bash
python3 -m http.server 8765
# 浏览器打开 http://127.0.0.1:8765
```

---

## 目录结构

```text
.
├── macos/                        # macOS 原生 Swift + AppKit + SwiftUI 工程
│   ├── Sources/LinkageCore/      # 跨界面纯物理与计时状态机（TimerEngine / Models）
│   ├── Sources/LinkageApp/       # 透明 NSPanel、表盘视图、顶栏毛玻璃浮窗、CoreAudio 引擎
│   ├── Tests/LinkageCoreTests/   # 51 项核心物理/计时/节能/音效断言单测
│   ├── Resources/AppIcon.icns    # 原生多分辨率 macOS 应用图标
│   └── scripts/build_app.sh      # Release 编译、打包 WAV 与签名脚本
├── audio/
│   ├── generate_sfx.py           # 48kHz 16-bit 机械音效合成脚本
│   └── sfx/                      # 26 个预生成 studio WAV 音频资产
├── index.html                    # Web / Windows 兼容版本入口
├── styles/                       # 6 套工业主题变量与极简样式（themes.css / main.css）
├── js/                           # Web 同步状态机与音频引擎（app.js / audio.js / sfx-bank.js）
└── docs/
    ├── USER_GUIDE.md             # 完整中文使用说明书
    └── assets/                   # Logo、主图、6 款主题合并图与音效演示视频
```

## License

[MIT License](LICENSE)
