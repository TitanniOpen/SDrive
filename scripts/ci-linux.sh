#!/usr/bin/env bash
set -euo pipefail
[[ -f /.dockerenv && $PWD == /work && $BUILD_UID -gt 0 ]]
export PATH="/opt/node/bin:/opt/go/bin:$PATH"
apt-get update
DEBIAN_FRONTEND=noninteractive apt-get install -y git ca-certificates build-essential pkg-config libgtk-4-dev libwebkitgtk-6.0-dev dpkg-dev zip fuse3 xdg-utils dbus-x11 gnome-keyring libsecret-tools xvfb xauth weston procps zenity desktop-file-utils
useradd --no-create-home --uid "$BUILD_UID" sdrive
chown sdrive:sdrive /home/sdrive /home/sdrive/.cache
chgrp sdrive /dev/fuse
chmod g+rw /dev/fuse
runuser -u sdrive -- env PATH="$PATH" dbus-run-session -- bash -ec '
  printf "\n" | gnome-keyring-daemon --unlock --components=secrets
  bwrap --unshare-user --unshare-pid --ro-bind / / --proc /proc true
  bash scripts/build-linux.sh --check
'
dpkg -i bin/linux-amd64/*.deb
desktop-file-validate /usr/share/applications/org.sdrive.SDrive.desktop
runuser -u sdrive -- dbus-run-session -- bash -ec '
  printf "\n" | gnome-keyring-daemon --unlock --components=secrets
  /usr/lib/sdrive/SDrive --self-check
'
dpkg --remove sdrive
cd bin/linux-amd64
sha256sum -c SHA256SUMS
