# Validation record

Environment: Windows x64, 2026-12-17, real Steam installation at
`C:\Program Files (x86)\Steam`, Steam version `11.23.65.88`.

## Direct manager actions

```text
-Action Status  -> state 已启用, profile 自构建 OpenSteamTool 1.5.8（新版 Steam 诊断版）,
                   entry dwmapi.dll, metadata huanyuejue/steam-monitor, cache 3/3, exit 0
-Action Sync    -> all 3 TOMLs valid, no download, exit 0
-Action Disable -> gracefully stopped Steam, renamed OpenSteamTool.dll, xinput1_4.dll,
                   dwmapi.dll to *.off (3 files), restarted Steam; steam.exe PID 2040
                   responding and no Steam-root OpenSteamTool/dwmapi/xinput module loaded
-Action Disable -> second call reported already disabled, exit 0
-Action Enable  -> restored 3 files to original hashes, restarted Steam; steam.exe PID 11312
                   responding and loaded Steam-root XInput1_4.dll + OpenSteamTool.dll;
                   main.log 13:40:00 init complete, 10 UI patterns, 26 client patterns,
                   forged ownership ticket AppId 739630
-Action Enable  -> second call reported already enabled, exit 0
-Action Install -> verified 9-file bundled payload, stopped running Steam, backed up 5
                   existing files to LOCALAPPDATA, installed self-built payload and cache,
                   verified installed SHA-256, restarted Steam; steam.exe PID 17752 responding,
                   main.log 13:40:25 OpenSteamTool init complete
```

Installed final hashes after Install:

```text
OpenSteamTool.dll    13fd72865684c6f4b3c957613cc563610a4909309ba23edd4aeb8047b6c77657
xinput1_4.dll        5e4ac4963fb28d266e585fc0426b5b063e8da70a631a367c125a1822830a2a9b
dwmapi.dll           a627caae3ba3e66e3e1eea1df66f75746c7f66c530f388ef02c41ed511fa47c7
version.dll.disabled a613785ae820e88f7ca20e9251658de36af3011508e4113bb2491ce10b43d7ea
opensteamtool.toml   099e60db0a3dbcd69fccd6b2fd2539b317e607540063c9addd640b3f08da092d
```

## Interactive wrapper

`一键管理OpenSteamTool.cmd` was launched through `cmd.exe` with input `0`.
It rendered the complete Chinese menu and exited with code 0. Because the
current account can already write the Steam directory, the write probe avoided
an unnecessary elevation. On a standard account without write permission the
script requests UAC elevation automatically.

## Final graphical interface validation

`OpenSteamTool-GUI.vbs` was launched via Windows Script Host using the default
`一键管理OpenSteamTool.cmd` entry. Only the WinForms window
`OpenSteamTool · 傻瓜管理器` appeared, PID 16516. Initial read-only inspection
showed:

```text
内核状态：已启用（绿色）
内核识别：自构建 OpenSteamTool 1.5.8（新版 Steam 诊断版）
注入入口：dwmapi.dll（默认，反作弊较友好）
活动文件：OpenSteamTool.dll, xinput1_4.dll
停用副本：无
Steam：未运行，版本 11.23.65.88，目录 c:\program files (x86)\steam
元数据源：维护分支 huanyuejue/steam-monitor
指纹：steamclient 669fa08e2592… / steamui 2dfb0a5d50dd…
适配缓存：3 / 3；内置负载：9 / 9 哈希校验通过
```

Unsolicited first attempt captured PowerShell remoting CLIXML on stderr and
`Start-Process -PassThru` did not expose the child exit code in this host.
Before delivery, action runner was changed to `System.Diagnostics.Process`
with async `ReadToEndAsync` for stdout/stderr and real `.ExitCode`; the raw
CLIXML diagnostic remains only in `logs/*.err.log`, not the GUI log. Final
validated action behavior:

- **Sync**: green button opened a Yes/No dialog with default focus `否`.
  Confirming ran the existing manager asynchronously. Log showed actual Steam
  fingerprints, `[OK] 当前 Steam 所需的 3 份 pattern/IPC TOML 都已存在且格式正确，无需下载。`
  and `完成：检查 / 补齐适配数据（退出码 0）`; hint turned green
  `适配数据检查完成。`.
- **Disable**: confirmation dialog listed rename-to-.off semantics. After Yes,
  header changed to amber `已禁用`, kernel card showed active files无 and
  `OpenSteamTool.dll.off, xinput1_4.dll.off, dwmapi.dll.off`; Enable button
  became bright blue, Disable gray, log ended exit0. Actual Steam root checked:
  the three .off files exist with original hashes
  `13fd7286…`, `5e4ac496…`, `a627caae…`. Screenshot:
  `validation_logs/ost-gui-disabled.png`.
- **Enable**: blue button became usable only in disabled state. Confirmed
  through GUI; header returned green `已启用`, active files and dwmapi entry
  restored, log recorded restored3 files and exit0. Actual Steam root hashes
  again match payload; independent console `-Action Status` also reports已启用.
- **Install/Repair**: green button confirmed and executed real installation
  with Steam closed. Async output captured built-in payload verification,
  backup path `%LOCALAPPDATA%\OpenSteamToolManager\backups\install-20261217-183125-324`
  containing5 files, install hash checks, and exit0. GUI refreshed to已启用,
  cache3/3,payload9/9. Actual installed DLL/TOML hashes unchanged from
  bundled expected values. Screenshot:
  `validation_logs/ost-gui-enabled-after-install.png`.
- **Refresh/live process**: timer updates Steam process running/PID label;
  manual refresh recomputes kernel/cache. Action buttons disabled while busy or
  when Phasmophobia is running; form close blocked until action completes.

At the end of that first GUI revision Steam was not running, OpenSteamTool was
enabled with original self-built hashes, three TOML cache files intact.
`OpenSteamTool-Manager.ps1` was not modified in that revision; destructive
actions still executed by its proven implementation. Test action logs under
`opensteamtool-manager\logs` are runtime-generated and excluded from the
release archive.

## UX redesign: primary usage switch, maintenance bucket, explicit removal

Feedback was that three equally prominent “安装修复 / 临时禁用 / 重新启用”
buttons felt awkward and that it was unclear whether disabling removed files.
Final GUI was restructured:

- Status language changed to `使用中`, `已暂停 · 可恢复`, `未安装`, `需要修复`;
  details renamed 组件版本/当前入口/启用文件/暂停保留文件.
- One large primary ToggleSwitch `OpenSteamTool 使用开关` (custom painted
  CheckBox, accessibility exposes Toggle pattern/state). ON=使用中, OFF=暂停；
  checked color teal, unchecked gray. Disabled when uninstalled/partial/busy.
- Old separate Enable/Disable buttons removed. `检查并修复组件` is now a
  secondary maintenance button; Sync remains secondary; folder utilities small;
  destructive `彻底卸载并移除…` is red, low-frequency and only enabled when
  files are installed.
- `OpenSteamTool-Manager.ps1` kept all existing actions and gained
  `-Action Remove` plus console menu `[7]`. Remove creates a local backup,
  deletes only the managed filenames/config/cache, verifies state未安装, and
  retains existing Stop/Start Steam and game-running protections.

Real validation through final GUI launched by `一键管理OpenSteamTool.cmd`:

1. Initial state: teal switch ON, `OpenSteamTool 使用中`, component self-built
   1.5.8, cache3/3, Steam not running. Final screenshot overwritten at
   `validation_logs/ost-gui-enabled-after-install.png`.
2. Native Toggle OFF opened confirmation `暂停使用 OpenSteamTool · 确认`,
   default focus否. Pressing否 reverted switch to ON and logged
   `已取消：暂停使用 OpenSteamTool`; files untouched.
3. Toggle OFF then是 ran Disable asynchronously. Header turned amber
   `已暂停 · 可恢复`; big title `OpenSteamTool 已暂停`; switch visibly gray/OFF;
   files listed as `.off`; GUI logs mapped internal wording to user-friendly
   `已暂停使用 OpenSteamTool（文件保留为 .off）` / `恢复使用 OpenSteamTool`.
   Actual files verified renamed, hashes unchanged. Final paused screenshot:
   `validation_logs/ost-gui-disabled.png`.
4. Switch ON again opened `恢复使用 OpenSteamTool · 确认`; confirming restored
   files, teal state `使用中`, logs `已恢复使用 OpenSteamTool：恢复3个文件`.
   Actual hashes matched payload.
5. Red Remove button opened Warning confirmation default否. Text explicitly
   distinguishes from pause, lists files/config/cache to delete, says backup
   first. Confirming executed actual `-Action Remove`:

   ```text
   已彻底移除 OpenSteamTool：删除 5 个文件，并移除 opensteamtool 适配缓存目录
   移除前文件已备份到：
   %LOCALAPPDATA%\OpenSteamToolManager\backups\remove-20261217-184457-178
   完成：彻底卸载并移除（退出码 0）
   ```

   GUI showed gray `未安装`, disabled switch OFF, disabled Sync/Remove, Check
   Repair still available. Actual Steam root filter for OST/xinput/dwmapi/version/
   opensteamtool entries returned none. Independent console Status said未安装、
   未检测到内核文件、cache0/3. Backup contained 23 files including original
   DLLs/TOML and full opensteamtool cache/logs. Screenshot:
   `validation_logs\ost-gui-removed.png`.
6. From that truly removed state clicked secondary `检查并修复组件`, confirmed.
   GUI exited to `使用中`, self-built1.5.8, cache3/3, payload9/9, exit0.
   Actual restored hashes: OpenSteamTool.dll13fd7286…, xinput1_4.dll5e4ac496…,
   dwmapi.dlla627caae…, opensteamtool.toml099e60db… all match bundle.
7. Final GUI left open in enabled/使用中 state, Steam process not running.
   Manager backup install-20261217-183125-324 and removal backup remain under
   LOCALAPPDATA for recovery. Manager runtime `logs` folder excluded from zip.
