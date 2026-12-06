# 碧蓝新星桌宠 · 开发约定

本文件适用于整个仓库。Windows 使用 C#、.NET Framework 和 WPF，Mac 使用 Objective-C 和 AppKit，面向 Intel Mac，最低系统版本为 macOS Catalina 10.15.7。用户可见行为以 [项目说明](README.md) 和 [Mac 使用手册](macos/README.md) 为基准。改共享功能时，先确认涉及哪一端。

## 工作方式

- 动手前看 `git status --short --branch`，说明影响实现的假设，并给出可观察的验收条件。修复问题时优先用用户描述的操作复现。涉及发行版时从对应的 ZIP 开始验证。
- 沿用现有入口，针对请求做最小改动。保留已有的未提交工作、用户素材及其他项目的文件。只有任务确实需要多路协作时才拆分。分派时按用户约定使用 `gpt-6.2-sol`，由主对话集成验收。
- 重启桌宠会清掉本次会话的暂存小星并松开窗口。用户在用时，优先用独立构建目录和测试进程验证。切换正在运行的版本前确认本次授权。

## 从哪里改

| 功能 | Windows | macOS |
| --- | --- | --- |
| 生命周期、拖拽、充能、洞察 | [PetWindow.cs](src/PetWindow.cs) | [PetController.m](macos/PetController.m) |
| 角色绘制、腿型与待机动作 | [PetArt.cs](src/PetArt.cs)、[LegRig.cs](src/LegRig.cs)、[LegLayouts.cs](src/LegLayouts.cs)、[IdleMotion.cs](src/IdleMotion.cs) | [PetView.m](macos/PetView.m) |
| 工作指令与设置 | [Controls.cs](src/Controls.cs)、[Panel.xaml](src/Panel.xaml) | [WorkPanel.m](macos/WorkPanel.m) |
| 文件暂存、移动与回收 | [PetFileDrag.cs](src/PetFileDrag.cs)、[OrbitShelf.cs](src/OrbitShelf.cs)、[RecycleBin.cs](src/RecycleBin.cs) | [OrbitShelf.m](macos/OrbitShelf.m)、[FileOffering.m](macos/FileOffering.m) |
| 夹住窗口与双向牵引 | [PetReference.cs](src/PetReference.cs)、[ReferenceTether.cs](src/ReferenceTether.cs) | [ReferenceTether.m](macos/ReferenceTether.m) |
| 音频 | [PetAudio.cs](src/PetAudio.cs) 调度音轨，[PcmPlayback.cs](src/PcmPlayback.cs) 使用 DirectSound 从内存播放内嵌 PCM | [PetController.m](macos/PetController.m) 从应用包资源加载 `NSSound` |

## 修改时保留的交互

- **名称与工作盘。** 玩家可见文本统一用「新星之声」和「夹住窗口」。需要区分演出强度时，写明「洞察结束」「点击心核」或「满充能时」等触发条件。右键首屏为四色 2×2 工作指令盘，每格显示图标和本能、洞察、沟通、压迫之一。
- **美术与运动。** 保持精致平涂 2D、深浅分层的腿、青蓝发光的心核边缘。改腿部动作时同时检查「辐射」与「台座」，尤其看台座上方交叉护心的脚、腿根遮挡和窗口边缘裁切。拖动时窗口逐步追赶鼠标，脚尖余摆取身体实际速度。分别验证按住停稳和松手滑行。洞察期间保留基础浮动与心核闪烁，暂停自发演出和自行移动。
- **文件星轨。** 一批文件对应一颗星，暂存只记录原路径。「释放」取消暂存。拖到目标文件夹执行移动。回收、归还和星轨反馈以每个文件的实际结果为准，部分失败或同名冲突时保留可重试的项目。归还用临时样例验证。清空回收站会影响其他程序删除的文件，该路径用隔离账户或测试替身验收。
- **夹住窗口。** 最多三个独立窗口，各自占用不同的脚。拖动已打开窗口靠近脚尖约 1.5 秒才吸附。单个受支持文件可直接放到腿上。快速甩脱会让关联小星消失。关闭或最小化从文件打开的参照时，文件回到星轨。

## 构建与验收

从仓库根目录运行。Windows 使用系统自带的 .NET Framework 编译器，脚本输出 `BlueStar.exe` 并嵌入资源。

```powershell
.\build.ps1
```

在装有 Xcode 命令行工具和 macOS SDK 的 Mac 上构建，并验证刚生成的安装包。

```sh
bash macos/build.sh
bash macos/verify.sh macos/build/Blue-Star-Pet-macOS-Catalina-Intel.zip
```

按改动选择验收场景。

- **动画或拖拽**用实际桌宠尺寸观察慢拖、快拖后按住、斜拖反向、松手后立刻移开鼠标。目标是 60 Hz 下连续运动。涉及帧率时报告实际测量。改波纹坐标时，在副屏及不同 DPI 下对照首帧波心和心核。
- **文件或夹窗**用临时样例测成功、取消和同名冲突。夹窗改动覆盖三窗同时存在、拖动、缩放和甩脱，留意抖动及高频闪烁。
- **声音**从解压后的发行包验证。「本能」里重新开启互动音效会播放提示音。点心核另测蓄力与发波两段。遇到静音，分开核对资源、桌宠音量、Windows 应用会话电平及实际输出设备。
- **文档或发布**核对相对链接、正式名称和完整实机截图。发布时按 [.github/release-spec.json](.github/release-spec.json) 核对两端版本、下载文件与校验值。ZIP 和可执行文件作为发行附件。推送和发布以用户当次授权为准。

交付时写清测试的平台、场景和结果。涉及 Catalina 兼容性时，区分部署目标、SDK 检查和实际运行的系统版本。
