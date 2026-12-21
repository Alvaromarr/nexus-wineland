# Local usage and maintenance

This document covers building Nexus-Wineland-Wayland locally, updating it
when upstream releases change, maintaining a Wine prefix, and rolling back
if needed.

## 1. Build locally

The local build script builds the hybrid runtime on any Linux x86_64 machine
with bash, curl, tar, xz, python3 and coreutils.

### Default mode: latest upstream releases

```bash
./scripts/build-local.sh
```

This script:

1. Resolves the latest stable Proton-Wineland and Nexus Runtime releases.
2. Downloads both archives and verifies their SHA-512 checksums.
3. Merges Proton-Wineland with the Nexus Xbox components.
4. Validates the merged runtime.
5. Packages the runtime as `Nexus-Wineland-Wayland-<wineland>-<nexus>-<variant>.tar.xz`.
6. Leaves an unpacked copy of the runtime ready to use.

Default output directory: `./build/`.

Useful options:

```bash
# Use the x86_64_v3 Proton-Wineland build
./scripts/build-local.sh --variant x86_64_v3

# Pin exact upstream releases
./scripts/build-local.sh \
  --proton-tag wineland-11.0-20261217 \
  --nexus-tag runtime-11.0-experimental-g5659d1c0

# Choose another output directory
./scripts/build-local.sh --output /tmp/nexus-wineland

# Keep the temporary extraction directory
./scripts/build-local.sh --keep-work
```

Main output files:

```text
build/
  Nexus-Wineland-Wayland/          unpacked runtime directory
  Nexus-Wineland-Wayland-*.tar.xz  release archive
  Nexus-Wineland-Wayland-*.tar.xz.sha256
  Nexus-Wineland-Wayland-*.tar.xz.sha512
  build-manifest.json
  release-notes.md
```

### Local-directory mode: no network access

If you already have extracted Proton-Wineland and Nexus Runtime directories,
pass both with `--proton-dir` and `--nexus-dir`:

```bash
./scripts/build-local.sh \
  --proton-dir /path/to/Proton-Wineland-11.0-20261217 \
  --nexus-dir /path/to/Nexus-Runtime-latest \
  --output /tmp/nexus-wineland-local
```

This mode does not download anything. By default it copies Proton-Wineland
into the output directory. Add `--link` to use hardlinks instead (faster and
uses less disk space, but shares file data with the source directories).

The runtime is placed at `<output>/Nexus-Wineland-Wayland`.

## 2. Updating when upstream changes

GitHub Actions builds new `x86_64` and `x86_64_v3` releases when
Proton-Wineland or Nexus Runtime publishes a new stable release.

To update a local installation:

1. Pull the latest repository changes.
2. Run `./scripts/build-local.sh` again (or download the latest release
   archive from GitHub).
3. Replace the old `Nexus-Wineland-Wayland` runtime directory with the new
   one.
4. Keep the previous runtime directory until you have confirmed that the runtime
   works correctly.

The hybrid runtime is a snapshot of the two upstream releases. Updating your
local copy is always an explicit step.

## 3. Wine prefix notes

Changing the Proton/Wine build can upgrade or recreate the Wine prefix.

### Back up before updating

Close any application using the prefix, then copy the prefix:

```bash
cp -a /path/to/prefix /path/to/prefix.backup-$(date +%Y%m%d-%H%M%S)
```

### Normal upgrade

Launch your application once with the new runtime. Proton upgrades the prefix
in place. Check the prefix version file:

```bash
cat /path/to/prefix/version
```

### Recreating a broken prefix

If the prefix fails after an upgrade:

1. Move the broken prefix aside.
2. Let Proton create and initialize a new prefix by launching the application
   once.
3. Close the application.
4. Copy your user data from the backup:

   ```bash
   DATA='drive_c/users/steamuser/AppData/Roaming/<Application>'
   rm -rf "/path/to/new-prefix/$DATA"
   mkdir -p "$(dirname "/path/to/new-prefix/$DATA")"
   cp -a "/path/to/backup-prefix/$DATA" "/path/to/new-prefix/$DATA"
   ```

Do not copy `version`, `system.reg` or `user.reg` from an old prefix to a new
one. Those files are specific to the Wine build. Only copy the user data
directory.

If your launcher registers Xbox packages in the prefix, re-run that
registration step after switching runtimes.

## 4. Rollback and troubleshooting

### Roll back the runtime

Keep the previous runtime directory and copy it back:

```bash
rm -rf /path/to/Nexus-Wineland-Wayland
mv /path/to/Nexus-Wineland-Wayland.previous /path/to/Nexus-Wineland-Wayland
```

You can also rebuild the previous pair of upstream releases with
`--proton-dir` and `--nexus-dir`.

### Common problems

- **Wine uses XWayland**: check that the runtime contains
  `files/lib/wine/x86_64-unix/winewayland.so` and that
  `PROTON_ENABLE_WAYLAND=1` is set for the launch.
- **Xbox package identity errors**: re-run the launcher's Xbox package
  registration step with the new runtime. Verify that
  `XODUS_NEXUS_PATCH.json`, `files/lib/wine/x86_64-windows/xgameruntime.dll`
  and `files/share/xodus-nexus/compat/package-registration.exe` exist.
