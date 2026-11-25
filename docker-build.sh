#!/usr/bin/env bash
set -euo pipefail

if [[ $EUID -ne 0 ]]; then
    echo "Please run this script with sudo:"
    echo "sudo $0 $*"
    exit 1
fi

_user="${SUDO_USER:-$(whoami)}"
_gid="${SUDO_GID:-$(id -g "$_user")}"
_group="$(getent group "$_gid" | cut -d: -f1 | head -1)"
: "${_group:=$_user}"

_build="$(pwd)/build"
_output="$(pwd)/Sarchy-Iso"

_name="sarchy-$(grep '^init=' sarchyiso/sartools-workspace/iso-profiles/build.sh | cut -d= -f2)"
_version="$(date +%Y.%m.%d)"
_arch="x86_64"
_iso_filename="${_name}-${_version}-${_arch}.iso"

_finalize_build() {
    local _file
    _file="$(find "$_build" -type f -name "*.iso" | head -n 1)"

    if [[ -z "${_file:-}" ]]; then
        echo "[!] Error: No .iso file found in $_build" >&2
        exit 1
    fi

    echo "+---------------------->>"
    echo "[*] Move Iso '$(basename "$_file")' as '${_iso_filename}'..."
    mkdir -p "$_output"
    mv "$_file" "${_output}/${_iso_filename}"

    echo "+---------------------->>"
    echo "[*] Change ${_output} ownership to '${_user}:${_group}'..."
    chown -R "${_user}:${_group}" "$_output"

    rm -rf "$_build"
}

echo "+---------------------->>"
echo "[*] Delete existing ${_output}..."
rm -rf "$_output"

docker build -t artix-build ./

mkdir -p "$_build" "$(pwd)/pacman-cache"

# Ensure loop devices are available inside the container for make_grub() (EFI boot image)
modprobe loop max_loop=32 2>/dev/null || true

docker run --rm --privileged \
    --device /dev/loop-control \
    --mount type=bind,source=/dev,target=/dev \
    --mount type=bind,source="$_build",target=/root/sartools-workspace/iso \
    --mount type=bind,source="$(pwd)/pacman-cache",target=/var/cache/pacman/pkg \
    --tmpfs /var/lib/sartools:size=16G,mode=0755 \
    -t artix-build

_finalize_build