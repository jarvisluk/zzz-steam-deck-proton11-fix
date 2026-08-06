# Zenless Zone Zero Proton 11 Launch Fix for Steam Deck

[English](README.md) | [简体中文](README.zh-CN.md)

This is a portable, one-click repair and launch tool for Steam Deck Desktop Mode. It does not replace game DLLs or overwrite an official Proton installation. When necessary, it installs a separate `dwproton-11.0-2-x86_64`, fixes the compatibility mapping of the non-Steam shortcut, and then launches the existing Zenless Zone Zero shortcut.

## Scope

This project targets one specific failure signature: the HoYoPlay/non-Steam version of Zenless Zone Zero starts under Proton 10 or 11, then crashes after roughly 83–86 seconds with an `MHYPBase.dll` access violation that writes to address `0x1000`.

It does not claim to fix unrelated launcher crashes, temporary HoYoverse security-configuration outages, ray-tracing or frame-generation problems, general performance issues, or the official Steam release. Check the symptoms and logs before applying the repair.

## Download the ready-made package (recommended)

You do not need to clone the repository or build the package yourself:

- Download `zzz-steam-deck-oneclick.tar.gz` and its `.sha256` checksum file from the project's [Releases](../../releases/latest).
- Alternatively, download the package stored with the current source at [`dist/zzz-steam-deck-oneclick.tar.gz`](dist/zzz-steam-deck-oneclick.tar.gz). Release assets are the recommended stable distribution channel.
- Copy the archive to your Steam Deck, extract it, and double-click “Zenless Zone Zero (Proton 11 Fix Launcher)”.

Optionally verify the download:

```sh
sha256sum -c zzz-steam-deck-oneclick.tar.gz.sha256
```

## Build from source (maintainers)

```sh
./build-release.sh
```

The generated files are:

```text
dist/zzz-steam-deck-oneclick.tar.gz
dist/zzz-steam-deck-oneclick.tar.gz.sha256
```

When a `v*` tag is pushed, GitHub Actions builds the same archive, creates the corresponding Release, and uploads both the archive and its SHA-256 checksum. A manually triggered workflow also stores them as a downloadable Actions artifact.

Repository files:

- `repair.sh`: detection, installation, backup, configuration, rollback, and launch logic.
- `Zenless Zone Zero (Proton 11 Fix Launcher).desktop`: double-click launcher for the Deck desktop.
- `run-from-mac.sh`: optional SSH-based remote management entry point.
- `build-release.sh`: builds the portable distribution archive.
- `README.md`: default English documentation.
- `README.zh-CN.md`: Simplified Chinese documentation.

## Findings

The failure observed on the tested device was not caused by the GPU, network, or corrupted game assets:

- The game worked with Proton 9.
- Official Proton 10 and 11 consistently crashed around 83–86 seconds after launch.
- The crash occurred in `MHYPBase.dll` as an `EXCEPTION_ACCESS_VIOLATION_WRITE` to address `0x1000`.
- The registers also contained characteristic values such as `0x88776666` and `0x6600000x`.
- With Xalia enabled by default in Proton 11, the game process sometimes did not start at all. Adding `PROTON_USE_XALIA=0` allowed it to reach the crash path described above.

The root cause is Wine `crypt32` incorrectly reordering authenticated attributes while validating a digital signature. The validation data passed to `MHYPBase.dll` therefore differs from Windows, eventually causing an internal pointer to degrade to `0x1000` and crash.

References:

- [Issue analysis and ZZZ verification](https://github.com/an-anime-team/an-anime-game-launcher/issues/572)
- [The dwproton crypt32 fix](https://dawn.wine/dawn-winery/wine-dwproton/commit/3b00cdeaf4adbb85e81ce23b1827ccb26acad20b)
- [dwproton 11.0-2 release containing the fix](https://dawn.wine/dawn-winery/dwproton/releases/tag/dwproton-11.0-2)
- [Valve Proton tracker for the official Steam release](https://github.com/ValveSoftware/Proton/issues/9883) (related reports, but not necessarily the same root cause)
- [Heroic Games Launcher anime-games compatibility notes](https://github.com/Heroic-Games-Launcher/HeroicGamesLauncher/wiki/Anime-Games)

## Applied solution

1. Keep official Proton 9 as an immediately available fallback.
2. Keep official Proton 11 without overwriting any of its files.
3. Install the independent `dwproton-11.0-2-x86_64` compatibility tool.
4. Map the Zenless Zone Zero non-Steam shortcut to that compatibility tool.
5. Keep the shortcut launch options as:

   ```text
   PROTON_USE_XALIA=0 %command%
   ```

6. Continue using Proton 9 for the HoYoverse launcher, which is only responsible for updating the game.
7. Do not downgrade or modify `MHYPBase.dll`. The final setup uses the official 3.1.0 file, whose SHA-256 during this verification was:

   ```text
   b7f866f5b385e1d75036a7e348c4036774a1e99ef123eee066d0c9fc0aa5e18a
   ```

The DLL hash may legitimately change after a game update. A different hash alone is not a reason to replace it with an older version.

## Verification results

- Two copied prefixes each ran for 135 seconds, completed `SDKInit` and account login, and did not reproduce the crash.
- A launch through the normal Steam shortcut ran for more than five minutes.
- The game passed “Tap to Begin” and entered a playable scene with the character, HUD, and graphics rendering normally.
- `Player.log` contained no new `MHYPBase`, Access Violation, or abnormal-exit records.

## One-click script

The script must run as the `deck` user on a Steam Deck. It does not need `sudo`.

### Portable one-click package (recommended)

After copying `zzz-steam-deck-oneclick.tar.gz` to the Deck:

1. Extract the archive in Desktop Mode.
2. Keep the files together in the extracted folder.
3. Double-click “Zenless Zone Zero (Proton 11 Fix Launcher)”.

The launcher locates `repair.sh` relative to its own directory, so the folder can live on the Desktop, in Downloads, or elsewhere. Every launch first checks the repair state. If the configuration is already correct, Steam is left running. If the repair is missing, the tool creates a backup, reapplies the repair, and then launches the existing Zenless Zone Zero shortcut in Steam.

When the `.desktop` file is opened for the first time, KDE may display a security confirmation. Choose “Execute” or “Trust and Launch.” This is KDE's normal protection for newly copied launchers and does not indicate a script error.

The archive contains:

- `Zenless Zone Zero (Proton 11 Fix Launcher).desktop`: double-click launcher.
- `repair.sh`: repair-state checking, repair, and launch logic.
- `README.md` / `README.zh-CN.md`: English and Simplified Chinese repair notes and manual commands.

The Mac/SSH commands below are optional remote-management methods and are not required to use the portable package.

Run everything remotely from this project directory on a Mac:

```sh
./run-from-mac.sh steamdeck all
```

The first argument is an SSH host or alias from `~/.ssh/config`. The second can be `all`, `status`, `install`, `apply`, `launch`, `install-desktop`, or `rollback`.

### Install a one-click launcher on the Deck desktop

With the Deck in Desktop Mode, run this once from the Mac:

```sh
./run-from-mac.sh steamdeck install-desktop
```

A “Zenless Zone Zero (Proton 11 Fix Launcher)” icon will appear on the Deck desktop. Clicking it opens Konsole:

- When the repair is active, it only checks the state, leaves Steam running, and launches the game.
- If the repair, compatibility mapping, or launch option was reset, it creates a backup and reapplies the repair.
- Once Steam is ready, the script automatically sends a launch request for the existing Zenless Zone Zero shortcut.
- The terminal remains open with the result. It can be closed after the launch-request message appears.

You can also copy and run the script manually:

```sh
scp repair.sh steamdeck:~/zzz-proton11-repair.sh
ssh -t steamdeck 'chmod +x ~/zzz-proton11-repair.sh && ~/zzz-proton11-repair.sh all'
```

Or run it in a terminal in Deck Desktop Mode:

```sh
chmod +x zzz-proton11-repair.sh
./zzz-proton11-repair.sh all
```

Common commands:

```sh
# Show the current state only
./zzz-proton11-repair.sh status

# Install only the fixed compatibility tool
./zzz-proton11-repair.sh install

# Reapply the mapping and launch options (useful after a Steam update)
./zzz-proton11-repair.sh apply

# Only install/apply if the repair is missing
./zzz-proton11-repair.sh ensure

# Check/repair and launch the game through Steam
./zzz-proton11-repair.sh launch

# Create the one-click launcher on the Deck desktop
./zzz-proton11-repair.sh install-desktop

# Restore the Steam configuration from before the latest apply
./zzz-proton11-repair.sh rollback
```

Safety boundaries:

- The download URL is pinned to the official dwproton release, and the archive is checked against the built-in SHA-512 digest.
- Steam is asked to exit normally before any change. If it does not exit within 40 seconds, the script stops without force-killing it.
- `apply` and `rollback` exit Steam, so they also close any Steam game running at that time.
- Every `apply` backs up `config.vdf` and the relevant `shortcuts.vdf`.
- Configuration updates use temporary files and atomic replacement.
- If any apply step fails, the current backup is restored automatically.
- `rollback` restores only the most recent backup.
- The tool does not delete games, Wine prefixes, or Proton installations, and it does not replace game DLLs.

Downloads and backups are stored by default under:

```text
~/.local/share/zzz-proton11-repair/
```

## Maintenance

- If the game still works after an update, there is no need to touch the DLL.
- If Steam resets the compatibility mapping, run `apply` again.
- If official Proton 11 or a later version incorporates the same `crypt32` fix, you can switch back to official Proton. Run another two-to-three-minute launch test before committing to the switch.
- To return to the prior state, prefer `rollback`. You can also manually select Proton 9 under Steam's “Properties → Compatibility.”
