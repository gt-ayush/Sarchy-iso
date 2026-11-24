# Sarchy Repo Integration — Build Diagram

## Overview

This diagram shows how `sarchy-keyring` and `sarchy-branding` packages from `sarchy-repo` are integrated into the Sarchy-iso build system.

```text
┌─────────────────────────────────────────────────────────────────────────────┐
│                    SARCHY-ISO BUILD PIPELINE                                │
└─────────────────────────────────────────────────────────────────────────────┘

┌─────────────┐      ┌─────────────────┐      ┌──────────────────────────┐
│   Dockerfile│      │   build.sh      │      │   root-overlay/          │
│  (Container)│      │   (Build Script)│      │   (Files overlayed into  │
│             │      │                 │      │   rootfs after pkgs)     │
└─────────────┘      └─────────────────┘      └──────────────────────────┘
         │                   │                          │
         │                   │                          │
         ▼                   ▼                          ▼
┌─────────────┐      ┌─────────────────┐      ┌──────────────────────────┐
│ 1. Adds     │      │ 3. buildiso -x  │      │ 4. Files copied into     │
│    [sarchy- │      │    builds       │      │    rootfs:               │
│    repo] to │      │    rootfs       │      │    - usr/share/pacman/   │
│    /etc/    │      │    packages     │      │      keyrings/sarchy.gpg │
│    pacman.  │      │    from         │      │    - usr/share/pacman/   │
│    conf     │      │    profile.yaml │      │      keyrings/sarchy-    │
│             │      │    + Packages-  │      │      trusted             │
│ 2. Downloads│      │    base         │      │                          │
│    sarchy.  │      │    lists        │      │                          │
│    gpg key  │      │               ↓ │      │                          │
│     from    │      │   Rootfs has    │      │                          │
│   GitHub    │      │   no sarchy-    │      │                          │
│     repo    │      │    packages yet │      │                          │
└─────────────┘      └─────────────────┘      └──────────────────────────┘
         │                   │                          │
         │                   │                          │
         ▼                   ▼                          ▼
┌─────────────┐      ┌─────────────────┐      ┌──────────────────────────┐
│ 5. sarchy.  │      │ 6. build.sh     │      │ 7. buildiso -sc & -bc    │
│    keyring  │      │   chroot step:  │      │   SquashFS + bootfs      │
│    added to │      │    - Copy       │      │   created successfully   │
│    contain- │      │      sarchy.gpg │      │                          │
│    er       │      │      to rootfs  │      │                          │
│    keyrings │      │      dir        │      │                          │
│             │      │    - artix-     │      │                          │
│ 6. sarchy-  │      │      chroot:    │      │                          │
│    keyring  │      │      --add key  │      │                          │
│    installed│      │      --sign key │      │                          │
│    in conta-│      │      --populate │      │                          │
│    iner     │      │      sarchy     │      │                          │
│             │      │    - pacman -S  │      │                          │
│ 7. sarchy-  │      │      sarchy-    │      │                          │
│    branding │      │      keyring    │      │                          │
│    installed│      │      sarchy-    │      │                          │
│    in conta-│      │      branding   │      │                          │
│    iner     │      │      --overwrite│      │                          │
│             │      │               ↓ │      │                          │
└─────────────┘      └─────────────────┘      └──────────────────────────┘
         │                   │                          │
         │                   ▼                          ▼
         │      ┌──────────────────────────┐         │
         │      │  ISO Built Successfully  │         │
         │      │  with sarchy branding,   │         │
         │      │  sarty-keyring, satch    │         │
         │      │  os-release="Sarchy"     │         │
         │      └──────────────────────────┘         │
         │                                           │
         └───────────────────────────────────────────┘
```

---

## Detailed Step-by-Step Flow

```
Step 1: DOCKERFILE (Container Setup)
┌─────────────────────────────────────────────────────────────────────┐
│                                                                     │
│  RUN printf "\n[sarchy-repo]\nSigLevel = Optional TrustAll\n"      │
│  Server = https://github.com/gt-ayush/sarchy-repo/releases/download │
│  repo\n" >> /etc/pacman.conf                                        │
│                                                                     │
│  RUN curl -fsSL .../sarchy.gpg -o /usr/share/pacman/keyrings/      │
│          sarchy.gpg                                                 │
│  RUN pacman-key --add /usr/share/pacman/keyrings/sarchy.gpg        │
│  RUN pacman-key --lsign-key 0B71295264C552D92247710DBA492ABDFDA5BC4E│
│  RUN pacman -S --noconfirm --needed sarchy-keyring sarchy-branding │
│                                                                     │
└─────────────────────────────────────────────────────────────────────┘
                              │
                              ▼
┌─────────────────────────────────────────────────────────────────────┐
│                                                                     │
│  Step 2: buildiso -x (Build Rootfs)                                │
│                                                                     │
│  • base/profile.yaml lists packages to install                     │
  • sarchy-keyring & sarchy-branding NOT in profile.yaml             │
    (they can't be installed yet - sarchy-repo not configured        │
     in rootfs pacman.conf yet)                                      │
│                                                                     │
│  → Rootfs built WITHOUT sarchy packages                           │
│                                                                     │
└─────────────────────────────────────────────────────────────────────┘
                              │
                              ▼
┌─────────────────────────────────────────────────────────────────────┐
│                                                                     │
│  Step 3: Rootfs Cleanup + sarchy Install (in build.sh)             │
│                                                                     │
│  a) Remove [community] repo from rootfs pacman.conf                 │
│  b) Remove mirrors.rit.edu from rootfs mirrorlist                  │
│  c) Disable CheckSpace (overlay mount issue)                       │
│                                                                     │
│  c) Copy sarchy.gpg to rootfs keyrings dir:                        │
│     cp /usr/share/pacman/keyrings/sarchy.gpg                        │
│         "${chroot_dir}/usr/share/pacman/keyrings/sarchy.gpg"        │
│                                                                     │
│  d) artix-chroot into rootfs:                                      │
│     pacman-key --init                                               │
│     pacman-key --populate artix                                     │
│     pacman-key --populate archlinux                                 │
│     pacman-key --add /usr/share/pacman/keyrings/sarchy.gpg         │
│     pacman-key --lsign-key 0B71295264C552D92247710DBA492ABDFDA5BC4E│
│     pacman -Syy                                                     │
│     pacman -S --noconfirm --overwrite "/usr/share/pacman/          │
│       keyrings/sarchy.gpg"                                          │
│             --overwrite "/usr/share/pacman/keyrings/sarchy-trusted"│
│       sarchy-keyring sarchy-branding                               │
│     pacman-key --populate sarchy                                   │
│                                                                     │
│  → sarchy-keyring & sarchy-branding INSTALLED in rootfs            │
│                                                                     │
└─────────────────────────────────────────────────────────────────────┘
                              │
                              ▼
┌─────────────────────────────────────────────────────────────────────┐
│                                                                     │
│  Step 4: buildiso -sc & -bc (SquashFS + Bootfs)                     │
│                                                                     │
│  • Rootfs (with sarchy packages) → SquashFS image                   │
│  • Bootfs created with kernel & initramfs                          │
│                                                                     │
└─────────────────────────────────────────────────────────────────────┘
                              │
                              ▼
┌─────────────────────────────────────────────────────────────────────┐
│                                                                     │
│  Step 5: buildiso -zc (Create ISO)                                 │
│                                                                     │
│  • Rootfs + Bootfs → ISO image                                      │
│  • ISO contains:                                                    │
│    - sarchy-keyring (trusted GPG key for sarchy-repo)               │
│    - sarchy-branding (wallpaper, GRUB theme, SDDM theme,            │
│                        icons, Plymouth theme)                       │
│    - /etc/os-release → "NAME=Sarchy", "ID=sarchy"                   │
│    - /etc/lsb-release → "DISTRIB_ID=Sarchy"                         │
│    - /etc/hostname → "sarchy"                                       │
│                                                                     │
└─────────────────────────────────────────────────────────────────────┘
```

---

## Key Files Modified

| File | Purpose |
|------|---------|
| `Dockerfile` | Adds `[sarchy-repo]` to container pacman.conf, downloads `sarchy.gpg`, installs `sarchy-keyring` + `sarchy-branding` in container |
| `build.sh` | After `buildiso -x`: copies `sarchy.gpg` to rootfs keyrings, runs `pacman-key --add`/`--lsign-key`/`--populate sarchy`, installs `sarchy-keyring` + `sarchy-branding` with `--overwrite` |
| `base/profile.yaml` | Rootfs package list (sarchy packages NOT listed here — installed via build.sh instead) |
| `base/root-overlay/etc/pacman.conf` | `[sarchy-repo]` block added so live ISO has repo access |
| `base/root-overlay/etc/os-release` | `NAME="Sarchy"`, `ID=sarchy` |
| `base/root-overlay/etc/lsb-release` | `DISTRIB_ID=Sarchy` |
| `common/Packages-base` | `sarchy-branding` replaces `artix-branding-base` |
| `base/root-overlay/usr/share/pacman/keyrings/sarchy.gpg` | Sarchy GPG public key (copied from sarchy-repo) |
| `base/root-overlay/usr/share/pacman/keyrings/sarchy-trusted` | Sarchy trusted keys |

---

## Why This Approach?

```
┌─────────────────────────────────────────────────────────────────────┐
│  PROBLEM                                                            │
│  ─────────                                                          │
│  sarchy-keyring & sarchy-branding CANNOT be in profile.yaml         │
│  package list because:                                              │
│                                                                     │
│  1. buildiso -x installs packages BEFORE root-overlay files         │
│     are copied to rootfs                                            │
│  2. Without sarchy-repo in rootfs pacman.conf, pacman can't         │
│     find sarchy-* packages                                          │
│  3. Without sarchy.gpg in rootfs, pacman can't verify packages      │
│                                                                     │
│  SOLUTION                                                           │
│  ────────                                                           │
│  Install sarchy packages AFTER buildiso -x, via build.sh            │
│  chroot step, when:                                                 │
│  - root-overlay files (including pacman.conf with [sarchy-repo])   │
│    are already in rootfs                                            │
│  - sarchy.gpg is already in rootfs keyrings dir                    │
│                                                                     │
└─────────────────────────────────────────────────────────────────────┘
```

---

## Verification Commands

```bash
# Inside the built ISO (live session):
pacman -Qi sathy-keyring sarchy-branding
cat /etc/os-release
cat /etc/lsb-release
cat /etc/hostname
ls /usr/share/backgrounds/sarchy/
ls /usr/share/grub/themes/sarchy/
ls /usr/share/sddm/themes/sarchy/
ls /usr/share/plymouth/themes/sarchy/
```
