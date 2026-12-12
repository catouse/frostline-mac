<p align="center">
  <img src="Artwork/Frostline.png" width="104" height="104" alt="">
</p>

<h1 align="center">Frostline for macOS</h1>

<p align="center">窗沿上的雪，用指针就能扫开。积得厚了，还可以派出铲雪车。</p>

<p align="center"><a href="https://frostline.catou.se/zh/">官网</a> &nbsp;·&nbsp; <a href="README.md" lang="en">English</a> &nbsp;·&nbsp; <strong>简体中文</strong></p>

<p align="center">
  <a href="https://cdn.jsdelivr.net/gh/catouse/frostline-mac@main/docs/media/frostline.mp4">
    <picture>
      <source media="(prefers-reduced-motion: reduce)" srcset="docs/media/preview-still.webp">
      <img src="docs/media/preview.webp" alt="播放演示。红色铲雪车沿两扇窗口的上沿和桌面底部清扫积雪。">
    </picture>
  </a>
</p>

<p align="center">
  <a href="https://cdn.jsdelivr.net/gh/catouse/frostline-mac@main/docs/media/frostline.mp4">观看 13 秒演示</a> &nbsp;·&nbsp;
  <a href="https://raw.githubusercontent.com/catouse/frostline-mac/main/docs/media/frostline.mp4">下载 MP4（1080p）</a>
</p>

Frostline 是一款原生 Mac 菜单栏应用。雪会积在窗口露出的上沿和每块屏幕的底部。慢慢拖动窗口，积雪会跟着走，跨屏拖动也一样。快速一甩，雪就会飞散。

雪花不会挡住点击。Frostline 离线运行，根据[窗口的位置、大小和前后顺序](Frostline/Application/WindowList.swift)判断雪花的落点，无需截取屏幕画面。

## 快速开始

**[下载 Frostline 1.0](https://github.com/catouse/frostline-mac/releases/download/v1.0.0/Frostline-1.0.0-macOS-arm64.zip)** · Apple 芯片 · macOS 14 或更高版本

解压后，将 `Frostline.app` 移到「应用程序」并打开。此版本采用 ad hoc 签名，未经 Apple 公证。如果 macOS 阻止首次打开，请查看[发布说明](https://github.com/catouse/frostline-mac/releases/tag/v1.0.0)。

如需登录时自动运行，在设置里开启「登录时启动」。

<details>
<summary><strong>用 Xcode 16 或更高版本从源码构建</strong></summary>

```sh
git clone https://github.com/catouse/frostline-mac.git
cd frostline-mac
./Scripts/build.sh
open build/Frostline.app
```

脚本会生成供本机使用的 Release 版应用，采用 ad hoc 签名。也可以用 Xcode 打开 [Frostline.xcodeproj](Frostline.xcodeproj) 构建。

</details>

## 来一场暴风雪

点按**菜单栏里的雪花**打开控制面板，右键点按可以直接选择快捷操作。

1. 点「开启暴风雪」，大雪会持续 22 秒。
2. 用指针快速扫过窗沿，在积雪里划出一道痕迹。
3. 开启定时铲雪时，暴风雪结束 6 秒后，铲雪车就会出动。想留住积雪，可以把「铲雪间隔」设为「仅手动铲雪」，等想清扫时再点「派出铲雪车」。

点「融化积雪」可以清空积雪，让新雪继续落下。想暂停降雪，点「暂歇」，可选 15 分钟、1 小时或至明早 8 点。

## 调整雪景

点齿轮进入「设置」，顶部可以随时切换「跟随系统」「简体中文」或「English」。

| 想要的效果 | 设置方法 |
| --- | --- |
| 雪花缓缓飘落 | 调低「飘落速度」和「风力」。速度可调至原速的 25%–200%，空中的雪花也会立即变速。 |
| 离开电脑时才下雪 | 开启「仅在闲置时降雪」，将「进入闲置前等待」设为 1、2、5 或 10 分钟。 |
| 雪从一扇窗落到另一扇窗 | 开启「下方窗口也积雪」。上方窗沿偶尔会掉下一小块雪，积在下方露出的窗沿上。 |
| 降低耗电 | 把「画质」设为「省电」（30 帧/秒）或「均衡」（60 帧/秒）。默认跟随各屏幕的刷新率。 |

<details>
<summary><strong>细调积雪厚度、窗前飘雪和铲雪间隔</strong></summary>

- **堆积速度**和飘落速度可以分开调。堆积速度设为 10% 时，普通降雪持续一小时，平坦、无遮挡的窗沿上的积雪厚度约为菜单栏的高度。设为 1% 时约需十小时，设为 0% 时停止新增积雪。
- **在窗口前方飘雪**让雪花飘过窗口表面。「窗前雪量」和「窗前堆积速度」可分别设为普通降雪的 0%–100%，默认均为 50%。这项效果和「下方窗口也积雪」可以独立开启，默认均关闭。
- **铲雪间隔**默认为 60 分钟。从「仅手动铲雪」切回定时铲雪时，会重新开始计时。

</details>

## 开发与致谢

Frostline 使用 Swift、AppKit 和 SwiftUI 开发，启动时由 Metal 编译[着色器](Frostline/Rendering/SnowShaders.metal.txt)。演示视频中的窗口是用插画模拟的，雪景由应用的[模拟引擎](Frostline/Simulation/SnowEngine.swift)和 [Metal 渲染器](Frostline/Rendering/SnowRenderer.swift)生成。

运行 `swift test` 可执行核心单元测试。桌面验收步骤、双屏性能数据和积雪厚度测试见[验证与性能记录](docs/verification.zh-CN.md)。

本项目移植自 Yorben Vander Sleyen 的 [Frostline v0.1.0](https://github.com/Yvsleyen00941/Frostline/tree/v0.1.0)。[上游 MIT 许可声明](Frostline/Resources/Upstream-License.txt)随源码和应用一同提供。
