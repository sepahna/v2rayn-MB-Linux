# Barani Core — Linux Edition

[فارسی](README.md) | [Latest stable](https://github.com/sepahna/v2rayn-MB-Linux/releases/latest) | [All releases / previews](https://github.com/sepahna/v2rayn-MB-Linux/releases)

Self-contained x86_64 desktop client. No separate .NET runtime installation is needed.

## Stable 7.25.17

Based on the Windows 7.25.17 source with the Linux Avalonia overlay. Fixes duplicate free profiles, improves the collapsible sidebar and update notice, and retains the four dashboard slides and traffic statistics. Shared service, free subscription, traffic and headless startup checks passed. The approved preview DEB and portable binaries are unchanged. VPN/TUN and desktop-specific behavior still vary by system.

[Official 7.25.17 release](https://github.com/sepahna/v2rayn-MB-Linux/releases/tag/7.25.17)

## One-command smart install / update

Run as a regular user on supported x86_64 Linux distributions:

```bash
curl -fsSLo install.sh https://raw.githubusercontent.com/sepahna/v2rayn-MB-Linux/master/install.sh && bash install.sh
```

If curl is missing, install it first. Inspect the downloaded script with `less install.sh` if desired. The installer detects the distribution, installs prerequisites, verifies release SHA-256 metadata, backs up known configuration directories and installs the appropriate DEB, Arch or user-local portable package. Close the VPN client before updating and rerun the same command. Use `bash install.sh --preview` for prereleases or `bash install.sh --check` to check availability (bootstrap dependencies may still be installed). Equal package numbers across channels require manual switching. Real-system testing across all distributions is still pending.


The installer displays eight numbered stages and curl's live download percentage, received size, average speed and estimated remaining time. After installation, open Barani Core from the application menu or follow the printed terminal command. Sudo password characters are not displayed while typing.

## Manual install / download

Install curl, Python 3 and coreutils using your distribution's package manager. As a normal user:

```bash
curl -fsSLo download-linux.sh https://raw.githubusercontent.com/sepahna/v2rayn-MB-Linux/master/scripts/download-linux.sh
less download-linux.sh
bash download-linux.sh --stable deb
```

Use `arch` for Arch/CachyOS/Manjaro or `portable` for Fedora/openSUSE and other distributions. Replace `--stable` with `--preview` only if you intend to test a prerelease. The downloader resolves the release dynamically, verifies the asset SHA-256 from GitHub metadata and prints its download directory. It does not install anything.

Change into the printed directory:

| Distribution | Install |
|---|---|
| Ubuntu/Debian/Mint/Zorin | `sudo apt install ./*.deb` |
| Arch/CachyOS | Review PKGBUILD, then `makepkg -si` as a regular user |
| Portable | `tar -xzf barani-core-linux-x64.tar.gz`, then `cd barani-core && ./barani-core` |

Arch requires base-devel. Older PKGBUILD files may skip the source checksum; inspect the file and independently verify the matching portable archive. The stable 7.25.17 PKGBUILD includes a source checksum.

## Update safely

Disconnect VPN and completely exit Barani Core. Back up your configurations before updating, using the application's Backup & Restore feature and/or copying the following directories if they exist: `/opt/barani-core/guiConfigs`, `~/.local/share/barani-core/guiConfigs`, `~/.local/share/v2rayN/guiConfigs`, and the old portable installation's guiConfigs. Respect custom BARANI_DATA_DIR or XDG_DATA_HOME settings. Store backups privately.

Repeat the download and installation steps using the same packaging method. Extract portable updates into a new directory. Versions 7.25.16 and 7.25.17 support user-local data storage and copies readable old settings on first launch without deleting the original; migration still needs real-system validation. Verify profiles and connectivity before deleting backups. Avoid downgrading preview data into an older stable release.

For isolated testing of the portable preview: `BARANI_DATA_DIR="$HOME/.local/share/barani-preview" ./barani-core`.

Use Help / Check Update for core and Geo database updates in 7.25.17. Use the Linux release packages for complete application updates.

## Uninstall / troubleshooting

DEB: `sudo apt remove barani-core`. Arch: `sudo pacman -R barani-core`. Portable: close the program, back up settings, then remove the extracted application directory. Do not remove personal data unless intentional.

Run `barani-core` in a terminal to see errors. For missing runtime libraries in portable builds, use `ldd ./v2rayN | grep 'not found'`. TUN permissions vary by distribution; do not routinely run the entire application as root. Report problems at [Issues](https://github.com/sepahna/v2rayn-MB-Linux/issues) after removing private configuration details.

AppImage and prebuilt Arch packages are not yet available.
