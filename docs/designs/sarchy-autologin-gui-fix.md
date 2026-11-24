# Sarchy-iso: Fix Autologin and GUI Not Working — Concept Brief

**Target:** live ISO boot — user `liveuser` should be logged in automatically and a graphical desktop (Xfce) should start so the Calamares installer can be used.
**Reported problem:** autologin does not work; GUI does not start.
**Builder constraint:** the person requesting the fix cannot run `sudo` on the host, so they cannot run `docker-build.sh` or `setup.sh` and cannot build or test the ISO personally.

---

## Reviewer Status

| Reviewer | Status |
| --- | --- |
| `egm-design` | not run |
| `egm-codebase-details` | not run |
| `egm-zoom-out` | not run |
| `egm-comprehension` | not run |
| `egm-implementation-readiness` | not run |
| `egm-structural` | not run |

All six Goldfish lenses were requested but could not execute: this session is itself a subagent, and the environment's subagent depth limit blocks nested spawning. Both the initial spawn and one retry per reviewer failed with "Subagent depth limit reached". This brief is therefore compiled directly from repository inspection by the synthesizer, written from all six lenses' perspectives (design risk, codebase accuracy, simplicity, comprehension, implementation readiness, structure).

---

## Overview

Sarchy-iso builds a bootable Artix Linux ISO with a graphical Calamares installer, using `artools` inside Docker (`docker-build.sh`, `Dockerfile`) or on the host (`setup.sh`). The live session is defined in `sarchyiso/artools-workspace/iso-profiles/sarchy/profile.yaml`: user `liveuser` (password `liveuser`), `autologin: true`, services including `sddm` and `agetty-tty1`, and packages `sddm`, `xorg-server`, `xorg-xinit`, plus a partial Xfce set (`xfce4-panel`, `xfdesktop`, `xfce4-session`, `xfwm4`, `xfce4-settings`, `xfce4-terminal`). Files meant to override the built image live in `sarchy/root-overlay/`.

Intended end state: on boot, `liveuser` is logged in automatically and a graphical desktop is already running. Reported reality: neither autologin nor the GUI works.

---

## Analysis — What Is Wrong, Missing, or Risky

### 1. Init mismatch (most likely root cause)
`build.sh` line 6 sets `init=openrc` (active). `init=runit/dinit/s6/suite66` are commented out. Yet `root-overlay` contains runit service directories (`etc/runit/sv/agetty-tty1/`) and `profile.yaml` lists per-init packages including a `runit` section — but that section has no `sddm-runit`, and the `openrc` section (`profile.yaml` lines 41-45) has no `sddm-openrc` and no `elogind-openrc`.

What this means: under openrc, runit service directories are ignored, and SDDM has no openrc initscript package to start it. `elogind` provides the seat/logind service that Xorg and SDDM need to start a graphical session; without `elogind-openrc` (or equivalent) the graphical seat may not exist at all. Result: SDDM probably never starts, so autologin never happens and no GUI appears.

### 2. Two autologin mechanisms fighting each other
- `root-overlay/etc/sddm.conf.d/autologin.conf`: `[Autologin] User=liveuser Session=xfce` — tells SDDM to autologin `liveuser` into the `xfce` session.
- `root-overlay/etc/runit/sv/agetty-tty1/conf` and `run`: `agetty --autologin liveuser --noclear tty1` — tells a getty on tty1 to autologin `liveuser` into a text console.

If SDDM starts, it typically owns virtual terminal 1 (tty1); agetty on tty1 then conflicts with SDDM or sits unused. If SDDM does not start (see #1), agetty logs `liveuser` into a plain text console, but nothing starts X automatically — there is no `.xinitrc`, no `.bash_profile`/`.zprofile` that runs `startx`, and no autostart entry. Either way, the user ends up with no GUI. Exactly one autologin mechanism is needed, and it must lead directly into a graphical session.

### 3. SDDM session name is probably wrong
`autologin.conf` says `Session=xfce`. SDDM matches this against files in `/usr/share/xsessions/`. The desktop file shipped by `xfce4-session` may be named `xfce.desktop`, `xfce.desktop` is plausible but not guaranteed; if the name does not match exactly, SDDM autologin fails silently (black screen or return to login). This must be verified against the installed package, not guessed.

### 4. Incomplete graphical stack
The rootfs package list has Xfce pieces but no `xfce4` meta-package and no guarantee that `startxfce4` or a usable session file exists. `xorg-xinit` is present, but there is no `.xinitrc` anywhere in the overlay, and no mechanism to launch `startx` after console autologin. There is also no polkit/dbus user-session guarantee beyond what packages pull in as dependencies.

### 5. Customization hook is dead code
`build.sh` `_make_customize_chroot()` runs `sarchy/root-overlay/root/customize_chroot.sh` if it exists. The overlay contains only `etc/` and `usr/` — there is no `root/` directory, so `customize_chroot.sh` is missing and the hook silently does nothing. No post-rootfs customization runs at build time.

### 6. `alci-final` deletes the live user after install
`root-overlay/usr/local/bin/alci-final` line 33 runs `userdel --remove liveuser`. This is expected for the installed system (the installer removes the live user), but it means autologin configuration only matters for the live ISO session itself, not for the installed system. The fix should not try to make the installed system autologin.

### 7. The requester cannot build or test
`docker-build.sh` requires root (EUID check, line 4) and `setup.sh` requires `sudo`. The requester cannot run `sudo`. There is therefore no local verification loop: no one can build the ISO, boot it, and confirm the fix works. The fix must be reviewable as a patch/diff and verified by someone else with root access.

### Structural observations
- `root-overlay` has runit service dirs but the build uses openrc (asymmetric init support).
- `sddm.conf.d/` exists but no `sddm-openrc`/`sddm-runit` package is referenced anywhere.
- `pam.d/` contains only `su`; no SDDM or X display-manager PAM config is overridden.
- `build.sh` carries four commented-out init variants plus one active (line 6-9); `profile.yaml` carries `packages-init` sections for all four inits (lines 36-55).
- `alci-before`/`alci-all-cores`/`alci-final` scripts are installed into the overlay and self-delete after running (lines 19, 21, 38-39 of each).

---

## Goals vs Non-Goals

### Goals
1. **Autologin works:** `liveuser` is logged in automatically on live-ISO boot, through exactly one mechanism.
2. **GUI starts:** a graphical session (Xfce or a verified fallback) is running after autologin, without manual intervention.
3. **Calamares usable:** the graphical installer can be launched from the live desktop.
4. **Reviewable without building:** the fix is expressed as exact file edits so someone with root can apply, build, and verify it on the requester's behalf.
5. **Build stays reproducible:** `docker-build.sh` and `setup.sh` continue to work; init choice remains deliberate and consistent.

### Non-Goals
- Supporting all four init systems equally in this one fix; pick one and make the config match it.
- Making the *installed* system (after Calamares) autologin; `alci-final` removes `liveuser` by design.
- Building or testing the ISO ourselves; we cannot (no `sudo`).
- Adding a display manager if a simpler console + `startx` path is chosen and accepted.

---

## Alternatives Weighed

### A. Keep SDDM + Xfce, fix it (current intent)
- Add `sddm-openrc` and `elogind-openrc` to `profile.yaml` `packages-init.openrc`; keep `sddm` and `agetty-tty1` in the services list only if `agetty-tty1` is needed on a non-graphical VT (otherwise drop it to avoid the tty1 conflict); verify `Session=xfce` matches the actual `/usr/share/xsessions/*.desktop` file from `xfce4-session`; consider adding a `.xinitrc` fallback.
- Pros: matches the existing config intent; gives a proper graphical login consistent with the Calamares flow.
- Cons: more moving parts (seat manager, display manager initscript, session-name guessing); SDDM under openrc is the least-tested path here.

### B. Console autologin + `startx` (agetty-tty1 path)
- Switch `build.sh` to `init=runit` (runit service dirs already exist); keep `agetty-tty1 --autologin liveuser`; drop SDDM and `sddm.conf.d/autologin.conf`; add dotfiles (e.g., `/etc/skel/.bash_profile` or liveuser profile) that run `startx` when logging in on tty1.
- Pros: fewer components, no seat manager needed, easier to verify (text login is visible even if X fails).
- Cons: changes the active init (regresses openrc services already listed: NetworkManager, cupsd, etc. would need runit equivalents); `profile.yaml`'s `live-session.services` handling is written around artools' openrc/runit package mapping and may behave differently.

### C. No GUI on the live ISO (text-only, installer run manually)
- Drop autologin GUI entirely; boot to console and run Calamares from the terminal.
- Pros: simplest, most reliable, fewest dependencies.
- Cons: defeats the project's stated purpose (README: "bare bones Artix ISO ... with a GUI installer").

**Assessment:** Option A is the best fit if SDDM can be made to start under openrc; Option B is the safer fallback if SDDM keeps failing. Option C is not acceptable unless the project scope changes.

---

## Key Decisions

1. **Pick one init system and make everything match it.** `build.sh` already sets `openrc`; standardize on openrc for this fix and either remove or ignore the runit-only artifacts so nothing is silently contradictory.
2. **Pick one autologin mechanism.** Do not ship both SDDM autologin and agetty autologin. Recommend SDDM (Option A) with agetty-tty1 autologin removed/disabled, because SDDM owns the graphical VT and avoids a silent text-console fallback.
3. **Fix the SDDM session name.** Verify the real `.desktop` name in `/usr/share/xsessions/` (from `xfce4-session`) and set `Session=` to that exact name in `etc/sddm.conf.d/autologin.conf`.
4. **The requester cannot build.** The output of this phase is a reviewed patch plus exact verification steps for someone with root. No build verification is possible from this side.

---

## Staging for Next Steps

### Stage 1 — Decide (now)
Agree on init system (recommend openrc, per `build.sh` line 6), autologin path (recommend SDDM), and session-name verification method. No file edits yet.

### Stage 2 — Patch the build configuration
- `sarchyiso/artools-workspace/iso-profiles/sarchy/profile.yaml`:
  - Add `sddm-openrc` and `elogind-openrc` to `packages-init.openrc`.
  - Decide whether `agetty-tty1` stays in `live-session.services` (keep only if a text VT getty is wanted alongside SDDM; remove if SDDM owns tty1).
- `sarchyiso/artools-workspace/iso-profiles/sarchy/root-overlay/etc/sddm.conf.d/autologin.conf`:
  - Set `Session=` to the verified xsessions desktop name.
- `sarchyiso/artools-workspace/iso-profiles/sarchy/root-overlay/etc/runit/sv/agetty-tty1/`:
  - If SDDM is chosen, remove `--autologin` from `conf`/`run` or disable the service so it does not fight SDDM on tty1.
- Consider adding `sarchy/root-overlay/root/customize_chroot.sh` if any post-rootfs customization is needed (currently the hook at `build.sh:109` is skipped because the file is missing).

### Stage 3 — Add a visible fallback so failure is not silent
- Add `/etc/skel/.xinitrc` (or equivalent) that launches `startxfce4`, and a profile hook that runs `startx` on tty1 if SDDM is not running. This guarantees that if SDDM fails, the user still gets a graphical session instead of a black screen or a bare console.

### Stage 4 — External build and verification (someone with root)
- Apply the patch, run `docker-build.sh` (or `setup.sh` on a host with `sudo`).
- Boot the ISO in a VM.
- Verify: after boot, `liveuser` is logged in without a password; a graphical process (`X`, `xfce4-session`, or `sddm`) is running; Calamares launches from the desktop.
- If it fails, check in order: SDDM process running? `elogind` running? `/var/log/sddm.log` and `/var/log/Xorg.0.log` contents? Session name match?

### Stage 5 — Document
- Update `README.md` with: how to build, what autologin does, which init is active, and what to do when the GUI does not start (log files, session name check).
- Add troubleshooting section so the next reporter can diagnose without being a build engineer.

---

## Bottom Line

The likely cause is a chain of small mismatches, not one missing package: `build.sh` builds openrc, but the autologin GUI config assumes SDDM is running, SDDM has no openrc initscript package listed, `elogind-openrc` (seat management) is missing, a getty autologin on tty1 fights SDDM for the same virtual terminal, and the SDDM session name is a guess. Combined with the requester's inability to build or test, the fix must be delivered as an exact, reviewable patch with verification delegated to someone with root access.