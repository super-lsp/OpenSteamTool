# OpenSteamTool 中文傻瓜管理器 · 图形界面版

不需要打开 Fluent-Steam-Lua，也不需要记 PowerShell 命令。解压后双击 `一键管理OpenSteamTool.cmd`，默认打开深色中文桌面界面：日常用**一个主开关**控制使用或暂停，修复、补齐适配数据放次级位置，彻底卸载单独作为破坏性操作。原来的数字菜单保留在 `命令行版.cmd`，所有实际修改仍由同一套已审计的 `OpenSteamTool-Manager.ps1` 执行。

![OpenSteamTool 图形管理器](validation_logs/ost-gui-enabled-after-install.png)

## 下载构建包与源码位置

- 直接下载已经构建好的压缩包：打开 [Fork 仓库的 Releases 页面](https://github.com/super-lsp/OpenSteamTool/releases)，选择标签 `manager-gui-v1.0.0-zh`，下载附件 [`OpenSteamTool-Manager-v1.0.0-zh.zip`](https://github.com/super-lsp/OpenSteamTool/releases/download/manager-gui-v1.0.0-zh/OpenSteamTool-Manager-v1.0.0-zh.zip)。GitHub Releases 附件名为了兼容性使用 ASCII；它和本地中文文件名的 `OpenSteamTool-傻瓜管理器.zip` 是同一份构建，解压后目录都是 `opensteamtool-manager`。
- 查看/审阅本目录全部源码：分支 [`feat/gui-manager-zh`](https://github.com/super-lsp/OpenSteamTool/tree/feat/gui-manager-zh)，路径 `tools/manager-zh/`。
- `payload/` 是已经自构建并实测的 OpenSteamTool 1.5.8 文件与三元适配缓存；构建好的 ZIP 是给普通玩家直接解压双击的完整发行包，不把运行日志或任何个人机器状态打进包里。
- 上游 C++ 核心仍按仓库原有 `build.bat` / CMake 构建；本目录仅新增中文图形管理器，不修改 `src/` 核心源码。

## 图形界面怎么用

- **当前状态**：大号状态按用户语言显示 `使用中`（绿）、`已暂停 · 可恢复`（黄）、`未安装`（灰）、`需要修复`（红）；列出组件版本、当前入口、启用文件、暂停保留的 `.off` 文件。暂停时“组件版本”仍显示自构建 1.5.8，因为文件只是暂停加载而非删除。
- **日常使用主开关**：`OpenSteamTool 使用中` 时开关为青色 ON；点击关闭会在确认后暂停使用，主标题变黄 `OpenSteamTool 已暂停`，说明文件保留、可随时恢复。暂停时打开开关会在确认后恢复使用。取消确认时开关自动回到原状态，不会只改界面不做事。
- **检查并修复组件**：次级维护操作。校验内置自构建负载，备份现有文件，写入 OpenSteamTool 1.5.8 与当前 Steam 适配缓存；Lua 清单、游戏文件、账号配置不改。运行中且没有游戏时自动正常关闭并重启 Steam。它不再和暂停/恢复争夺主按钮位置。
- **检查 / 补齐适配数据**：计算当前 Steam 的 `steamclient64.dll`、`steamui.dll` SHA-256，检查三份 pattern/IPC TOML；缓存齐全时不联网，缺失时才从维护分支拉取校验。只有已安装组件时可用。
- **更改 Steam 目录**：文件选择框选择 `steam.exe`，记住根目录。
- **打开 Steam 目录**：资源管理器打开当前识别到的安装目录。
- **彻底卸载并移除…**：红色破坏性按钮，仅已安装/已暂停/异常残留时可用。二次确认默认“否”，警告与“暂停使用”不同。执行后从 Steam 根目录删除已识别的活动文件和 `.off`/`.disabled` 副本、`opensteamtool.toml` 与 `opensteamtool\` 适配缓存目录；删除前将文件、缓存和运行日志复制到本机 `%LOCALAPPDATA%\OpenSteamToolManager\backups\remove-时间戳\` 作为回滚证据。状态回到 `未安装`，主开关置灰，检查修复重新可用。
- **STEAM 环境 / 新版 STEAM 适配**：右栏显示 Steam 进程及 PID、版本、目录；元数据源、缓存 3/3、Steam 指纹、内置负载校验结果。Steam 进程状态由定时器自动刷新，操作结束后整页刷新。
- **运行记录**：底部彩色日志实时显示动作开始、原管理器输出和退出码。修改类按钮执行前都有确认框，默认焦点在“否”。

暂停时的界面：

![已暂停，可随时恢复](validation_logs/ost-gui-disabled.png)

内置负载是本项目从维护分支源码自构建并通过真实验证的 **OpenSteamTool 1.5.8（新版 Steam 诊断版）**：

```text
OpenSteamTool.dll   SHA-256 13fd72865684c6f4b3c957613cc563610a4909309ba23edd4aeb8047b6c77657
dwmapi.dll          SHA-256 a627caae3ba3e66e3e1eea1df66f75746c7f66c530f388ef02c41ed511fa47c7
xinput1_4.dll       SHA-256 5e4ac4963fb28d266e585fc0426b5b063e8da70a631a367c125a1822830a2a9b
version.dll.disabled SHA-256 a613785ae820e88f7ca20e9251658de36af3011508e4113bb2491ce10b43d7ea
```

## 入口

- `一键管理OpenSteamTool.cmd`：默认入口，通过 `OpenSteamTool-GUI.vbs` 隐藏控制台启动 WinForms 界面；若系统禁用 WScript，同一个 cmd 会自动回退到 PowerShell 启动 GUI。
- `命令行版.cmd`：中文数字菜单，供喜欢终端或排错时使用；原 `1`–`6`、`0` 全部保留，并新增 `7` 彻底卸载并移除（调用同一 Remove 实现）。
- 解压路径含空格/中文不影响启动；无需管理员身份打开 GUI。只有真正修改受保护 Steam 目录时，原管理器才按需请求 UAC。

| 原命令行功能 | 图形界面位置 |
|---|---|
| `1` 安装 / 修复 | 次级“检查并修复组件”按钮 |
| `2` 临时禁用 | 日常使用主开关拨到 OFF（确认“暂停使用”） |
| `3` 重新启用 | 日常使用主开关拨到 ON（确认“恢复使用”） |
| `4` 检查 / 补齐数据 | 紫色“检查 / 补齐适配数据”按钮 |
| `5` 查看详细状态 | 主界面状态卡 + 右侧环境/适配卡 +“刷新状态” |
| `6` 更改 Steam 目录 | “更改 Steam 目录”按钮 |
| `7` 彻底卸载并移除 | 红色“彻底卸载并移除…”按钮（二次确认、先备份） |
| `0` 退出 | 窗口右上角关闭；执行动作期间禁止关闭，完成后可退出 |

日常操作：

- 第一次用或启动 Steam 报“特征/IPC 数据缺失”：点“检查并修复组件”。
- 想暂时不用 OpenSteamTool、恢复原版 Steam：把主开关拨到 OFF，确认“暂停使用”。文件会保留为 `.off`，不删除。
- 想再次使用：把主开关拨回 ON，确认“恢复使用 OpenSteamTool”。
- Steam 更新后新版识别不了：先点“检查 / 补齐适配数据”；若维护分支已收录新版本，不需要重新编译。
- 确定以后不再使用、想清理 Steam 目录里的活动文件、暂停副本和适配缓存：才点红色“彻底卸载并移除…”。备份保留在本机 LOCALAPPDATA，之后可通过检查修复重新部署。

## 它会自动做什么

### 安装/修复

1. 校验自带负载的 SHA-256，确认文件没有被改坏。
2. 发现 Steam 在运行且没有游戏运行时，自动正常关闭 Steam。
3. 备份 Steam 根目录现有 OpenSteamTool 文件、旧 `.off`/`.disabled` 副本和 `opensteamtool.toml` 到：

   ```text
   %LOCALAPPDATA%\OpenSteamToolManager\backups\install-时间戳\
   ```

4. 清理旧的启用/停用混合状态，复制自构建的 `OpenSteamTool.dll`、`xinput1_4.dll`、默认注入入口 `dwmapi.dll`、默认停用的 `version.dll.disabled`。
5. 写入新版 Steam 适配配置，使用持续维护的 `huanyuejue/steam-monitor` 数据源与 `wudrm` 清单源。
6. 把当前新版 Steam 所需的 pattern/IPC TOML 写入 Steam 的 `opensteamtool` 目录。
7. 逐个校验安装后的 DLL 哈希，自动重新启动 Steam。
8. **不改动** `Steam\config\lua\*.lua`、游戏文件或 Steam 账号配置。

### 临时禁用

与 Fluent 的做法兼容，不删除程序，只重命名：

```text
OpenSteamTool.dll  →  OpenSteamTool.dll.off
xinput1_4.dll      →  xinput1_4.dll.off
dwmapi.dll         →  dwmapi.dll.off        （若当前用 version 入口则为 version.dll.off）
```

`version.dll.disabled` 是出厂停用副本，不会被误处理。修改前自动关闭 Steam，修改后自动启动。此时 Steam 只加载系统原版 DLL。

### 重新启用

把 `.off` 恢复原名，并统一回默认的 `dwmapi.dll` 注入入口；若存在双侧入口则把 `version.dll` 归位为默认停用的 `.disabled`。同样自动关/开 Steam。

### 检查/补齐适配数据

计算当前 Steam 的 `steamclient64.dll`、`steamui.dll` SHA-256，检查对应三份数据：

```text
pattern\steamui\<steamui哈希>.toml
pattern\steamclient\<steamclient哈希>.toml
ipc\steamclient\<steamclient哈希>.toml
```

三份都已就绪时不会联网。缺失时依次尝试 `raw.githubusercontent.com/huanyuejue/steam-monitor/main` 和 jsDelivr 镜像下载，下载后验证是机器生成的 TOML；若仍缺失，说明维护分支尚未收录当前 Steam 或网络不可达。

## 安全与权限

- 当前 Steam 默认安装在 `Program Files (x86)`。脚本先探测目录是否可直接写入；普通电脑若没有写入权限，会自动弹出 UAC 请求管理员权限。已具有写入权限的环境不会多余弹 UAC。
- 检测到 `Phasmophobia.exe` 正在运行时会拒绝关 Steam/修改 DLL，避免破坏正在运行的游戏。
- 旧内核备份在本机 `%LOCALAPPDATA%`，不在交付包中。恢复旧文件时可手动把对应备份复制回 Steam 根目录并重启 Steam。
- 管理器只负责 OpenSteamTool 内核本身，不替代 Fluent-Steam-Lua 的入库 Lua 管理、下载游戏或成就功能。
- 与 Fluent 的启用/禁用命名兼容；但不要同时用两个工具修改，操作完成后重新打开另一个工具刷新状态。
- 自构建版仍是未签名的 Steam 注入/HackTool，杀毒软件可能按行为启发式报毒；建议只用小号测试。

## 验证

已在当前 Steam 11.23.65.88 上真实验证：

- 初始识别：自构建 1.5.8、已启用、dwmapi 入口、适配缓存 3/3；
- 临时禁用：3 个活动文件改为 `.off`，Steam 正常重启且不加载 OpenSteamTool；
- 重复禁用：提示已禁用，不重复改文件；
- 重新启用：3 个文件恢复原哈希，Steam 重启后重新加载自构建 DLL；
- 重复启用：提示已经启用；
- 安装/修复：运行中自动关闭/重启 Steam、备份旧文件、9 个内置负载哈希校验、安装后哈希与负载一致，日志重新出现 `OpenSteamTool init complete` 与 739630 所有权票据；
- 适配检查：当前 Steam 3/3 缓存就绪，不联网；
- CMD 双击入口：菜单正常显示并以 0 退出。
- 图形界面版：VBS 隐藏启动；主使用开关 OFF 取消回弹/确认暂停→ON 恢复；真实 `.off` 哈希往返；Sync 异步输出与退出码0；真实检查修复；真实“彻底卸载并移除”→Steam目录零残留、移除前备份保存23个文件/缓存/日志→再从GUI检查修复恢复全部哈希，均通过。详见 `VALIDATION.md`，截图在 `validation_logs\`。
