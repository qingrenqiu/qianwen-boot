# 千问开屏动画（QianwenBoot）0.2.0 · 脚本版

给 Windows 版千问桌面客户端播放自定义开屏动画的启动器。参考 26.128.1 的 Dragon Codex Boot 架构，针对千问（`QianwenApp\qianwen.exe`）与随附视频重新实现。

**0.2.0 起不再使用未签名的 exe**：全部逻辑由系统自带、微软签名的 Windows PowerShell 5.1 承载（`QianwenBoot.ps1`），入口与登录监听均由系统脚本宿主 wscript 隐藏启动（`run-hidden.vbs`）。因此不会再触发 SmartScreen「发布者未知」拦截；启动失败时静默回退为直接打开千问，不弹任何错误对话框。旧版 `QianwenBoot.exe` 与 `src/`、`scripts/build.ps1` 仅作历史参考，已弃用。

**无控制台窗口**：入口快捷方式指向 `wscript.exe run-hidden.vbs`（wscript 自身无控制台），主脚本启动时还会立即隐藏任何继承到的控制台窗口（`GetConsoleWindow` + `ShowWindow`），双保险避免 Windows 终端接管产生空窗口。动画窗口本身是无边框 WPF 窗口，播完/跳过后进程自动退出，不留后台残留。

## 三项要求的实现方式

1. **仅在千问进程未运行时的第一次打开播放**
   - 登录监听器（`-Watch`）把启动时已存在的千问进程记为基线；只有当前千问进程**全部**为基线之外的新进程（真正冷启动）才触发播放。千问已在运行（含托盘/后台）时，重新打开窗口、新建窗口、渲染进程更替都不会播放。
   - 从接管后的「千问」图标启动时同样判定：千问进程已存在则直接唤起千问，不播动画；未运行则先拉起千问，等其窗口出现且尺寸稳定后按客户区起播（消除旧版先满屏再缩窗的闪变）。
   - 每次冷启动只播放一次；播放期间千问窗口被关闭或最小化，动画立即收尾。
   - **入口自愈与兜底**：监听器发现入口快捷方式被千问更新还原时，会自动重新接管并补装登录监听启动项。直接运行官方程序时，监听器也能检测冷启动。若快捷方式已启动播放器，监听器会跳过本次播放。
2. **跳过**
   - 播放窗口右上角常驻「跳过 Esc」按钮；按 `Esc`、点击按钮或在画面任意处点击鼠标左键都会跳过（短淡出后进入千问）。
3. **适配任意窗口大小**
   - **保留最大化状态**。监听器记录千问聊天主窗口的 Windows 最大化标志（`IsZoomed`），手动还原到普通窗口也会更新记录。设置窗口和内置浏览器不会覆盖记录。
   - 冷启动时，如果上次为最大化，且千问恢复成外框贴合工作区或屏幕、仍带普通边框的窗口，插件会在起播前请求千问最大化一次。没有历史记录时，仅对外框向右、向下各多出 1–2 像素的取整情形尝试恢复。普通小窗口、已还原的会话、热启动和预览不触发恢复。
   - 真实最大化时动画从第一帧铺满所在屏幕。普通窗口按客户区播放并随窗口移动、缩放。播放中全屏状态连续变化 1 秒后切换跟随方式。动画保持置顶，焦点留给千问，播放结束或跳过时都不再调整窗口大小。
   - 视频按原始 16:9 比例 `Uniform` 适配，不拉伸变形；窗口比例不同时，留边区域以同一画面的放大模糊版（氛围延伸）填充，颜色随视频内容连续过渡。
   - 冷启动起播前会等待千问窗口尺寸连续 1.0 秒不变，避开启动瞬间的默认尺寸；参考尺寸（1920×1080 物理像素）工作区等比居中仅用于无客户窗口的兜底场景。

## 目录结构

```text
QianwenBoot.ps1          主脚本（Windows PowerShell 5.1，系统自带宿主）
Installation.cmd         一键安装入口（探测千问、装监听、接管快捷方式）
Installation Guide.md    面向其他用户的安装教程
run-hidden.vbs           隐藏控制台启动辅助（wscript，透传参数）
launcher.json            配置（进程匹配、等待节点、音量、淡出时长等）
media/startup.mp4        开屏视频（Qwen开屏动画-界面收尾版.mp4 的副本）
scripts/                 导入视频、监听安装、入口接管脚本（*2.ps1 为当前版本）
logs/                    运行日志（launcher.log / watcher.log）
.integration/            快捷方式备份、安装记录与 client-state.json 主窗口最大化记录（本机生成，不随包分发）
Restore-Original-Entrypoints.cmd   恢复被替换的千问快捷方式
Remove-Watcher.cmd                 停止监听并移除登录启动项
```

## 使用

- **给别人安装**：把整个文件夹发给对方（或从仓库下载），对方双击 `Installation.cmd` 即可——自动探测本机千问位置、装登录监听、接管千问快捷方式；逐步说明见随包 `Installation Guide.md`。
- 从接管后的「千问」图标（桌面/开始菜单/快速启动）启动即可；图标外观不变。
- 监听器已装入当前用户启动文件夹（`千问开屏动画.lnk` → `run-hidden.vbs -Watch`），登录后自动运行，从任意入口冷启动千问都会播放动画。
- **千问正在运行时预览动画**（不影响千问进程）：
  ```powershell
  powershell -NoProfile -ExecutionPolicy Bypass -File .\QianwenBoot.ps1 -Preview
  ```
- 停止本次监听：`powershell -NoProfile -ExecutionPolicy Bypass -File .\QianwenBoot.ps1 -StopWatching`；彻底移除登录监听：双击 `Remove-Watcher.cmd`。
- 恢复原始千问快捷方式：双击 `Restore-Original-Entrypoints.cmd`（只恢复仍与安装记录哈希相符的入口，用户改过的保留）。
- 每次启动通过命令行 `-ExecutionPolicy Bypass` 放行本脚本，不修改系统执行策略。

## 配置说明（launcher.json）

| 字段 | 含义 |
| --- | --- |
| `Video` | 视频路径，相对主脚本目录 |
| `AppLaunch` / `AppArguments` | 千问可执行文件路径与启动参数（也支持 `shell:AppsFolder\包族名!应用ID`）；安装时若路径在本机不存在会自动探测并回写 |
| `ProcessNames` / `ProcessPathContains` | 千问进程名与路径过滤，区分同名进程 |
| `ExcludePathContains` | 排除更新器、代理、临时目录等非主程序进程 |
| `HoldAt` | 千问窗口未就绪时视频暂停等待的秒数（本视频 15 秒，默认 13.5） |
| `MaxWaitSeconds` | 等待预算，超过 `MaxWaitSeconds+20` 秒墙钟时间强制收尾 |
| `Volume` | 0–1 音量 |
| `EndFadeSeconds` / `SkipFadeSeconds` | 自然结束/跳过时的淡出时长 |
| `PlayerWidth` / `PlayerHeight` | 千问窗口出现前的参考播放尺寸（物理像素） |
| `FollowClientWindow` | 是否跟随千问窗口位置大小，默认 `true` |

## 换成自己的视频

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\Import-Animation.ps1 -VideoPath "D:\Animations\startup.mp4"
```

脚本复制视频到 `media/startup.mp4` 并校验哈希，旧视频自动备份。换视频后按片长调整 `HoldAt`。

## 自检

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\QianwenBoot.ps1 -SelfTest
```

无窗口检查冷启动判定状态机，结果写入 `qa/self-test-ps.json`。

## 已知限制

- 入口接管只覆盖可识别且可写的 `.lnk` 快捷方式（桌面、开始菜单、快速启动/任务栏目录）；任务栏固定缓存可能需要取消固定后重新固定。直接运行官方 exe、协议链接、第三方内部调用不拦截。
- 「窗口可见、可响应且稳定」是启发式判断，不是千问官方的内容就绪事件。
- 视频为 16:9，窗口比例不同时会留边；动画结尾的界面画面与真实界面可能不完全一致，收尾采用短淡出交接。
- 播放依赖 Windows 自带媒体能力（H.264/AAC）；缺少媒体组件的系统（如 Windows N）可能无法播放。
- 日志只记录步骤与错误，不保存聊天正文或画面，无网络遥测。
