#!/bin/sh
sudo modprobe loop

sudo pacman -Syyu --noconfirm
sudo pacman -S --noconfirm --needed archlinux-keyring archlinux-mirrorlist git base-devel && \
    git clone https://github.com/gt-ayush/sartools.git /tmp/sartools && \
    cd /tmp/sartools && sudo make install

sudo pacman-key --init
sudo pacman-key --populate

ln -sf "$(pwd)/sarchyiso/sartools-workspace" ~/
ln -sf "$(pwd)/config/sartools" ~/.config/
