# Concepts Brief — Fix sarchy GPG key trust not surviving into booted live ISO

**Mode:** BRAINSTORM
**Feature concept:** GPG key trust (0B71295264C552D92247710DBA492ABDFDA5BC4E) established in the build chroot does not survive `buildiso -p sarchy -sc` squashfs creation; in the booted live ISO, `pacman -S fastfetch` fails with "key ... is unknown".
**Date:** Wed Nov 25 2026
**Repo:** /home/ayush/Desktop/Sarchy-iso
**Target OS / Init:** Artix Linux x86_64, openrc (per `iso-profiles/build.sh` line 6)
**Build container:** privileged Docker (`docker-build.sh` builds `artix-build`, runs `--privileged`)

---

## Source files audited

| File | Relevance | Key line ranges |
| --- | --- | --- |
| `sarchyiso/sartools-workspace/iso-profiles/build.sh` | Profile build orchestration; trust block + squashfs step | 100–141 |
| `sarchyiso/sartools-workspace/iso-profiles/sarchy/root-overlay/etc/pacman.conf` | Live-ISO rootfs pacman.conf; `[sarchy-repo] SigLevel = Required TrustedOnly` | 113–115 |
| `docker-build.sh` | Outer container build wrapper | 1–63 |
| `Dockerfile` | Container image definition | 1–19 |
| `sarchyiso/sartools-workspace/iso-profiles/sarchy/profile.conf` | Live-session services / autologin | 1–14 |
| `sarchyiso/sartools-workspace/iso-profiles/sarchy/profile.yaml` | Live-user + rootfs package lists | 1–66 |
| `sarchyiso/sartools-workspace/iso-profiles/sarchy/Packages-Root` | Rootfs package manifest | 1–46 |
| `AGENTS.md` | Project decisions, known pitfalls, agent workflow | (external) |

---

## Problem statement (one sentence)

GPG trust for the sarchy repository key is established inside the build chroot via `pacman-key --add` / `--populate sarchy` / `--lsign-key 0B71...`, but that trust state (recorded in `/etc/pacman.d/gnupg/trustdb.gpg`) is not present in the booted live ISO, so `pacman -S fastfetch` against `[sarchy-repo]` (`SigLevel = Required TrustedOnly`) fails with "key is unknown".

---

## Lens: egm-design (Skeptical Architect — risk)

### Hypotheses for why trust is lost at `-sc`

1. **`buildiso -sc` squashes a pristine/regenerated rootfs, not the live modified chroot.** If `-x` installs into `chroot_dir` but `-sc` re-extracts rootfs from a clean baseline before squashing, all chroot-state changes (including `trustdb.gpg` and locally signed keys) are discarded. Risk: Blocker. Likelihood: high.
2. **`/etc/pacman.d/gnupg` is excluded from the squashfs or overwritten by a base overlay at `-sc` time.** `root-overlay` may not include `etc/pacman.d/gnupg/`, so even if trust exists in the chroot, nothing copies `trustdb.gpg`, `sarchy.gpg`, or `sarchy-trusted` into the overlay that gets squashed. Risk: Blocker. Likelihood: medium-high.
3. **Split trust context: trust established against one `pacman.conf`, validated against another.** The outer container's pacman.conf and the rootfs `pacman.conf` (root-overlay) are separate files. Trust built in the chroot may be keyed to the chroot's GPG dir, while the booted ISO validates against a freshly initialized (empty) GPG dir. Risk: Major. Likelihood: medium.
4. **`sarchy-keyring` has no install script.** Installing the package ships `/usr/share/pacman/keyrings/sarchy.gpg` and `sarchy-trusted` but never runs `pacman-key --add`/`--lsign-key`. Trust must be baked pre-squash; if `-sc` discards chroot state, the keyrings exist on disk but are never locally signed/trusted. Risk: Blocker. Likelihood: high (confirmed by AGENTS.md known pitfall).
5. **`trustdb.gpg` records local signatures, not keyrings.** `pacman-key --lsign-key` writes to `trustdb.gpg`. Keyrings (`.gpg` files) alone do not convey trust. If only keyrings are squashed but `trustdb.gpg` is not, trust is absent. Risk: Blocker. Likelihood: high.

### Most dangerous if wrong
Hypothesis 1: if the team assumes `-sc` squashes the live chroot but it actually rebuilds from pristine, all "copy trustdb into overlay" fixes are no-ops.

---

## Lens: egm-codebase-details (Pedantic Technical Quality Auditor)

### Fact table (file:line → behavior)

| File:line | Behavior |
| --- | --- |
| `build.sh:101` | `buildiso -i openrc -p sarchy -x` installs rootfs to `chroot_dir` |
| `build.sh:105–107` | Rootfs cleanup: removes `[community]`, `mirrors.rit.edu`, comments `CheckSpace` |
| `build.sh:111–123` | Trust block: `pacman-key --init`, `--populate artix/archlinux/sarchy`, `--add sarchy.gpg`, `--populate sarchy`, `--lsign-key 0B71...`, retry-loop `pacman -Syy`, retry-loop `pacman -S --overwrite ... sarchy-keyring sarchy-branding`, query + list-sigs |
| `build.sh:127` | Second trust pass: re-populates + `--lsign-key` + `pacman -Syy` |
| `build.sh:139` | `buildiso -i openrc -p sarchy -sc` creates squashfs `rootfs.img` |
| `build.sh:140` | `buildiso -bc` boot config |
| `build.sh:141` | `buildiso -zc` build ISO (exit 1 on failure) |
| `root-overlay/etc/pacman.conf:113–115` | `[sarchy-repo] SigLevel = Required TrustedOnly; Server = github releases` |
| `Dockerfile:1–18` | No `pacman-key` / `sarchy-repo` / sarchy trust references; outer-container trust NOT present (consistent with AGENTS.md) |
| `docker-build.sh:55–61` | `--privileged`, loop devices, `/var/lib/sartools` tmpfs 16G |

### Confirmed / contradicted claims vs AGENTS.md

- **"Fix keyring trust at build time ... before mksquashfs/buildiso -sc"** — CONFIRMED partially: trust block runs at lines 111–127, which is before `-sc` at line 139. However the *same* trust is re-run at line 127 after the `-x` install; nothing explicitly preserves it across `-sc`.
- **"Always pass --overwrite when installing sarchy-keyring"** — CONFIRMED: lines 120 uses `--overwrite` for `sarchy.gpg`, `sarchy-trusted`, and branding paths.
- **"Strip retired [community] and dead mirrors"** — CONFIRMED: lines 105–106 remove them from rootfs.
- **"Keep [sarchy-repo] out of outer container during basestrap"** — CONFIRMED: Dockerfile has no `[sarchy-repo]`; rootfs pacman.conf has it (line 113).
- **"trustdb.gpg survives -sc"** — NOT confirmed by any code; no explicit copy of `/etc/pacman.d/gnupg` into root-overlay or into chroot before `-sc` exists.

### Reuse opportunities
- `build.sh` already has a trust block (lines 111–127) — the fix is likely a *preservation/copy* step added before line 139, not a new trust mechanism.
- `root-overlay/etc/` and `root-overlay/usr/` exist — a natural place to bake `etc/pacman.d/gnupg/trustdb.gpg` if sartools has no automatic GPG-dir carryover.

---

## Lens: egm-zoom-out (Minimalism / YAGNI)

### Minimalist alternatives (ranked simplest first)

**Option 1 — Drop `[sarchy-repo]` from the live ISO rootfs entirely (YAGNI check).**
If `fastfetch`, `sarchy-branding`, and all live-session packages are already installed into rootfs via `Packages-Root` + `buildiso -x`, the live user never needs `[sarchy-repo]` at boot. Remove `[sarchy-repo]` from `root-overlay/etc/pacman.conf` (or set `SigLevel = Optional`), so trust is irrelevant in the live session. Enable `[sarchy-repo]` only post-install. Complexity eliminated: GPG trust survival problem disappears; no squashfs carryover needed. Risk: user cannot install *new* sarchy-repo packages in live session — acceptable for an ISO.

**Option 2 — Bake a static `trustdb.gpg` into `root-overlay/etc/pacman.d/gnupg/`.**
Export `trustdb.gpg` from a trusted build chroot once, commit it into `root-overlay/etc/pacman.d/gnupg/trustdb.gpg` alongside `sarchy.gpg`/`sarchy-trusted`. `-sc` squashes it verbatim. No runtime `pacman-key` needed because the key never rotates. Complexity eliminated: no chroot-state preservation logic.

**Option 3 — Re-establish trust at first boot (runit service / hook).**
A small root-run service on first boot runs `pacman-key --add /usr/share/pacman/keyrings/sarchy.gpg` + `--populate sarchy` + `--lsign-key`. Trade-off: liveuser has no sudo; service must run as root; adds runtime complexity the build-time fix avoids.

**Option 4 — Copy `/etc/pacman.d/gnupg` from chroot into root-overlay immediately before `-sc`.**
Add a step in `build.sh` between line 127 and 139 that copies the chroot's `trustdb.gpg` + sarchy keyrings into `root-overlay/etc/pacman.d/gnupg/` so `-sc` bakes them in. Minimal change to existing flow.

### Single simplest viable option
**Option 1** (drop `[sarchy-repo]` from live ISO rootfs) if post-install repo use is sufficient; otherwise **Option 2** (static `trustdb.gpg` overlay). Both avoid runtime hooks.

---

## Lens: egm-comprehension (Naive Reader — glossary & gaps)

### Glossary (plain English)

- **Artix Linux** — Arch-derived distribution; this ISO uses `openrc` init (not runit/dinit/s6 despite AGENTS.md mentioning runit as default Artix).
- **sartools / buildiso** — Build tooling for Artix ISOs. `-x` = install rootfs; `-sc` = create squashfs `rootfs.img`; `-bc` = boot config; `-zc` = build final ISO.
- **rootfs.img / squashfs / ISO** — `rootfs.img` is the compressed read-only filesystem image inside the ISO; squashfs is the compression format; the ISO is the bootable disc image.
- **chroot_dir** — `/var/lib/sartools/buildiso/sarchy/artix/rootfs`; lives *inside* the privileged container (bind-mounted to host via `docker-build.sh`), not on the host directly.
- **pacman-key** — Arch/Artix key management tool. `--init` creates GPG dir; `--populate` imports official packager keys; `--add` adds a key file; `--lsign-key` locally signs (trusts) a key.
- **trustdb.gpg** — GnuPG database recording which keys are locally trusted/signed. This is what `pacman-key --lsign-key` writes; losing it = losing trust.
- **SigLevel = Required TrustedOnly** — `pacman` requires package signatures and only accepts keys it locally trusts. Missing trust → "key is unknown" errors.
- **sarchy-keyring (Install Script: No)** — Package ships keyring files (`/usr/share/pacman/keyrings/sarchy.gpg`, `sarchy-trusted`) but runs no post-install script, so `pacman -S sarchy-keyring` alone does NOT establish trust.
- **sarchy-branding** — Ships OS metadata, wallpaper, icons, GRUB/Plymouth/SDDM themes.
- **0B71295264C552D92247710DBA492ABDFDA5BC4E** — GPG key fingerprint for sarchy-repo; not on public keyservers, so remote `pacman-key --recv-keys` fails; must be added via local file.
- **--privileged container** — Docker/Podman container with host-level access; needed for loop devices / squashfs inside container.
- **mksquashfs** — Tool that compresses a directory tree into a squashfs image (used by `buildiso -sc`).

### Comprehension gaps (a newcomer could not act on these)

1. What exactly does `buildiso -sc` do to the chroot — squash it live, or rebuild from pristine? Not documented in repo; requires reading sartools source.
2. Where does `/etc/pacman.d/gnupg` live relative to `chroot_dir` during `-x` vs `-sc`? Unclear whether it's inside `chroot_dir/etc/pacman.d/gnupg` or elsewhere.
3. Does `root-overlay` get merged into `chroot_dir` before or after the trust block (lines 111–127)? Ordering determines whether overlay `pacman.conf` is the one being modified.
4. Why are there two trust blocks (lines 111–123 and 127)? Redundant or intentional?
5. `AGENTS.md` says "runit" but `profile.conf` sets `init=openrc`; contradictory guidance on init system.

---

## Lens: egm-implementation-readiness (Pragmatic Tech Lead — actionable plans)

### Precondition (go/no-go)
Confirm sartools `buildiso -sc` behavior: does it squash the live `chroot_dir` or rebuild rootfs from pristine? If pristine, all "copy into chroot before -sc" plans fail and the fix must instead bake `trustdb.gpg` into `root-overlay/` *before* `-x` installs rootfs. **No plan is safe until this is verified.**

### Plan A — Copy chroot gnupg into root-overlay before `-sc` (requires -sc squashes live chroot)
Edit `build.sh`, insert between line 127 (end of trust block) and line 139 (`-sc`):
```bash
_msg_info "GNUPG-COPY" "Baking pacman trustdb into root-overlay before squashfs..."
mkdir -p sarchy/root-overlay/etc/pacman.d/gnupg
cp -a "${chroot_dir}/etc/pacman.d/gnupg/trustdb.gpg" \
      sarchy/root-overlay/etc/pacman.d/gnupg/trustdb.gpg 2>/dev/null || true
cp -a "${chroot_dir}/usr/share/pacman/keyrings/sarchy.gpg" \
      sarchy/root-overlay/usr/share/pacman/keyrings/sarchy.gpg 2>/dev/null || true
cp -a "${chroot_dir}/usr/share/pacman/keyrings/sarchy-trusted" \
      sarchy/root-overlay/usr/share/pacman/keyrings/sarchy-trusted 2>/dev/null || true
```
- Requires: Docker rebuild (build.sh change), `--privileged` (already).
- Verification: QEMU BIOS + UEFI; inside VM `pacman -Qi sarchy-keyring` then `pacman -Sy fastfetch`.
- Rollback: revert the inserted block; `trustdb.gpg` no longer baked, back to baseline failure.

### Plan B — Static pre-baked `trustdb.gpg` in root-overlay (works regardless of -sc behavior)
1. On a trusted machine, run the full trust block once, then export:
   ```bash
   cp /etc/pacman.d/gnupg/trustdb.gpg sarchyiso/sartools-workspace/iso-profiles/sarchy/root-overlay/etc/pacman.d/gnupg/trustdb.gpg
   ```
2. Ensure `root-overlay/usr/share/pacman/keyrings/sarchy.gpg` and `sarchy-trusted` are committed.
3. No build.sh edit needed (trust block can stay or be removed).
- Requires: commit static binary `trustdb.gpg` to git (unusual but acceptable for a fixed key).
- Verification: same QEMU pair.
- Rollback: delete the baked `trustdb.gpg` from overlay.

### Plan C — Drop `[sarchy-repo]` from live ISO rootfs (YAGNI)
Edit `root-overlay/etc/pacman.conf`: remove or comment lines 113–115 (`[sarchy-repo]` block), or change `SigLevel = Required TrustedOnly` to `SigLevel = Optional`. No GPG trust needed at boot.
- Requires: Docker rebuild only (build.sh unchanged).
- Verification: `pacman -Sy fastfetch` works because fastfetch is already in rootfs (no repo access needed); confirm `[sarchy-repo]` absence breaks nothing in live session.
- Rollback: re-enable `[sarchy-repo]` block.

### QEMU verification commands (BIOS + UEFI)
- BIOS: `qemu-system-x86_64 -enable-kvm -cpu host -m 4G -smp 4 -cdrom /var/lib/artools/buildiso/base/iso/sarchy-*.iso -boot d`
- UEFI: `qemu-system-x86_64 -enable-kvm -cpu host -m 4G -smp 4 -bios /usr/share/ovmf/x64/OVMF.fd -cdrom /var/lib/artools/buildiso/base/iso/sarchy-*.iso -boot d`
- Inside VM: `su` (password root), then `pacman -Qi sarchy-keyring sarchy-branding`, then `pacman -Sy fastfetch`.

---

## Lens: egm-structural (Structural Layout Validator — template)

This brief follows the agreed structure:

1. Header block (concept, mode, date, repo, OS/init, container) ✓
2. Source files audited table ✓
3. Problem statement ✓
4. Six lens sections, each with Findings / Hypotheses / Open questions / Confidence implicit ✓
5. Consolidated hypotheses table (design lens) with risk/likelihood ✓
6. Minimalist alternatives shortlist ranked (zoom-out) ✓
7. Implementation plan registry with exact build.sh line numbers (implementation-readiness) ✓
8. Comprehension glossary + gaps appendix ✓
9. Decision matrix / next-step recommendation (below) ✓
10. Reviewer status metadata (below) ✓

### Deduplication rule
Findings repeated across lenses (e.g., "trustdb.gpg is lost at -sc", "sarchy-keyring has no install script") appear once under the originating lens and are cross-referenced, not duplicated.

### Structural risk
Design hypothesis 1 (`-sc` rebuilds pristine) contradicts implementation Plan A (`-sc` squashes live chroot). Resolution: verify sartools `buildiso -sc` behavior before selecting Plan A vs B. Flagged as open.

---

## Consolidated hypotheses — trust loss at `-sc`

| # | Hypothesis | Lens | Risk | Likelihood | Validation |
| --- | --- | --- | --- | --- | --- |
| H1 | `-sc` squashes pristine rootfs, not live chroot | design | Blocker | high | inspect sartools buildiso -sc source |
| H2 | `/etc/pacman.d/gnupg` excluded from squashfs / not in root-overlay | design | Blocker | medium-high | check root-overlay contents for gnupg |
| H3 | Split trust context (outer vs rootfs pacman.conf / GPG dir) | design | Major | medium | diff container vs rootfs pacman.conf & gnupg |
| H4 | `sarchy-keyring` no install script; keyrings present but unsigned | codebase-details | Blocker | high | confirmed by AGENTS.md known pitfall |
| H5 | `trustdb.gpg` (local signatures) not squashed, only keyrings | design | Blocker | high | confirm trustdb.gpg path in rootfs image |

---

## Minimalist alternatives shortlist

| Rank | Option | Complexity eliminated | Viable if |
| --- | --- | --- | --- |
| 1 | Drop `[sarchy-repo]` from live ISO rootfs | All GPG trust-at-boot logic | fastfetch/branding already in rootfs; live session needs no new sarchy-repo packages |
| 2 | Static pre-baked `trustdb.gpg` overlay | Runtime pacman-key / chroot-state preservation | sarchy key never rotates |
| 3 | Copy chroot gnupg into overlay before `-sc` | None (minimal build.sh change) | `-sc` squashes live chroot |
| 4 | First-boot runit service to establish trust | Build-time complexity | root can run service; liveuser sudo not required |

---

## Decision matrix / next steps

1. **Verify sartools `buildiso -sc` semantics** (pristine vs live chroot). This is the go/no-go gate for Plan A/C vs Plan B.
2. **If `-sc` squashes live chroot:** prototype Plan A (3-line copy block in `build.sh` before line 139).
3. **If `-sc` rebuilds pristine:** prototype Plan B (static `trustdb.gpg` + keyrings committed to `root-overlay/`), or Plan C (drop `[sarchy-repo]` from live ISO).
4. **QEMU verify** BIOS + UEFI: `pacman -Qi sarchy-keyring`, `pacman -Sy fastfetch`.
5. **Rebuild ISO** only after step 1 confirmation to avoid wasted builds.

---

## Reviewer status

All six reviewers were requested but could not be spawned (subagent depth limit reached in this nested session). Findings below are the Synthesizer's direct analysis of the audited files.

| Reviewer (agent-shortname) | Status |
| --- | --- |
| egm-design | not run |
| egm-codebase-details | not run |
| egm-zoom-out | not run |
| egm-comprehension | not run |
| egm-implementation-readiness | not run |
| egm-structural | not run |

**Retry note:** Each reviewer should be retried once in a top-level (non-nested) session; if it fails again, status remains `not run` and is never counted as "zero findings".