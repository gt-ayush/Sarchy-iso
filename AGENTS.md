# Sarchy-iso — Agent Guide

This repository builds a custom Artix Linux live ISO ("Sarchy") using `artools` (`buildiso`) and a custom GitHub Releases package repository (`sarchy-repo`). **Use Artix Linux and `artools` conventions as the authoritative reference** and prefer clean chroot/overlay mechanisms over ad-hoc runtime patches inside booted ISOs.

## Documentation & References (read first)

- Artix Wiki (`artools` / `buildiso`): https://wiki.artixlinux.org/Main/Artools
- Artix Wiki (Runit init & services): https://wiki.artixlinux.org/Main/Runit
- Arch Wiki (`pacman` & `pacman-key`): https://wiki.archlinux.org/title/Pacman/Package_signing
- Custom package repo (`sarchy-repo`): https://github.com/gt-ayush/sarchy-repo (`releases/download/repo`)
- ISO build repo (`Sarchy-iso`): https://github.com/gt-ayush/Sarchy-iso

## Key Facts (architecture & build pipeline)

- **Target OS & Init:** Artix Linux (`x86_64`) using **`runit`** (`runit-init`, `elogind-runit`, and `*-runit` service packages — never `dinit`, `openrc`, or `s6`).
- **Build Environment:** Executed inside a `--privileged` Podman container (`localhost/artix-build:latest`) using `artools` (`buildiso`) and `artix-chroot`.
- **Entry Point:** `build.sh` orchestrates profile preparation, `buildiso` rootfs/squashfs/iso steps, rootfs cleanup, and custom repository package installation.
- **Rootfs Path:** `/var/lib/artools/buildiso/<profile>/artix/rootfs` (e.g., `/var/lib/artools/buildiso/base/artix/rootfs`), packed into `LiveOS/rootfs.img` via `mksquashfs`.
- **Custom Repository (`sarchy-repo`):**
  - URL: `https://github.com/gt-ayush/sarchy-repo/releases/download/repo`
  - `SigLevel = Required TrustedOnly`
  - GPG Key Fingerprint: `0B71295264C552D92247710DBA492ABDFDA5BC4E`
  - Packages: `sarchy-keyring` (ships keyring files under `/usr/share/pacman/keyrings/` without an install script) and `sarchy-branding` (ships OS metadata, wallpaper, icons, and optional GRUB, Plymouth, and SDDM themes).
- **Live Session Defaults:** Boots as `liveuser` (`hostname: sarchy`), with `LOGO=sarchy` in `/etc/os-release`.

## Project Decisions / Build Notes

- **Fix keyring trust at build time, never manually post-boot:** Because `sarchy-keyring` has `Install Script : No`, simply installing the package does not initialize or locally sign `0B71295264C552D92247710DBA492ABDFDA5BC4E` in `/etc/pacman.d/gnupg`. Always run `pacman-key --add` and `pacman-key --lsign-key` inside `artix-chroot "$ROOTFS"` **before** `mksquashfs` / `buildiso -p <profile> -sc` generates `rootfs.img`.
- **Always pass `--overwrite` when installing `sarchy-keyring`:** Pre-existing keyring files (`/usr/share/pacman/keyrings/sarchy.gpg` or `sarchy-trusted`) placed by overlays or bootstrap steps cause `pacman` to abort with `exists in filesystem`. Install with `--overwrite '/usr/share/pacman/keyrings/sarchy*'`.
- **Strip retired `[community]` and dead mirrors in both host container and target rootfs:** Artix retired `[community]` (returns 404) and `mirrors.rit.edu` frequently times out. Sanitize `/etc/pacman.conf` and `/etc/pacman.d/mirrorlist` before `basestrap` or `pacman -Syy`.
- **Keep `[sarchy-repo]` out of the outer container during `basestrap`:** `github.com` release redirects can hit `libcurl` 10-second timeouts during initial `basestrap`. Bootstrap base packages from `system`/`world`/`galaxy` first, then append `[sarchy-repo]` to `$ROOTFS/etc/pacman.conf` and retry `pacman -Syy` inside `artix-chroot`.

## Known Pitfalls (diagnosed previously)

- **`error: sarchy-repo: key "0B71295264C552D92247710DBA492ABDFDA5BC4E" is unknown` in booted ISO:**
  - *Cause:* Either `sarchy-keyring` failed to install due to a file conflict, or `sarchy-keyring` installed (`Install Script : No`) without `pacman-key --add` + `pacman-key --lsign-key` being executed in `$ROOTFS` prior to SquashFS creation. Since the key is not on public keyservers, remote lookup fails.
  - *Fix:* In `build.sh`, install `sarchy-keyring` with `--overwrite '/usr/share/pacman/keyrings/sarchy*'`, add `/usr/share/pacman/keyrings/sarchy.gpg` to `pacman-key`, run `pacman-key --lsign-key 0B71295264C552D92247710DBA492ABDFDA5BC4E`, and run `pacman -Syy` inside `$ROOTFS` before `mksquashfs`.
- **`sarchy-keyring: /usr/share/pacman/keyrings/sarchy-trusted exists in filesystem` (or `sarchy.gpg`):**
  - *Cause:* Keyring files were copied into `$ROOTFS/usr/share/pacman/keyrings/` before `pacman` installed `sarchy-keyring`.
  - *Fix:* Use `--overwrite '/usr/share/pacman/keyrings/sarchy*'` on the `pacman -S` command installing `sarchy-keyring`.
- **`error: could not determine cachedir mount point ... (not enough free disk space)` inside container chroot:**
  - *Cause:* Podman overlay/virtual mount points confuse `pacman`'s `CheckSpace` check inside `artix-chroot`.
  - *Fix:* Comment out `CheckSpace` (`sed -i 's/^[[:space:]]*CheckSpace/#CheckSpace/' "$ROOTFS/etc/pacman.conf"`) during chroot operations (re-enable if desired before final SquashFS).
- **`dinit` vs. `runit` / `elogind` conflict during `basestrap`:**
  - *Cause:* Default provider selection pulls `elogind-dinit`, colliding with `runit`.
  - *Fix:* Explicitly specify `runit elogind-runit` (and pipe provider choices if prompted, e.g., `printf "4\n1\n"`).
- **`gcc-libs` vs. `libgcc`/`libgomp`/`libstdc++` or `GLIBC_ABI_DT_RELR` errors on legacy container images:**
  - *Cause:* Partial upgrades or split-package transitions in outdated Artix base images.
  - *Fix:* Use up-to-date `localhost/artix-build:latest`; if upgrading an older image, only `--overwrite` the specific `/usr/lib/lib{gcc_s,gomp,stdc++}.so*` files.

## Plan (current & upcoming work)

1. **Bake `sarchy-repo` trust into `build.sh` (current)**
   - [x] Verify `sarchy-keyring` and `sarchy-branding` install cleanly in a Podman `artix-chroot` test environment.
   - [ ] Ensure `build.sh` installs `sarchy-keyring` + `sarchy-branding` with `--overwrite '/usr/share/pacman/keyrings/sarchy*'`, runs `pacman-key --add` + `pacman-key --lsign-key 0B71295264C552D92247710DBA492ABDFDA5BC4E`, and syncs `pacman -Syy` **before** `buildiso -p base -sc` / `mksquashfs`.
   - [ ] Rebuild the ISO and verify in QEMU that `su` -> `pacman -Sy fastfetch` succeeds out of the box without key errors.

2. **Branding integration (GRUB, SDDM, Plymouth)**
   - [ ] Inspect `pacman -Ql sarchy-branding` inside `$ROOTFS` to confirm exact asset paths.
   - [ ] Configure SDDM (`sddm.conf.d`) to activate the `sarchy-branding` display manager theme while preserving live autologin.
   - [ ] Configure GRUB theme paths in the ISO bootloader configuration and test both BIOS and UEFI boot in QEMU.
   - [ ] Add `plymouth` + `plymouth-runit` (if desired) and enable the `sarchy-branding` boot splash theme in initcpio/kernel parameters.

3. **Profile & Desktop Polish**
   - [ ] Verify all `runit` services in the profile (note `metalog` warning vs. `syslog-ng`) are intentional and clean.
   - [ ] Validate live user permissions, desktop defaults, and installer workflow.

## Agent Workflow & Verification

- **Isolate chroot tests before editing `build.sh`:** Use `/tmp/test-chroot` inside `localhost/artix-build:latest` for fast package/keyring experiments before running full `buildiso` builds.
- **Check build logs sequentially:** Distinguish between **mirror/network timeouts**, **`pacman` file/dependency conflicts**, **GnuPG keyring/trust errors**, and **`mkinitcpio`/`mksquashfs` packaging warnings**.
- **Test every rebuilt ISO in QEMU before hardware/USB flashing:**
  - BIOS boot:
    ```bash
    qemu-system-x86_64 -enable-kvm -cpu host -m 4G -smp 4 -cdrom /var/lib/artools/buildiso/base/iso/sarchy-*.iso -boot d
    ```
  - UEFI boot:
    ```bash
    qemu-system-x86_64 -enable-kvm -cpu host -m 4G -smp 4 -bios /usr/share/ovmf/x64/OVMF.fd -cdrom /var/lib/artools/buildiso/base/iso/sarchy-*.iso -boot d
    ```
  - Inside the booted VM, verify: `pacman -Qi sarchy-keyring sarchy-branding`, `su` -> `pacman -Sy fastfetch`, display manager theme, and network connectivity.