# Nexus-Wineland-Wayland Usage Guide

This guide explains how to verify, install, update, and use a published
Nexus-Wineland-Wayland release.

> [!IMPORTANT]
> Nexus-Wineland-Wayland is a standalone Proton-compatible runtime. It is not a
> managed runtime family for Nexus Launcher. Do not install it under
> `~/.local/share/nexus/runtimes/` and do not modify the Nexus Launcher runtime
> cache. See [Nexus Launcher compatibility](#nexus-launcher-compatibility).

## Contents

- [Requirements and variants](#requirements-and-variants)
- [Download and verify](#download-and-verify)
- [Extract the runtime](#extract-the-runtime)
- [Install in Steam](#install-in-steam)
- [Use with other launchers](#use-with-other-launchers)
- [Wayland settings](#wayland-settings)
- [Nexus Launcher compatibility](#nexus-launcher-compatibility)
- [Update and roll back](#update-and-roll-back)
- [Wine prefix notes](#wine-prefix-notes)
- [Troubleshooting](#troubleshooting)
- [Uninstall](#uninstall)
- [Build from source](#build-from-source)

## Requirements and variants

You need:

- An x86-64 Linux system.
- A launcher that can use a local Proton-compatible tool, such as Steam,
  Heroic, Lutris, or `umu-run`.
- Optional 32-bit userland libraries when the launcher or game needs a 32-bit
  Wine prefix:
  - Arch Linux: `lib32-glibc` from the `multilib` repository.
  - Debian/Ubuntu: `libc6:i386`.
  - Fedora: `glibc.i686`.

Choose the release variant that matches your CPU:

| Variant | Compatibility |
|---|---|
| `x86_64` | Works on any x86-64 CPU. Use this when unsure. |
| `x86_64_v3` | Requires an x86-64-v3-capable CPU. It may fail on older hardware. |

The runtime includes Proton-Wineland's native `winewayland` driver and newer
DXVK/VKD3D graphics stack, with the curated Xbox components from Nexus Runtime
overlaid on top.

## Download and verify

From the repository's **Releases** page, download one archive and its checksum
file. For example:

```bash
cd ~/Downloads
sha256sum -c Nexus-Wineland-Wayland-<version>-<variant>.tar.xz.sha256
```

You can also use the SHA-512 checksum:

```bash
cd ~/Downloads
sha512sum -c Nexus-Wineland-Wayland-<version>-<variant>.tar.xz.sha512
```

A successful check prints `OK`. If verification fails, download the archive
again and do not install it. The release's `build-manifest.json` also records
the archive size, SHA-256, and SHA-512 values.

## Extract the runtime

Extract the archive to a parent directory of your choice:

```bash
mkdir -p "$HOME/runtimes"
tar -xJf Nexus-Wineland-Wayland-<version>-<variant>.tar.xz \
  -C "$HOME/runtimes"
```

This creates:

```text
$HOME/runtimes/Nexus-Wineland-Wayland/
├── compatibilitytool.vdf
├── files/
├── proton
├── toolmanifest.vdf
├── version
└── XODUS_NEXUS_PATCH.json
```

Keep `files/` and `XODUS_NEXUS_PATCH.json` next to `proton`. Do not select
`files/bin/wine` directly when a launcher asks for the runtime directory; point
it to the directory containing both `proton` and `files/`.

## Install in Steam

Steam discovers local Proton tools in its `compatibilitytools.d` directory.
Use the location that matches your Steam installation:

- Native Steam: `~/.steam/root/compatibilitytools.d/`
- Another common native path: `~/.local/share/Steam/compatibilitytools.d/`
- Flatpak Steam:
  `~/.var/app/com.valvesoftware.Steam/data/Steam/compatibilitytools.d/`

For native Steam:

```bash
mkdir -p "$HOME/.steam/root/compatibilitytools.d"
tar -xJf Nexus-Wineland-Wayland-<version>-<variant>.tar.xz \
  -C "$HOME/.steam/root/compatibilitytools.d"
```

Confirm that the resulting path contains `proton` and `compatibilitytool.vdf`:

```text
~/.steam/root/compatibilitytools.d/Nexus-Wineland-Wayland/
```

Then:

1. Restart Steam.
2. Open **Settings → Compatibility**.
3. Enable Steam Play for the games you want to run and select the new local
   Proton-Wineland tool.
4. To select it for one game only, open the game's **Properties → Compatibility**
   and enable **Force the use of a specific Steam Play compatibility tool**.

If Steam does not list the tool, make sure the directory is not nested twice,
for example
`compatibilitytools.d/Nexus-Wineland-Wayland/Nexus-Wineland-Wayland/`.

## Use with other launchers

The runtime can be used anywhere a Proton-compatible tool directory is
accepted. Select or add the extracted `Nexus-Wineland-Wayland` directory, not
the `proton` executable alone.

- **Heroic Games Launcher:** add the extracted directory as a custom Proton
  build, then select it as the game's Wine/Proton version.
- **Lutris:** use the extracted directory with a Proton-capable runner when
  selecting the runtime.
- **`umu-run`:** point `PROTONPATH` to the extracted directory:

  ```bash
  PROTONPATH="$HOME/runtimes/Nexus-Wineland-Wayland" umu-run game.exe
  ```

Launcher support for custom Proton builds can vary between versions. If a
launcher only accepts a Wine directory, use Steam or `umu-run` instead of
modifying the runtime layout.

## Wayland settings

In a Wayland session, Proton-Wineland normally enables Wine's native Wayland
driver. You can force it explicitly with Steam's per-game launch options:

```text
PROTON_ENABLE_WAYLAND=1 %command%
```

For another launcher, set `PROTON_ENABLE_WAYLAND=1` in the game's or runner's
environment.

To fall back to XWayland for one game:

```text
PROTON_ENABLE_WAYLAND=0 %command%
```

If native Wayland does not appear to be used, check that the runtime contains:

```text
files/lib/wine/x86_64-unix/winewayland.so
files/lib/wine/x86_64-windows/winewayland.drv
```

For diagnostic logs, set `PROTON_LOG=1`.

## Nexus Launcher compatibility

Nexus Launcher manages its runtimes inside a directory similar to:

```text
~/.local/share/nexus/runtimes/variants/<family>/
├── current.json
├── provenance/
├── receipts/
└── releases/
```

That directory is an internal, integrity-checked cache. Nexus Launcher expects
its managed runtime families to provide family manifests, build identities,
receipts, provenance records, and file hashes that match that cache format.

Nexus-Wineland-Wayland does **not** provide that managed family format. It
provides a Proton-compatible runtime directory. Therefore:

- Do not extract this release into `~/.local/share/nexus/runtimes/`.
- Do not replace a managed release inside `releases/`.
- Do not edit `current.json`, `receipts/`, or `provenance/`.
- Do not edit the SHA-256 or SHA-512 values to make an import pass.

Doing so triggers integrity or hash errors by design. Use the extracted
runtime with Steam, a custom Proton launcher, or `umu-run`. Supporting direct
import in Nexus Launcher would require a separate implementation that emits a
complete managed Nexus runtime family, rather than simply repackaging this
Proton runtime.

## Update and roll back

Each release is a snapshot of a Proton-Wineland release plus Nexus Runtime
components. To update:

1. Keep the current `Nexus-Wineland-Wayland` directory while testing the new
   release.
2. Download and verify the new archive.
3. Extract it to a new sibling directory, or replace the old directory after
   stopping games and launchers.
4. Point the launcher at the new directory and test a game.
5. Remove the previous copy only after confirming the update works.

To roll back, point the launcher back to the previous runtime directory. Keep
the old runtime until the new one has been tested with your application.

## Wine prefix notes

Changing the Proton/Wine build can upgrade or recreate the Wine prefix.

### Back up before updating

Close any application using the prefix, then copy it:

```bash
cp -a /path/to/prefix "/path/to/prefix.backup-$(date +%Y%m%d-%H%M%S)"
```

### Normal upgrade

Launch the application once with the new runtime. Proton upgrades the prefix in
place. Check the prefix version file:

```bash
cat /path/to/prefix/version
```

### Recreate a broken prefix

1. Move the broken prefix aside.
2. Launch the application once so Proton creates a new prefix.
3. Close the application.
4. Copy only user data from the backup:

   ```bash
   DATA='drive_c/users/steamuser/AppData/Roaming/<Application>'
   rm -rf "/path/to/new-prefix/$DATA"
   mkdir -p "$(dirname "/path/to/new-prefix/$DATA")"
   cp -a "/path/to/backup-prefix/$DATA" "/path/to/new-prefix/$DATA"
   ```

Do not copy `version`, `system.reg`, or `user.reg` from an old prefix into a
new one; those files are tied to the Wine build. Copy only the application's
user data.

If your launcher registers Xbox packages in the prefix, repeat that registration
after switching runtimes.

## Troubleshooting

### Checksum verification fails

The archive is incomplete or was modified. Download it again and rerun
`sha256sum -c` or `sha512sum -c` against the matching checksum file. Do not
install an archive that fails verification.

### Runtime is not listed by Steam

- Verify that `compatibilitytool.vdf`, `proton`, and `files/` are directly
  inside `compatibilitytools.d/Nexus-Wineland-Wayland/`.
- Check the path used for native or Flatpak Steam.
- Restart Steam after adding the runtime.
- Check that the archive was not extracted into a second nested directory.

### Wine uses XWayland

- Confirm that `files/lib/wine/x86_64-unix/winewayland.so` and
  `files/lib/wine/x86_64-windows/winewayland.drv` exist.
- Set `PROTON_ENABLE_WAYLAND=1` for the launch.
- Verify that the desktop session is actually running Wayland.

### Xbox package identity errors

Re-run the launcher's Xbox package registration step with the new runtime.
Verify that these files exist:

```text
XODUS_NEXUS_PATCH.json
files/share/xodus-nexus/compat/package-registration.exe
files/lib/wine/x86_64-windows/xgameruntime.dll
```

### A game fails with `ld-linux.so.2: could not open`

Install the 32-bit glibc package for your distribution, then try launching the
game again. You do not need to recreate the prefix.

### Nexus Launcher reports an integrity or hash error

This runtime is not a managed Nexus Launcher family. Do not edit files under
`~/.local/share/nexus/runtimes/`. Restore the Nexus Launcher-managed runtime
from its own Settings page, and use Nexus-Wineland-Wayland through Steam or a
custom Proton setting instead.

## Uninstall

Quit the launcher, remove the extracted runtime directory, and restart the
launcher. Prefixes and saves stored elsewhere are not removed by deleting the
runtime:

```bash
rm -rf "$HOME/.steam/root/compatibilitytools.d/Nexus-Wineland-Wayland"
```

Verify the path before running the command.

## Build from source

For local builds, source-tree layout, upstream resolution, and test commands,
see the [README](README.md#build-locally).
