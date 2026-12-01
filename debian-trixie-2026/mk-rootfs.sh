#!/bin/sh
# Create the Debian armhf rootfs (debootstrap stage 1, no qemu needed).
# The second stage runs later on the board itself (/root/stage2.sh).
#
#   usage (as user root, in the project directory):  ./mk-rootfs.sh
#
# Settings (environment variables, defaults in brackets):
#   SUITE      Debian release                       [trixie]   e.g. forky
#   ROOT_PW    password for root                    [root]
#   USER_NAME  normal user (member of sudo, dialout)[stm]
#   USER_PW    password for the normal user         [stm]
#   LOCALES    locales to generate                  [en_US.UTF-8 de_DE.UTF-8]
#   e.g.  SUITE=forky ROOT_PW=secret ./mk-rootfs.sh
set -e
PROJ=$(pwd)
ROOTFS=$PROJ/rootfs
SUITE=${SUITE:-trixie}
ROOT_PW=${ROOT_PW:-root}
USER_NAME=${USER_NAME:-stm}
USER_PW=${USER_PW:-stm}
LOCALES=${LOCALES:-en_US.UTF-8 de_DE.UTF-8}
MIRROR=http://deb.debian.org/debian

# base system: console, network, ssh
PKGS=systemd-sysv,dbus,libpam-systemd,systemd-resolved,systemd-timesyncd,udev,kmod
PKGS=$PKGS,openssh-server,sudo,locales,ca-certificates,less,vim-tiny,bash-completion
# CAN tools
PKGS=$PKGS,iproute2,can-utils
# build environment (e.g. for can-utils and iproute2 from git)
PKGS=$PKGS,build-essential,git,pkg-config,bison,flex,libmnl-dev,libelf-dev,libcap-dev

[ "$(id -u)" = 0 ] || { echo "mk-rootfs: run as root" >&2; exit 1; }
[ -e "$ROOTFS" ] && { echo "mk-rootfs: $ROOTFS exists - remove it first" >&2; exit 1; }
[ -x "$PROJ/kinstall" ] || { echo "mk-rootfs: no kinstall in $PROJ - run me in the project directory" >&2; exit 1; }

debootstrap --foreign --arch=armhf --include="$PKGS" "$SUITE" "$ROOTFS" "$MIRROR"

# ---- static configuration (same for all boards) ----

# apt sources (deb822 format)
if [ "$SUITE" = trixie ]; then
	cat > "$ROOTFS/etc/apt/sources.list.d/debian.sources" <<EOF
Types: deb
URIs: $MIRROR
Suites: $SUITE $SUITE-updates
Components: main
Signed-By: /usr/share/keyrings/debian-archive-keyring.gpg

Types: deb
URIs: http://security.debian.org/debian-security
Suites: $SUITE-security
Components: main
Signed-By: /usr/share/keyrings/debian-archive-keyring.gpg
EOF
else
	# testing (forky) or unstable (sid): no separate updates/security suites
	cat > "$ROOTFS/etc/apt/sources.list.d/debian.sources" <<EOF
Types: deb
URIs: $MIRROR
Suites: $SUITE
Components: main
Signed-By: /usr/share/keyrings/debian-archive-keyring.gpg
EOF
fi

# DHCP on the ethernet port (systemd-networkd)
mkdir -p "$ROOTFS/etc/systemd/network"
cat > "$ROOTFS/etc/systemd/network/20-wired.network" <<'EOF'
[Match]
Type=ether

[Network]
DHCP=yes
EOF

# allow root login with password via ssh (lab use only!)
mkdir -p "$ROOTFS/etc/ssh/sshd_config.d"
echo "PermitRootLogin yes" > "$ROOTFS/etc/ssh/sshd_config.d/10-root-login.conf"

# dpkg: no fsync() per file during the first install (SD card is slow)
# removed again at the end of stage2.sh
echo force-unsafe-io > "$ROOTFS/etc/dpkg/dpkg.cfg.d/unsafe-io"

# kernel update helper
install -D -m 755 "$PROJ/kinstall" "$ROOTFS/usr/local/sbin/kinstall"

# settings for stage2.sh (deleted by stage2.sh after use)
cat > "$ROOTFS/root/stage2.conf" <<EOF
ROOT_PW='$ROOT_PW'
USER_NAME='$USER_NAME'
USER_PW='$USER_PW'
LOCALES='$LOCALES'
EOF
chmod 600 "$ROOTFS/root/stage2.conf"

# second stage, executed once on the board from 'init=/bin/sh'
cat > "$ROOTFS/root/stage2.sh" <<'EOF'
#!/bin/sh
# debootstrap second stage + basic setup - run once on the board
set -e
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
mount -t proc proc /proc 2>/dev/null || true
mount -t sysfs sysfs /sys 2>/dev/null || true
. /root/stage2.conf

if [ "$(date +%Y)" -lt 2026 ]; then
	echo "stage2: the clock is wrong ($(date))."
	echo "set it first, e.g.: date -s '2026-12-01 12:00'"
	exit 1
fi

/debootstrap/debootstrap --second-stage

# debootstrap unmounts /proc at the end - the next steps need it
[ -e /proc/self ] || mount -t proc proc /proc

rm -f /etc/dpkg/dpkg.cfg.d/unsafe-io

# debootstrap wrote a plain sources.list - we use debian.sources
rm -f /etc/apt/sources.list

# locales (e.g. sent by the ssh client in LANG/LC_*)
for l in $LOCALES; do
	sed -i "s/^# *$l /$l /" /etc/locale.gen
done
locale-gen

echo "root:$ROOT_PW" | chpasswd
useradd -m -s /bin/bash -G sudo,dialout "$USER_NAME"
echo "$USER_NAME:$USER_PW" | chpasswd
rm -f /root/stage2.conf

systemctl enable systemd-networkd systemd-resolved systemd-timesyncd ssh
ln -sf /run/systemd/resolve/stub-resolv.conf /etc/resolv.conf

# boot the normal system from now on
sed -i 's/^default setup$/default new/' /boot/extlinux/extlinux.conf

sync
echo
echo "stage2 done. Reboot now with:"
echo "  exec /bin/sh"
echo "  mount -o remount,ro /"
echo "  echo b > /proc/sysrq-trigger"
EOF
chmod 755 "$ROOTFS/root/stage2.sh"

echo
echo "rootfs (stage 1, $SUITE) ready in $ROOTFS"
