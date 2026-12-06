# Blue-Star Pet

当前版本：**v1.5.0** · [版本说明](docs/releases/v1.5.0.md) · [所有版本](#all-releases)

**本项目完全由 Codex 制作。**

以 Project Moon《脑叶公司》中的异想体「碧蓝新星」为原型，支持 Windows 和 Intel Mac 的同人桌宠。点一下心核，它会发出「新星之声」。环绕心核的小星星也可以用来暂存文件，方便稍后拖到目标文件夹。

> 本桌宠为非官方同人项目，与游戏开发商 Project Moon 无隶属或合作关系。「碧蓝新星」的原作设定，以及本项目引用的《脑叶公司》《废墟图书馆》游戏音频等原作素材，其相关权利归 Project Moon 及相应权利人所有。

**Intel Mac** 可直接[下载 v1.5.0 安装包](https://github.com/LuminousQuill/Blue-Star-Pet/releases/download/v1.5.0/Blue-Star-Pet-macOS-Catalina-Intel.zip)。支持 macOS Catalina 10.15.7，解压后将 `Blue Star Pet.app` 放入「应用程序」。首次打开时，系统可能提示无法验证开发者。详见 [Mac 版使用手册](macos/README.md)。

![碧蓝新星桌宠演示](assets/preview.gif)

## Windows 下载与运行

1. 打开 [最新版本](https://github.com/LuminousQuill/Blue-Star-Pet/releases/latest)，下载 `Blue-Star-Pet-Windows.zip`。
2. 将 ZIP 解压到想要保留桌宠的文件夹，双击 `BlueStar.exe`。
3. 首次启动时，桌宠会出现在桌面右下方。按住左键可拖动它，右键单击可打开「工作指令」。

## 工作指令

右键单击桌宠，选择一项工作。点面板左上角的返回键，可以重新选择指令。

- **本能**　调整音量、桌宠大小和「新星之声范围」，切换「辐射／台座」腿型或「晶体／星空」心核。置顶、自行移动、开机启动和打开回收站也在这里。
- **洞察**　选 5、15、25 分钟，或输入分秒，再点「开始洞察」。关掉面板后计时仍会继续。倒计时结束，心核会释放一次「新星之声」。
- **沟通**　选「请求归还」，桌宠会尝试还原最近吸入的一批文件。成功还原的文件回到原处，并重新聚成一颗小星。**「回归星之怀抱」会清空整个 Windows 回收站，包括其他程序删除的项目。**
- **压迫**　封闭心核，环绕的小星会排成弧线，显示文件名和数量。这时把文件放到心核上即可暂存。再点一下心核，小星便重新入轨。

<p align="center">
  <a href="docs/assets/work-commands.png"><img src="docs/assets/work-commands.png" alt="右键打开的四项工作指令" width="280" align="top"></a>
  <a href="docs/assets/instinct-nova-range.png"><img src="docs/assets/instinct-nova-range.png" alt="完整的本能设置面板，包含新星之声范围、外观和启动选项" width="320" align="top"></a>
</p>

**新星之声**会在点击心核、洞察结束或清空回收站时响起。充满三格后，点击心核或通过「回归星之怀抱」清空回收站，会消耗充能，释放一道能在屏幕边缘回弹的波纹。「本能 → 新星之声范围」可调至 0%–200%，默认 100%。设为 0% 时关闭外扩波纹，音量仍可单独调节。

## 文件暂存与回收

**想稍后把文件移到另一个窗口，就先把它变成小星。** 一颗小星代表一次拖入的一批文件或文件夹，暂存期间文件仍在原处。

1. **存成小星**　从资源管理器拖住文件，在 5 秒内沿同一方向绕心核约两圈，看到「已暂存」再松手。也可以先点「压迫」，直接把文件放到封闭的心核上。
2. **移动文件**　把整颗星拖到目标文件夹，可移动整批文件。只想移动一项，就点开小星，再把该项拖出去。
3. **取消暂存**　点开小星，选「释放」，整批文件都会留在原位置。退出桌宠也会清掉本次暂存记录。

<p align="center">
  <a href="docs/assets/file-orbit.png"><img src="docs/assets/file-orbit.png" alt="桌宠的文件星轨与一颗小星中的文件清单" width="620"></a>
</p>

**想把文件送进回收站，就在心核解封时把文件或小星拖到心核中央松手。** 要撤销这次回收，选「沟通 → 请求归还」。原位置已有同名项目时会跳过该项，也可以从「本能 → 打开回收站」查看和还原。

<details>
<summary>吸收动画和充能怎么计算？</summary>

心核先膨胀，再回弹。幅度取决于这一次成功回收的总大小，从轻到强分为四档。

| 第一档 | 第二档 | 第三档 | 第四档 |
| --- | --- | --- | --- |
| 小于 100 MiB | 100 至不足 500 MiB | 500 MiB 至不足 1 GiB | 1 GiB 及以上 |

每累计 10 分钟充一格，洞察期间按双倍速度累积。每成功回收一个文件，额外增加 1 分钟的充能进度。

</details>

## 夹住窗口

碧蓝新星最多能同时夹住 **三个独立窗口**，每个窗口各占用一组脚。夹住期间，桌宠和窗口一起置顶，自行移动暂停。

### 怎样夹住

- **从文件打开**　把单张图片、一段音频或视频、一个文本文件（如 TXT、JSON、Markdown、CSV）拖到空闲的腿上，看到松手提示后放开。单文件小星也可以这样拖。媒体用默认应用打开，文本优先用支持的默认编辑器打开，也可由系统记事本打开。
- **夹住已打开的窗口**　按住文件夹、查看器、播放器或文本编辑器的标题栏，把窗口的一条边或一个角移到脚尖旁，保持约 **1.5 秒**。青光汇到夹点、四角星亮起时，脚就会扣住窗口。提前移开或松手会取消。

<p align="center">
  <a href="docs/assets/window-grip.png"><img src="docs/assets/window-grip.png" alt="桌宠用脚尖夹住一个独立窗口，图中保留完整的窗口和桌宠" width="720"></a>
</p>

### 夹住以后

- **移动与缩放**　拖动桌宠会带走窗口，拖动窗口也能牵动桌宠。拖动远离夹点的缩放手柄，窗口会从夹点向外展开。
- **松开窗口**　把窗口快速向外甩即可松开，窗口继续打开。也可以把鼠标移近要松开的夹点，在桌宠获得焦点时按 `Esc`。
- **找回小星**　如果窗口是从文件或小星打开的，关闭或最小化它会让文件回到星轨。快速甩脱会让对应的小星消失。直接夹住的现有窗口在松开后不会生成小星。

如果编辑器或查看器复用了已被夹住的窗口，文件会回到星轨。把文件另开为独立窗口，再将窗口边缘移近脚尖即可。

## 从源码构建

在 64 位 Windows 上，构建脚本使用系统 .NET Framework 的 C# 编译器和 WPF 程序集。在仓库根目录打开 PowerShell，运行

```powershell
.\build.ps1
```

构建成功后，仓库根目录会生成 `BlueStar.exe`。桌宠使用的图像、面板和音效已嵌入可执行文件。

## 数据与限制

- 用户设置保存在 Windows/.NET 的本机用户设置目录。Windows 版所需音效均已嵌入 `BlueStar.exe`，解压后即可使用。
- 回收文件、还原文件和清空回收站会实际操作 Windows 回收站。请先阅读上方操作说明。
- 夹持与缩放能力取决于外部查看器；共享标签页或无法识别的窗口可能退回星轨暂存。
- 常驻动画会使用 CPU/GPU。满充能时释放「新星之声」带有桌面折射，图形开销随分辨率和硬件变化。
- 多屏修复已覆盖 150%/125% 缩放场景；现有验收采用窗口像素和 DWM 物理边界，完整副屏截图校验未通过，不把它视为已验证范围。

<a id="all-releases"></a>

## 所有版本

<!-- release-catalog:start -->
最新: [Blue-Star Pet v1.5.0](https://github.com/LuminousQuill/Blue-Star-Pet/releases/tag/v1.5.0)

| 版本 | 发布日期 | 版本说明 |
| --- | --- | --- |
| `v1.5.0` | 2026-12-06 | [查看](https://github.com/LuminousQuill/Blue-Star-Pet/releases/tag/v1.5.0) |
| `v1.3.0` | 2026-11-28 | [查看](https://github.com/LuminousQuill/Blue-Star-Pet/releases/tag/v1.3.0) |
| `v1.2.0` | 2026-11-28 | [查看](https://github.com/LuminousQuill/Blue-Star-Pet/releases/tag/v1.2.0) |
| `v1.1.0` | 2026-11-28 | [查看](https://github.com/LuminousQuill/Blue-Star-Pet/releases/tag/v1.1.0) |
| `v1.0.0` | 2026-11-26 | [查看](https://github.com/LuminousQuill/Blue-Star-Pet/releases/tag/v1.0.0) |

<details>
<summary><strong>下载文件</strong></summary>

### Blue-Star Pet v1.5.0

版本说明: [查看](https://github.com/LuminousQuill/Blue-Star-Pet/releases/tag/v1.5.0)

- [Blue-Star-Pet-macOS-Catalina-Intel.zip](https://github.com/LuminousQuill/Blue-Star-Pet/releases/download/v1.5.0/Blue-Star-Pet-macOS-Catalina-Intel.zip) — 14.8 MB
- [Blue-Star-Pet-Windows.zip](https://github.com/LuminousQuill/Blue-Star-Pet/releases/download/v1.5.0/Blue-Star-Pet-Windows.zip) — 13.9 MB
- [FILE_MANIFEST.md](https://github.com/LuminousQuill/Blue-Star-Pet/releases/download/v1.5.0/FILE_MANIFEST.md) — 705 B
- [release-manifest.json](https://github.com/LuminousQuill/Blue-Star-Pet/releases/download/v1.5.0/release-manifest.json) — 1.2 KB
- [SHA256SUMS.txt](https://github.com/LuminousQuill/Blue-Star-Pet/releases/download/v1.5.0/SHA256SUMS.txt) — 197 B
- [源码 ZIP](https://github.com/LuminousQuill/Blue-Star-Pet/archive/refs/tags/v1.5.0.zip)
- [源码 TAR.GZ](https://github.com/LuminousQuill/Blue-Star-Pet/archive/refs/tags/v1.5.0.tar.gz)

### Blue-Star Pet v1.3.0

版本说明: [查看](https://github.com/LuminousQuill/Blue-Star-Pet/releases/tag/v1.3.0)

- [Blue-Star-Pet-macOS-Catalina-Intel.zip](https://github.com/LuminousQuill/Blue-Star-Pet/releases/download/v1.3.0/Blue-Star-Pet-macOS-Catalina-Intel.zip) — 14.8 MB
- [Blue-Star-Pet-Windows.zip](https://github.com/LuminousQuill/Blue-Star-Pet/releases/download/v1.3.0/Blue-Star-Pet-Windows.zip) — 13.8 MB
- [FILE_MANIFEST.md](https://github.com/LuminousQuill/Blue-Star-Pet/releases/download/v1.3.0/FILE_MANIFEST.md) — 498 B
- [macOS-FILE_MANIFEST.md](https://github.com/LuminousQuill/Blue-Star-Pet/releases/download/v1.3.0/macOS-FILE_MANIFEST.md) — 588 B
- [macOS-release-manifest.json](https://github.com/LuminousQuill/Blue-Star-Pet/releases/download/v1.3.0/macOS-release-manifest.json) — 746 B
- [macOS-SHA256SUMS.txt](https://github.com/LuminousQuill/Blue-Star-Pet/releases/download/v1.3.0/macOS-SHA256SUMS.txt) — 105 B
- [release-manifest.json](https://github.com/LuminousQuill/Blue-Star-Pet/releases/download/v1.3.0/release-manifest.json) — 775 B
- [SHA256SUMS.txt](https://github.com/LuminousQuill/Blue-Star-Pet/releases/download/v1.3.0/SHA256SUMS.txt) — 92 B
- [源码 ZIP](https://github.com/LuminousQuill/Blue-Star-Pet/archive/refs/tags/v1.3.0.zip)
- [源码 TAR.GZ](https://github.com/LuminousQuill/Blue-Star-Pet/archive/refs/tags/v1.3.0.tar.gz)

### Blue-Star Pet v1.2.0

版本说明: [查看](https://github.com/LuminousQuill/Blue-Star-Pet/releases/tag/v1.2.0)

- [Blue-Star-Pet-Windows.zip](https://github.com/LuminousQuill/Blue-Star-Pet/releases/download/v1.2.0/Blue-Star-Pet-Windows.zip) — 13.8 MB
- [FILE_MANIFEST.md](https://github.com/LuminousQuill/Blue-Star-Pet/releases/download/v1.2.0/FILE_MANIFEST.md) — 498 B
- [release-manifest.json](https://github.com/LuminousQuill/Blue-Star-Pet/releases/download/v1.2.0/release-manifest.json) — 775 B
- [SHA256SUMS.txt](https://github.com/LuminousQuill/Blue-Star-Pet/releases/download/v1.2.0/SHA256SUMS.txt) — 92 B
- [源码 ZIP](https://github.com/LuminousQuill/Blue-Star-Pet/archive/refs/tags/v1.2.0.zip)
- [源码 TAR.GZ](https://github.com/LuminousQuill/Blue-Star-Pet/archive/refs/tags/v1.2.0.tar.gz)

### Blue-Star Pet v1.1.0

版本说明: [查看](https://github.com/LuminousQuill/Blue-Star-Pet/releases/tag/v1.1.0)

- [Blue-Star-Pet-Windows.zip](https://github.com/LuminousQuill/Blue-Star-Pet/releases/download/v1.1.0/Blue-Star-Pet-Windows.zip) — 14.1 MB
- [FILE_MANIFEST.md](https://github.com/LuminousQuill/Blue-Star-Pet/releases/download/v1.1.0/FILE_MANIFEST.md) — 498 B
- [release-manifest.json](https://github.com/LuminousQuill/Blue-Star-Pet/releases/download/v1.1.0/release-manifest.json) — 775 B
- [SHA256SUMS.txt](https://github.com/LuminousQuill/Blue-Star-Pet/releases/download/v1.1.0/SHA256SUMS.txt) — 92 B
- [源码 ZIP](https://github.com/LuminousQuill/Blue-Star-Pet/archive/refs/tags/v1.1.0.zip)
- [源码 TAR.GZ](https://github.com/LuminousQuill/Blue-Star-Pet/archive/refs/tags/v1.1.0.tar.gz)

### Blue-Star Pet v1.0.0

版本说明: [查看](https://github.com/LuminousQuill/Blue-Star-Pet/releases/tag/v1.0.0)

- [Blue-Star-Pet-Windows.zip](https://github.com/LuminousQuill/Blue-Star-Pet/releases/download/v1.0.0/Blue-Star-Pet-Windows.zip) — 10.3 MB
- [源码 ZIP](https://github.com/LuminousQuill/Blue-Star-Pet/archive/refs/tags/v1.0.0.zip)
- [源码 TAR.GZ](https://github.com/LuminousQuill/Blue-Star-Pet/archive/refs/tags/v1.0.0.tar.gz)

</details>
<!-- release-catalog:end -->

## 项目与素材声明

本版本保留现有非官方同人声明和原作素材归属说明，详见 [NOTICE.txt](NOTICE.txt)。
