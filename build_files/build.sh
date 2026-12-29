#!/bin/bash

set -euo pipefail

DNF="dnf -y"

echo "::group:: Configure repositories"

# Drop Tailscale (shipped in base but unwanted here)
${DNF} remove tailscale

# COPR: LACT (GPU control daemon)
${DNF} copr enable ilyaz/LACT

# COPR: sched_ext cachyos
${DNF} copr enable bieszczaders/kernel-cachyos-addons

# Docker CE
${DNF} config-manager addrepo --from-repofile https://download.docker.com/linux/fedora/docker-ce.repo

# Terra repos (gamescope / mesa / extras)
${DNF} install --nogpgcheck --repofrompath 'terra,https://repos.fyralabs.com/terra$releasever' \
    terra-release terra-gpg-keys
${DNF} install terra-release-mesa terra-release-extras

# Pin Terra above Fedora for mesa/gamescope, keep it from overriding selected packages
${DNF} config-manager setopt '*terra*.priority=1' \
    '*terra*.exclude=nerd-fonts scx-tools scx-scheds python3-protobuf zlib-devel uupd'
${DNF} config-manager setopt 'terra-mesa.enabled=false'
${DNF} config-manager setopt '*fedora*.exclude=steam mangohud'

# NetBird VPN
cat <<-EOF | tee /etc/yum.repos.d/netbird.repo
[NetBird]
name=NetBird
baseurl=https://pkgs.netbird.io/yum/
enabled=1
gpgcheck=0
gpgkey=https://pkgs.netbird.io/yum/repodata/repomd.xml.key
repo_gpgcheck=1
EOF

rpm-ostree install -y netbird netbird-ui

echo "::endgroup::"
echo "::group:: Install base packages"

# --setopt=install_weak_deps=False skips ~200 MiB of unwanted weak deps.
# Remove the flag if you discover you rely on any of them.
FEDORA_PACKAGES=(
    android-tools
    bcc
    bpftop
    bpftrace
    cascadia-code-fonts
    clustershell
    containerd.io
    dbus-x11
    docker-buildx-plugin
    docker-ce
    docker-ce-cli
    docker-compose-plugin
    edk2-ovmf
    firefox
    flatpak-builder
    genisoimage
    git-lfs
    git-subtree
    git-svn
    incus
    incus-agent
    iotop
    keepassxc
    lact
    libvirt
    libvirt-client
    libvirt-daemon
    libvirt-devel
    libvirt-nss
    libvmaf-devel
    libxcb-devel
    libxkbcommon-devel
    libxkbcommon-x11-devel
    lxc
    nicstat
    numactl
    osbuild-selinux
    p7zip
    p7zip-plugins
    pipx
    podman-compose
    podman-machine
    podman-tui
    qemu-char-spice
    qemu-audio-spice
    qemu-device-display-qxl
    qemu-device-display-virtio-gpu
    qemu-device-display-virtio-vga
    qemu-device-usb-redirect
    qemu-img
    qemu-system-x86-core
    qemu-ui-spice-core
    rasdaemon
    sysprof
    tiptop
    trace-cmd
    udica
    util-linux-script
    virt-manager
    virt-v2v
    virt-viewer
    vmaf
    vmaf-models
    wtype
    ydotool
    ddrescue
    testdisk
)

${DNF} --setopt=install_weak_deps=False install "${FEDORA_PACKAGES[@]}"

echo "::endgroup::"
echo "::group:: Install gaming packages"

STEAM_PACKAGES=(
    scx-scheds
    scx-tools
    terra-gamescope.x86_64
    terra-gamescope-libs.x86_64
    terra-gamescope-libs.i686
    umu-wrapper
    umu-launcher
    xrandr
    evtest
    xdg-user-dirs
    xdg-terminal-exec
    gobject-introspection
    libFAudio.x86_64
    libFAudio.i686
    vkBasalt.x86_64
    vkBasalt.i686
    terra-mangohud.x86_64
    terra-mangohud.i686
    obs-studio-plugin-vkcapture-hook-libs.x86_64
    obs-studio-plugin-vkcapture-hook-libs.i686
    openxr
    openxr-libs
)

${DNF} --enable-repo=terra-mesa --enable-repo=terra --enable-repo=terra-extras install "${STEAM_PACKAGES[@]}"
${DNF} --enable-repo=terra-mesa --enable-repo=terra --setopt=install_weak_deps=False install steam lutris

echo "::endgroup::"

# Keep application payloads in immutable /opt instead of persisting them in /var.
# Bluefin may provide /opt as a symlink to /var/opt; replace that symlink with
# an image-owned directory before installing third-party RPMs below.
if [[ -L /opt ]]; then
    rm /opt
    mkdir -p /opt
fi

echo "::group:: Install devsy / r2modman"
${DNF} install -y \
    https://github.com/ebkr/r2modmanPlus/releases/download/v3.2.21/r2modman-3.2.21.x86_64.rpm \
    https://github.com/devsy-org/devsy/releases/download/v1.30.0/Devsy_linux_x86_64.rpm

echo "rpm --justdb start"
rpm -e --justdb --nodeps devsy-desktop
rpm -e --justdb --nodeps r2modman
echo "rpm --justdb done"

# Docker CE creates this group in /etc/group but does not ship a sysusers.d file.
install -D -m 0644 /dev/stdin /usr/lib/sysusers.d/docker.conf <<'EOF'
g docker -
EOF

rpmdb --verifydb

echo "::endgroup::"

echo "::group:: Enable services + cleanup"
# No `systemctl daemon-reload` here: the build runs without systemd as PID 1, so
# it exits 1 and `set -e` aborts the build. `systemctl enable` only creates the
# .wants/ symlinks and works fine offline.
# /etc/gamemode.ini, the polkit rule, scx.service and the system flatpak lists
# are baked in from system_files/ by the Containerfile.
systemctl enable lactd rasdaemon docker.socket podman.socket netbird scx
${DNF} copr disable ilyaz/LACT
echo "::endgroup::"

echo 'Base build complete.'
