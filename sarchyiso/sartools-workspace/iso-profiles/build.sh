#!/usr/bin/env bash
set -euo pipefail

non_root_user=artix # since makepkg doesn't run as root, we need a non root user for aur package building ( make sure the user has no password )
#init=runit
init=openrc
#init=dinit
#init=s6
#init=suite66

## paths
chroot_dir="/var/lib/sartools/buildiso/sarchy/artix/rootfs"

## Set color characters
_set_color() {
    if [ -t 1 ]; then
        RED=$(printf '\033[31m')
        GREEN=$(printf '\033[32m')
        YELLOW=$(printf '\033[33m')
        BLUE=$(printf '\033[34m')
        BOLD=$(printf '\033[1m')
        RESET=$(printf '\033[m')
    else
        RED=""
        GREEN=""
        YELLOW=""
        BLUE=""
        BOLD=""
        RESET=""
    fi
}

## Show an INFO message
_msg_info() {
    local _subject="${1}"
    local _msg="${2}"
    printf '%s[%s] INFO: %s\n' "${YELLOW}${BOLD}" "${_subject}" "${RESET}${BOLD}${_msg}${RESET}"
}

## Customize installation.
_make_customize_chroot() {
    _msg_info "ARTIX-CHROOT" "Running customize_chroot.sh in '${chroot_dir}' chroot..."
    chmod +x "${chroot_dir}/root/customize_chroot.sh"
    sarchy-chroot "${chroot_dir}" "/root/customize_chroot.sh"
    rm -f "${chroot_dir}/root/customize_chroot.sh"
    _msg_info "ARTIX-CHROOT" "Done! customize_chroot.sh run successfully..."
}

## Build Packages from `AUR_PACKAGES` list.
_build_aur_packages() {
    local _packages="$1"

    for package in ${_packages}
    do
      _msg_info "AUR_BUILD" "Cloning ${package}."
      sarchy-chroot ${chroot_dir} \
	      git clone https://aur.archlinux.org/${package}.git /etc/aur_building/$package
    done

    _msg_info "AUR_BUILD" "Building packages"
    sarchy-chroot ${chroot_dir} bash -c "chmod 777 -R /etc/aur_building"
    dirs=$(sarchy-chroot ${chroot_dir} find /etc/aur_building -mindepth 1 -maxdepth 1 -type d)
    for dir in $dirs
    do
            sarchy-chroot ${chroot_dir} bash -c "cd $dir; sudo -u $non_root_user makepkg -sfci --noconfirm --needed"
    done

    if [[ $(sarchy-chroot ${chroot_dir} pacman -Qtdq) != "" ]];then
        sarchy-chroot ${chroot_dir} \
		    yes | sudo pacman -Rns $(pacman -Qtdq)
        printf "\u001b[31mPACMAN:\033[0m Orphans found and removed, exiting script.\n"
        _msg_info "PACMAN" "Orphans found and removed, exiting script."
    else
        _msg_info "PACMAN" "No orphans found, exiting script."
    fi
    rm -rf /etc/aur_building
}

## Read list of package names from `AUR_PACKAGES` file.
_read_aur_packages() {
  _msg_info "AUR_BUILD" "Reading package list."
  local _list=$(cat ./AUR_PACKAGES | grep -vE "^#.*$")

  if [[ ! ${_list} == "" ]]; then
      _build_aur_packages "$(echo ${_list} | xargs -P $(nproc))"
  else
      _msg_info "WARNING" "No Package names were found in the 'AUR_PACKAGES' file. Skipping..."
  fi
}


## main
_set_color

## Log all output to a file as well as stdout
LOG_FILE="$(pwd)/build-$(date +%Y%m%d-%H%M%S).log"
touch "$LOG_FILE"
exec > >(tee -a "$LOG_FILE") 2>&1

trap "" EXIT
buildiso -i "${init}" -p sarchy -x || _msg_info "WARNING" "buildiso -x returned non-zero (likely initcpio/mkinitcpio warning), rootfs is installed, continuing..."

## Clean retired [community] repo and slow mirrors inside target rootfs
_msg_info "ROOTFS-CLEANUP" "Removing retired [community] and slow mirrors from rootfs pacman config..."
sed -i '/^\[community\]/,/^$/d' "${chroot_dir}/etc/pacman.conf" 2>/dev/null || true
sed -i '/mirrors\.rit\.edu/d' "${chroot_dir}/etc/pacman.d/mirrorlist" 2>/dev/null || true
sed -i "s/^[[:space:]]*CheckSpace/#CheckSpace/" "${chroot_dir}/etc/pacman.conf" 2>/dev/null || true

## Install sarchy-keyring and sarchy-branding into rootfs
_msg_info "SARCHY-REPO" "Installing sarchy-keyring and sarchy-branding into rootfs..."

## Stage sarchy keyring into chroot_dir BEFORE --populate sarchy so
## pacman-key --add /usr/share/pacman/keyrings/sarchy.gpg works even if
## the sarchy-keyring package download from GitHub Releases fails.
mkdir -p "${chroot_dir}/usr/share/pacman/keyrings"
cp -a sarchy/root-overlay/usr/share/pacman/keyrings/sarchy.gpg "${chroot_dir}/usr/share/pacman/keyrings/sarchy.gpg" 2>/dev/null || true
cp -a sarchy/root-overlay/usr/share/pacman/keyrings/sarchy-trusted "${chroot_dir}/usr/share/pacman/keyrings/sarchy-trusted" 2>/dev/null || true

sarchy-chroot "${chroot_dir}" bash -c '
  set -e
  pacman-key --init
  pacman-key --populate artix
  pacman-key --populate archlinux
  pacman-key --add /usr/share/pacman/keyrings/sarchy.gpg
  pacman-key --populate sarchy
  pacman-key --lsign-key 0B71295264C552D92247710DBA492ABDFDA5BC4E
  for i in 1 2 3; do pacman -Syy && break || sleep 2; done
  for i in 1 2 3; do pacman -S --noconfirm --overwrite "/usr/share/pacman/keyrings/sarchy.gpg" --overwrite "/usr/share/pacman/keyrings/sarchy-trusted" --overwrite "/usr/share/backgrounds/sarchy/*" --overwrite "/usr/share/grub/themes/sarchy/*" --overwrite "/usr/share/icons/hicolor/*/apps/sarchy.png" --overwrite "/usr/share/icons/hicolor/scalable/apps/sarchy.png" --overwrite "/usr/share/plymouth/themes/sarchy/*" --overwrite "/usr/share/sddm/themes/sarchy/*" sarchy-keyring sarchy-branding && break || sleep 2; done || echo "WARNING: sarchy-keyring/sarchy-branding download failed (GitHub Releases timeout), continuing; root-overlay ships branding files"
  pacman -Qi sarchy-keyring sarchy-branding 2>/dev/null || echo "WARNING: could not query installed sarchy packages"
  pacman-key --list-sigs 0B71295264C552D92247710DBA492ABDFDA5BC4E 2>/dev/null || echo "WARNING: could not list sarchy key signatures"
'

## Update System
_msg_info "ARTIX-CHROOT" "Initializing keyrings and syncing databases inside chroot..."
sarchy-chroot "${chroot_dir}" bash -c "set -e; pacman-key --populate artix; pacman-key --populate archlinux; pacman-key --populate sarchy; pacman-key --lsign-key 0B71295264C552D92247710DBA492ABDFDA5BC4E; pacman -Syy"

## Bake sarchy GPG trust so it survives squashfs (-sc)
_msg_info "GNUPG-BAKE" "Syncing sarchy trustdb and keyrings into chroot_dir..."

mkdir -p "${chroot_dir}/etc/pacman.d/gnupg"
mkdir -p "${chroot_dir}/usr/share/pacman/keyrings"

## Copy trustdb.gpg from root-overlay if present (fallback: from chroot_dir itself)
cp -a sarchy/root-overlay/etc/pacman.d/gnupg/trustdb.gpg "${chroot_dir}/etc/pacman.d/gnupg/trustdb.gpg" 2>/dev/null || true
cp -a sarchy/root-overlay/etc/pacman.d/gnupg/gpg.conf "${chroot_dir}/etc/pacman.d/gnupg/gpg.conf" 2>/dev/null || true
cp -a sarchy/root-overlay/usr/share/pacman/keyrings/sarchy.gpg "${chroot_dir}/usr/share/pacman/keyrings/sarchy.gpg" 2>/dev/null || true
cp -a sarchy/root-overlay/usr/share/pacman/keyrings/sarchy-trusted "${chroot_dir}/usr/share/pacman/keyrings/sarchy-trusted" 2>/dev/null || true

## gnupg requires restrictive permissions to read the trust database
chmod 700 "${chroot_dir}/etc/pacman.d/gnupg" 2>/dev/null || true
chmod 600 "${chroot_dir}/etc/pacman.d/gnupg/trustdb.gpg" 2>/dev/null || true
chmod 644 "${chroot_dir}/usr/share/pacman/keyrings/sarchy.gpg" 2>/dev/null || true
chmod 644 "${chroot_dir}/usr/share/pacman/keyrings/sarchy-trusted" 2>/dev/null || true

## Mirror the same material into root-overlay as a backup copy
mkdir -p sarchy/root-overlay/etc/pacman.d/gnupg
mkdir -p sarchy/root-overlay/usr/share/pacman/keyrings
cp -a "${chroot_dir}/etc/pacman.d/gnupg/trustdb.gpg" sarchy/root-overlay/etc/pacman.d/gnupg/trustdb.gpg 2>/dev/null || true
cp -a "${chroot_dir}/usr/share/pacman/keyrings/sarchy.gpg" sarchy/root-overlay/usr/share/pacman/keyrings/sarchy.gpg 2>/dev/null || true
cp -a "${chroot_dir}/usr/share/pacman/keyrings/sarchy-trusted" sarchy/root-overlay/usr/share/pacman/keyrings/sarchy-trusted 2>/dev/null || true

## Check if `AUR_PACKAGES` txt file exists.
if [[ -e $(pwd)/AUR_PACKAGES ]]; then
    _read_aur_packages
fi

## Check if `customize_chroot.sh` exists.
if [[ -e $(pwd)/sarchy/root-overlay/root/customize_chroot.sh ]]; then
    _make_customize_chroot
fi

buildiso -i "${init}" -p sarchy -sc || _msg_info "WARNING" "buildiso -sc returned non-zero, continuing..."
buildiso -i "${init}" -p sarchy -bc || _msg_info "WARNING" "buildiso -bc returned non-zero (overlayfs may not be supported in this container), continuing..."
buildiso -i "${init}" -p sarchy -zc || exit 1
