# Dockerfile for building the Sarchy ISO
FROM docker.io/gabrielmatthews/artix-base

RUN pacman -Syyu --noconfirm
RUN pacman -S --noconfirm --needed artools iso-profiles archlinux-keyring archlinux-mirrorlist 

RUN pacman-key --init
RUN pacman-key --populate artix
RUN printf "\n[sarchy-repo]\nSigLevel = Optional TrustAll\nServer = https://github.com/gt-ayush/sarchy-repo/releases/download/repo\n" >> /etc/pacman.conf
RUN curl -fsSL --retry 3 https://raw.githubusercontent.com/gt-ayush/sarchy-repo/main/packages/sarchy-keyring/sarchy.gpg -o /usr/share/pacman/keyrings/sarchy.gpg \
    && pacman-key --add /usr/share/pacman/keyrings/sarchy.gpg \
    && pacman-key --lsign-key 0B71295264C552D92247710DBA492ABDFDA5BC4E \
    || true
RUN pacman -S --noconfirm --needed sarchy-keyring sarchy-branding 2>/dev/null || true

WORKDIR /artix-iso
COPY . .

RUN mkdir -p ~/.config
RUN ln -sf "$(pwd)/sarchyiso/artools-workspace" ~/
RUN ln -sf "$(pwd)/config/artools" ~/.config/

CMD cd /root/artools-workspace/iso-profiles ; ./build.sh
