# Steam Deck《绝区零》Proton 11 启动修复记录

[English](README.md) | [简体中文](README.zh-CN.md)

这是一个面向 Steam Deck 桌面模式的便携式一键修复和启动工具。它不会替换游戏 DLL，也不会覆盖官方 Proton；需要时安装独立的 `dwproton-11.0-2-x86_64`，修正非 Steam 快捷方式映射，然后启动原有的《绝区零》快捷方式。

## 适用范围

本项目只针对一种明确的故障特征：HoYoPlay/非 Steam 版《绝区零》能在 Proton 10 或 11 下启动，但约 83–86 秒后因 `MHYPBase.dll` 向地址 `0x1000` 写入而访问违例崩溃。

它不保证修复无关的启动器崩溃、HoYoverse 服务端安全配置暂时缺失、光追或帧生成问题、一般性能问题，也不针对官方 Steam 版。应先核对症状和日志，再应用修复。

## 下载现成包（推荐）

无需克隆仓库或自行打包：

- 从项目的 [Releases](../../releases/latest) 下载 `zzz-steam-deck-oneclick.tar.gz` 和同名 `.sha256` 校验文件。
- 也可以直接下载仓库中随当前源码保存的 [`dist/zzz-steam-deck-oneclick.tar.gz`](dist/zzz-steam-deck-oneclick.tar.gz)。Release 附件是推荐的稳定分发方式。
- 将压缩包复制到 Steam Deck，解压，然后双击“Zenless Zone Zero (Proton 11 Fix Launcher)”。

校验下载文件（可选）：

```sh
sha256sum -c zzz-steam-deck-oneclick.tar.gz.sha256
```

## 从源码构建（维护者）

```sh
./build-release.sh
```

生成文件位于：

```text
dist/zzz-steam-deck-oneclick.tar.gz
dist/zzz-steam-deck-oneclick.tar.gz.sha256
```

推送 `v*` 标签时，GitHub Actions 会自动构建相同的压缩包、创建对应 Release，并上传压缩包和 SHA-256 校验文件。手动运行工作流时也会保存可下载的 Actions artifact。

仓库文件：

- `repair.sh`：检测、安装、备份、配置、回滚和启动逻辑。
- `Zenless Zone Zero (Proton 11 Fix Launcher).desktop`：Deck 桌面双击入口。
- `run-from-mac.sh`：可选的 SSH 远程管理入口。
- `build-release.sh`：生成便携式交付包。
- `README.md`：默认英文说明。
- `README.zh-CN.md`：简体中文说明。

## 结论

本机故障不是显卡、网络或游戏资源损坏：

- Proton 9 可以正常运行。
- 官方 Proton 10/11 在游戏启动约 83–86 秒后稳定崩溃。
- 崩溃位于 `MHYPBase.dll`，表现为 `EXCEPTION_ACCESS_VIOLATION_WRITE`，写入地址为 `0x1000`。
- 寄存器中同时出现 `0x88776666`、`0x6600000x` 等特征值。
- Proton 11 默认启用 Xalia 时，游戏本体还可能完全没有启动；加入 `PROTON_USE_XALIA=0` 后才能进入上述崩溃路径。

根因是 Wine `crypt32` 在验证数字签名时错误地重新排序 authenticated attributes。传给 `MHYPBase.dll` 的验证数据因此与 Windows 不一致，最终令其内部指针退化为 `0x1000` 并崩溃。

对应资料：

- [问题分析与 ZZZ 验证](https://github.com/an-anime-team/an-anime-game-launcher/issues/572)
- [dwproton 的 crypt32 修复提交](https://dawn.wine/dawn-winery/wine-dwproton/commit/3b00cdeaf4adbb85e81ce23b1827ccb26acad20b)
- [包含修复的 dwproton 11.0-2](https://dawn.wine/dawn-winery/dwproton/releases/tag/dwproton-11.0-2)
- [官方 Steam 版的 Valve Proton 跟踪 issue](https://github.com/ValveSoftware/Proton/issues/9883)（有相关报告，但不一定是同一根因）
- [Heroic Games Launcher 动漫游戏兼容性说明](https://github.com/Heroic-Games-Launcher/HeroicGamesLauncher/wiki/Anime-Games)

## 本机采用的处理

1. 保留官方 Proton 9，作为随时可选的回退路径。
2. 保留官方 Proton 11，不覆盖其文件。
3. 安装独立兼容工具 `dwproton-11.0-2-x86_64`。
4. 将《绝区零》非 Steam 快捷方式映射到该兼容工具。
5. 快捷方式启动参数保持为：

   ```text
   PROTON_USE_XALIA=0 %command%
   ```

6. 米哈游启动器继续使用 Proton 9，只负责更新游戏。
7. 不降级、不修改 `MHYPBase.dll`。最终使用官方 3.1.0 文件，本次验证时的 SHA-256 为：

   ```text
   b7f866f5b385e1d75036a7e348c4036774a1e99ef123eee066d0c9fc0aa5e18a
   ```

游戏更新后 DLL 哈希可能正常变化，不应仅因哈希不同就替换成旧版本。

## 验证结果

- 两个复制前缀分别运行 135 秒，均完成 `SDKInit` 和账号登录，没有复现崩溃。
- 从正常 Steam 快捷方式启动后运行超过 5 分钟。
- 成功通过“点击进入游戏”并进入实际场景，角色、HUD 和画面正常。
- `Player.log` 中没有新的 `MHYPBase`、Access Violation 或异常退出记录。

## 一键脚本

脚本必须在 Steam Deck 上以 `deck` 用户运行，不需要 `sudo`。

### 便携式一键成品（推荐）

将交付的 `zzz-steam-deck-oneclick.tar.gz` 复制到 Deck 后：

1. 在桌面模式中解压压缩包。
2. 保持文件夹内的文件放在一起。
3. 双击“Zenless Zone Zero (Proton 11 Fix Launcher)”。

该入口会从自身所在目录定位 `repair.sh`，因此文件夹放在桌面、下载目录或其他位置都可以。每次双击都会先检查修复状态；配置正常时不会退出 Steam，发现修复缺失时才自动备份并重新应用，随后启动 Steam 中原有的《绝区零》快捷方式。

第一次运行 `.desktop` 文件时，如果 KDE 出现安全确认，选择“执行”或“信任并启动”即可；之后就是直接双击运行。这是 KDE 对新复制启动文件的正常保护，不代表脚本报错。

压缩包内包括：

- `Zenless Zone Zero (Proton 11 Fix Launcher).desktop`：双击入口。
- `repair.sh`：实际检查、修复与启动逻辑。
- `README.md` / `README.zh-CN.md`：英文和简体中文维修记录及手动命令。

以下 Mac/SSH 命令只是可选的远程管理方式，不是使用便携式成品的必要步骤。

从本项目目录在 Mac 上一键远程执行：

```sh
./run-from-mac.sh steamdeck all
```

第一个参数是 SSH 主机或 `~/.ssh/config` 中的别名，第二个参数可以是 `all`、`status`、`install`、`apply`、`launch`、`install-desktop` 或 `rollback`。

### Deck 桌面一键运行

Deck 进入桌面模式后，从 Mac 执行一次：

```sh
./run-from-mac.sh steamdeck install-desktop
```

Deck 桌面会出现“Zenless Zone Zero (Proton 11 Fix Launcher)”图标（中文环境下显示为“绝区零（Proton 11 修复启动）”）。点击后会打开 Konsole：

- 修复已生效时只检查状态，不退出 Steam，然后直接启动游戏。
- 修复缺失、兼容层被重置或启动参数丢失时，才会备份配置并重新应用。
- Steam 准备好后，脚本会自动向原有《绝区零》快捷方式发送启动请求。
- 终端窗口会保留执行结果，看到“启动请求已发送”后可直接关闭。

也可以手动复制并执行：

```sh
scp repair.sh steamdeck:~/zzz-proton11-repair.sh
ssh -t steamdeck 'chmod +x ~/zzz-proton11-repair.sh && ~/zzz-proton11-repair.sh all'
```

也可以在 Deck 桌面模式的终端中运行：

```sh
chmod +x zzz-proton11-repair.sh
./zzz-proton11-repair.sh all
```

常用命令：

```sh
# 只检查当前状态
./zzz-proton11-repair.sh status

# 只安装修复版兼容工具
./zzz-proton11-repair.sh install

# 重新应用映射和启动参数（Steam 更新后可用）
./zzz-proton11-repair.sh apply

# 已修复时只检查，缺失时自动安装并应用
./zzz-proton11-repair.sh ensure

# 检查/修复后直接启动 Steam 里的游戏
./zzz-proton11-repair.sh launch

# 创建 Deck 桌面一键启动图标
./zzz-proton11-repair.sh install-desktop

# 恢复最近一次 apply 前的 Steam 配置
./zzz-proton11-repair.sh rollback
```

脚本的安全边界：

- 下载地址固定为 dwproton 官方发行页，并校验内置 SHA-512。
- 修改前先正常退出 Steam；如果 40 秒内无法退出，脚本直接停止，不强杀进程。
- `apply` 和 `rollback` 会退出 Steam，因此也会关闭当时运行的 Steam 游戏。
- 每次 `apply` 都备份 `config.vdf` 和对应的 `shortcuts.vdf`。
- 配置使用临时文件和原子替换写入。
- 如果应用过程中任一步失败，会自动恢复本轮备份。
- `rollback` 只恢复最近一次备份。
- 不删除游戏、Wine 前缀或任何 Proton，也不替换游戏 DLL。

下载和备份默认位于：

```text
~/.local/share/zzz-proton11-repair/
```

## 后续维护

- 如果游戏更新后仍能运行，不需要重新处理 DLL。
- 如果 Steam 把兼容层映射重置，重新执行 `apply`。
- 如果未来官方 Proton 11 或更新版本合入同一 `crypt32` 修复，可以切回官方 Proton；切换前建议再次做 2–3 分钟启动验证。
- 若要回退到原状态，优先执行 `rollback`；也可以在 Steam 的“属性 → 兼容性”中手动选择 Proton 9。
