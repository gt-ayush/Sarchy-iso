# Sarchy ISO — Security First

Build your own bootable **Sarchy Linux** live ISO with a graphical Calamares installer that uninstalls itself after installation, leaving you with a clean systemd-free OS.

Sarchy is built on **Artix Linux** (Arch without systemd) and lets you choose among four init systems: **OpenRC, runit, s6, and dinit**. It is designed as a **lean security OS** — minimal base, hardened kernel, default-deny firewall, and security tools available on demand via the **BlackArch Linux repository**.

> Inspired by [arch-linux-calamares-installer](https://github.com/arch-linux-calamares-installer)

---

## Security-First Design

| Layer | Hardening |
|-------|-----------|
| **Kernel** | `sysctl.d/99-security.conf` — source routing disabled, reverse path filtering, SYN cookies, martian logging, restricted `ptrace`, hidden kernel pointers |
| **Network** | `iptables.rules` — default-deny INPUT/FORWARD, only loopback, established/related, SSH (22), ICMP allowed |
| **Packages** | `pacman.conf` — strict signature verification (`LocalFileSigLevel = Required`) |
| **Login** | Authorized-use warning banner (`/etc/issue`, `/etc/issue.live`) |
| **Tools** | `nmap`, `tcpdump`, `whois`, `dnsutils`, `openssh`, `gnupg`, `audit`, `rkhunter`, `lynis` pre-installed |
| **BlackArch** | Repository pre-configured; install additional security tools on demand (`pacman -S <tool>`) |

> ⚠️ All tools are for authorized security testing only. Use only on systems you own or have explicit written permission to assess.

---

## What this does

1. Builds a live ISO using [artools](https://github.com/artools/artools).
2. Boots into a live environment with a GUI (dwm + Calamares installer).
3. After you install to disk, the GUI and installer remove themselves — you get a minimal base, not a bloated desktop ISO.
4. You can add your own AUR packages and custom config files before building.

---

## Beginner Guide — Build Your First ISO

### Option A: Docker (recommended — works on any Arch/Artix host)

You don't need to install build tools on your system. Everything runs inside a container.

**1. Clone the repo**

```bash
git clone https://github.com/gt-ayush/Sarchy-iso.git
cd Sarchy-iso
```

**2. Build the Docker image**

```bash
sudo ./docker-build.sh
```

**3. Find your ISO**

When it finishes, the ISO appears in:

```
./Sarchy-Iso/sarchy-runit-YYYY.MM.DD-x86_64.iso
```

*(If you switched init systems in `build.sh`, the name changes accordingly, e.g. `sarchy-openrc-...iso`.)*

---

### Option B: Native (no Docker)

Run this directly on an Arch/Artix Linux host.

**1. Install dependencies**

```bash
sudo ./setup.sh
```

This installs `artools`, `iso-profiles`, keyrings, and creates symlinks.

**2. Run the build**

```bash
cd sarchyiso/artools-workspace/iso-profiles
./build.sh
```

**3. Find your ISO**

The finished image ends up under the build output directory (set by artools, typically inside `build/` or `work/` relative to the profile folder).

---

## Choose Your Init System

Edit `sarchyiso/artools-workspace/iso-profiles/build.sh`:

```bash
#init=dinit
#init=openrc
init=runit
#init=s6
#init=suite66
```

Comment out `init=runit` and uncomment the one you want:

| Init | Uncomment |
|------|-----------|
| runit (default) | `init=runit` |
| openrc | `init=openrc` |
| s6 | `init=s6` |
| dinit | `init=dinit` |
| suite66 | `init=suite66` |

Then rebuild.

---

## Add Your Own Packages

Create a file named `AUR_PACKAGES` in the repo root (next to `README.md`) and list one package name per line:

```
# AUR_PACKAGES
firefox
vim
neofetch
```

These are built and installed into the live rootfs automatically during the build.

---

## 🔐 BlackArch Security Repository (Security Tools on Demand)

Sarchy is designed as a **lean security OS**. It does **not** ship thousands of preinstalled tools. Instead, the **BlackArch Linux repository** is pre-configured so you can install individual security tools only when you need them.

### Enable BlackArch after booting into the live ISO

```bash
# 1. Uncomment the BlackArch repo in pacman.conf
sudo sed -i 's/^#\[blackarch\]/[blackarch]/' /etc/pacman.conf
sudo sed -i 's/^#Include = \/etc\/pacman.d\/blackarch-mirrorlist/Include = \/etc\/pacman.d\/blackarch-mirrorlist/' /etc/pacman.conf

# 2. Sync the BlackArch database
sudo pacman -Sy

# 3. Install a tool (example: nmap)
sudo pacman -S blackarch-scanner
```

### Available mirrorlist

The mirrorlist is at `/etc/pacman.d/blackarch-mirrorlist`. Uncomment a mirror closest to you for faster downloads.

### BlackArch categories

BlackArch tools are grouped into categories (e.g. `blackarch-scanner`, `blackarch-sniffer`, `blackarch-webapp`, `blackarch-forensic`). Install a whole category at once:

```bash
sudo pacman -S blackarch-scanner
```

> ⚠️ BlackArch tools are for authorized security testing only. Use only on systems you own or have explicit permission to test.

---

## How It's Made (Build Diagram)

```mermaid
flowchart TD
    A[Host: Arch/Artix Linux] --> B[Install artools & deps<br/>setup.sh]
    B --> C[Edit build.sh<br/>pick init: runit/openrc/s6/dinit]
    C --> D[Optional: add AUR_PACKAGES list]
    D --> E[Run build.sh<br/>or docker-build.sh]
    E --> F[buildiso creates live rootfs]
    F --> G[Install base + Calamares installer]
    G --> H[Live ISO boots to GUI]
    H --> I[User installs to disk<br/>Calamares removes GUI & installer]
    I --> J[Clean Sarchy system on disk]
    J --> K[Output: ./Sarchy-Iso/*.iso]
```

### Text version of the flow

```
Host (Arch/Artix)
    │
    ▼
Install artools + keyrings  (setup.sh)
    │
    ▼
Edit init system            (build.sh: runit | openrc | s6 | dinit | suite66)
    │
    ▼
Add custom AUR packages     (AUR_PACKAGES file, optional)
    │
    ▼
Run build                   (./build.sh  or  ./docker-build.sh)
    │
    ▼
buildiso builds live rootfs
    │
    ▼
Installs Calamares + dwm GUI
    │
    ▼
LIVE ISO boots
    │
    ▼
You install to disk
    │
    ▼
Calamares removes itself + GUI
    │
    ▼
Clean installed Sarchy system
    │
    ▼
ISO file ready: ./Sarchy-Iso/sarchy-<init>-<date>-x86_64.iso
```

---

## Output

- Docker method: `./Sarchy-Iso/sarchy-runit-YYYY.MM.DD-x86_64.iso`
- Native method: wherever `buildiso` places it under the profile's build/work directory

Flash the `.iso` to a USB with `dd`, BalenaEtcher, or Ventoy, then boot it.

---

## Need help?

Discord: https://discord.gg/JNH5Wwv9c2

---

## Files you will touch

| File | Purpose |
|------|---------|
| `build.sh` | Pick init system, run the build |
| `AUR_PACKAGES` | Your extra packages (create this file) |
| `base/root-overlay/` | Files dropped into the live ISO rootfs |
| `common/Packages-base` | Base package list |
| `config/sartools/pacman-default.conf` | Pacman repos for the build container |
| `docker-build.sh` | Docker-based build script |
| `setup.sh` | Native dependency installer |
