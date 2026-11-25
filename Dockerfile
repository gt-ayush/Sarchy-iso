# Dockerfile for building the Sarchy ISO
FROM docker.io/gabrielmatthews/artix-base

RUN pacman -Syyu --noconfirm
RUN pacman -S --noconfirm --needed archlinux-keyring archlinux-mirrorlist git base-devel \
    squashfs-tools xorriso dosfstools grub jq && \
    curl -L https://github.com/mikefarah/yq/releases/latest/download/yq_linux_amd64 -o /usr/local/bin/yq && \
    chmod +x /usr/local/bin/yq && \
    git clone https://github.com/gt-ayush/sartools.git /tmp/sartools && \
    cd /tmp/sartools && make install

WORKDIR /sarchy-iso
COPY . .

RUN mkdir -p ~/.config
RUN ln -sf "$(pwd)/sarchyiso/sartools-workspace" ~/
RUN ln -sf "$(pwd)/config/sartools" ~/.config/

CMD cd /root/sartools-workspace/iso-profiles ; ./build.sh
