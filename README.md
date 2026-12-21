# BiliDownloader — macOS 原生客户端 & 命令行全能导出工具

[![Release](https://img.shields.io/github/v/release/JINHUILYU/bilibili-downloader?color=fb7299&label=Release)](https://github.com/JINHUILYU/bilibili-downloader/releases)
[![Platform](https://img.shields.io/badge/macOS-14.0%2B%20(Apple%20Silicon%20%2F%20Intel)-blue)](https://github.com/JINHUILYU/bilibili-downloader/releases)
[![Python](https://img.shields.io/badge/Python-3.10%2B-3776AB)](./pyproject.toml)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](./LICENSE)

**BiliDownloader v2.0** 是一款专为 macOS 打造的 **Bilibili 全能媒体下载与多格式导出软件**（同时保留并增强了跨平台 Python CLI）。采用 **原生 SwiftUI 桌面界面 + 独立内置 Python 下载引擎** 架构，开箱即用，支持将指定 B 站链接一键导出为高清视频、无损/高码率音频、ASS 滚动弹幕、SRT 字幕、高清封面与元数据归档。

---

## 核心特性

### 1. 原生 macOS 桌面体验 (`BiliDownloader.app`)
- **开箱即用独立引擎**：App 内已封装完整 `bili-engine` 与 `yt-dlp` 运行时，用户无需手动配置 Python 环境；自动识别 Homebrew / 系统路径下的 `FFmpeg`。
- **全格式链接智能识别**：支持标准 `bilibili.com` 链接、`m.bilibili.com` 移动端链接、`b23.tv` / `bili2233.cn` 短链、**手机 App 整段分享口令自动提取**、番剧 `ep/ss` 链接，或直接输入裸 `BV` / `av` 号，同时支持网址拖拽与剪贴板自动检测。
- **内置手机 B 站扫码登录**：无需折腾浏览器「完全磁盘访问权限」，直接在软件内使用手机哔哩哔哩 App 扫码即可解锁 **1080P 高码率 / 1080P60 / 4K 超清画质** 并有效规避 HTTP `412` 风控拦截（亦支持读取 Chrome / Safari / Arc / Edge / Firefox Cookie 或自定义 `cookies.txt`）。
- **可视化多 P 选集与批量队列**：针对百集教程或合集提供分 P 搜索、全选、反选、区间勾选；支持多链接批量导入、1~4 并发下载调度、实时网速与剩余时间展示、历史归档以及 **macOS 顶部状态栏 (MenuBar) 一键快捷下载**。

### 2. 七大导出模态

| 导出模式 | 支持格式与规格 | 亮点说明 |
| :--- | :--- | :--- |
| **视频导出** | `MP4` / `MKV` / `MOV` / `WebM`<br>4K (`2160P`) · 2K (`1440P`) · `1080P` · `720P` · `480P` · `360P` | 支持 `H.264`（macOS QuickTime & Final Cut Pro 最佳兼容）、`HEVC`、`AV1` 编码偏好，自动注入 `+faststart` 并可选内嵌封面、元数据、同步导出弹幕与字幕 |
| **纯音频导出** | `FLAC` (无损) / `WAV` (无损) / `MP3` / `M4A` / `AAC` / `OPUS` | 最高 `320 kbps` 或无损提取；自动将 WebP 封面转为 JPG 并嵌入专辑封面与 UP 主艺术家标签，完美适配 Apple Music |
| **纯画面无声流** | `MP4` / `MKV` / `MOV` / `WebM` | 仅下载纯净无声视频轨道，方便视频剪辑师提取画面素材 |
| **弹幕文件导出** | `.ass` 滚动弹幕字幕 / `.xml` 原始弹幕 | 内置轨道碰撞检测算法，支持滚动、顶部、底部彩色弹幕转换，拖入 IINA / VLC 即可离线看弹幕 |
| **CC / AI 字幕** | `.srt` 标准外挂字幕 | 自动抓取 B 站视频自带 CC 或 AI 字幕并转换为标准时间轴 `.srt` |
| **高清封面提取** | `.jpg` / `.png` / `.webp` 原图 | 一键保存视频高清无压缩封面原图 |
| **视频信息归档** | `.info.md` + `.info.json` | 导出标题、UP主、播放/点赞/投币/收藏统计、简介与完整分 P 目录 |

---

## macOS 客户端安装说明

1. 前往 [**GitHub Releases**](https://github.com/JINHUILYU/bilibili-downloader/releases) 下载最新版本的 `BiliDownloader-v2.0.0-macOS-arm64.dmg`。
2. 双击打开 `.dmg`，将 **`BiliDownloader.app`** 拖入 **`Applications`（应用程序）** 文件夹。
3. 推荐通过 Homebrew 安装 `FFmpeg` 以启用 1080P+/4K 音视频合并与无损音频转码：
   ```bash
   brew install ffmpeg
   ```
4. 若首次打开未公证的开源应用时 macOS 提示安全拦截，可在终端执行一次解除隔离属性命令后正常启动：
   ```bash
   xattr -cr /Applications/BiliDownloader.app
   ```

---

## 命令行工具 (CLI) 快速开始

除了 macOS 图形客户端外，本项目提供功能完整的 `bili_cli.py` 命令行工具：

```bash
# 1. 创建虚拟环境并安装依赖（推荐使用 uv）
uv venv
source .venv/bin/activate
uv pip install -r requirements.txt

# 2. 环境自检（检查 Python、yt-dlp、FFmpeg 与登录态）
python3 bili_cli.py doctor

# 3. 查询视频/番剧详细信息（支持裸 BV 号、分享口令或完整链接）
python3 bili_cli.py info "BV1HcQxBuEBp"
python3 bili_cli.py info "【分享】 https://b23.tv/xxxxxx" --json

# 4. 下载 4K / 1080P 视频（指定 H.264 编码 + 内嵌封面 + 同步导出 ASS 弹幕）
python3 bili_cli.py download-video "https://www.bilibili.com/video/BV1HcQxBuEBp" \
  --quality 1080 --format mp4 --codec h264 --embed-thumbnail --danmaku

# 5. 多 P 视频按指定集数区间下载（如仅下载第 1、3 及 5~8 集）
python3 bili_cli.py download-video "https://www.bilibili.com/video/BV1Dk4y1j7oj" \
  --parts "1,3,5-8" --quality 1080

# 6. 导出无损 FLAC 或 320kbps MP3 音频并嵌入封面与元数据
python3 bili_cli.py download-audio "BV1HcQxBuEBp" \
  --audio-format flac --embed-thumbnail --embed-metadata

# 7. 单独导出 ASS 弹幕 / 高清封面 / SRT 字幕 / Markdown 归档
python3 bili_cli.py export "BV1HcQxBuEBp" --mode danmaku --output downloads/danmaku
python3 bili_cli.py export "BV1HcQxBuEBp" --mode cover --output downloads/covers
python3 bili_cli.py export "BV1HcQxBuEBp" --mode metadata --output downloads/meta
```

---

## 从源码构建 macOS App 与 DMG

环境要求：macOS 14.0+、Swift 5.10+（Command Line Tools 或 Xcode）、Python 3.10+（推荐配合 `uv`）。

```bash
# 一键冻结内置引擎、生成 AppIcon.icns、编译 SwiftUI 客户端并打包签名 .app / .dmg / .zip
bash scripts/build_macos_app.sh
```

构建产物位于 `dist/` 目录：
- `dist/BiliDownloader.app`
- `dist/BiliDownloader-v2.0.0-macOS-arm64.dmg`
- `dist/BiliDownloader-v2.0.0-macOS-arm64.zip`
- `dist/SHA256SUMS.txt`

---

## 项目架构与测试

```text
bilibili-downloader/
├── bili_downloader/           # Python 模块化核心引擎
│   ├── api.py                 # B 站视频 (UGC) 与番剧 (PGC) 详情及字幕轨道接口
│   ├── auth.py                # 扫码登录、账号状态校验与 Cookie 管理
│   ├── danmaku.py             # 实时弹幕拉取、防重叠 ASS 转换与字幕 SRT 转换
│   ├── exporter.py            # 多模态导出管线、编码回退选择器与 JSONL 进度流
│   ├── system.py              # macOS FFmpeg 自动寻址与环境自检 (Doctor)
│   └── url_utils.py           # 分享口令提取、短链缓存解析、分P区间语法解析
├── bili_cli.py                # CLI 命令行入口与 GUI 进程间通信桥接入口
├── macos/                     # 原生 SwiftUI macOS 桌面应用 (Swift Package)
│   ├── Package.swift
│   ├── Resources/Info.plist
│   └── Sources/BiliDownloaderApp/
├── scripts/
│   ├── generate_app_icon.swift # CoreGraphics 矢量绘制高清 Retina AppIcon.icns
│   └── build_macos_app.sh      # 一键构建、代码签名与 DMG/ZIP 打包脚本
└── tests/
    └── test_bili_cli.py        # 单元测试套件
```

运行全量单元测试：

```bash
python3 -m unittest discover -s tests -p "test_*.py" -v
```

---

## 合规声明

本软件仅供个人学习、研究以及下载您拥有合法访问与离线保存权限的内容使用，请遵守哔哩哔哩平台服务协议与相关版权法律法规，切勿用于任何商业侵权用途。
