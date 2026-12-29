#!/bin/sh
# Read the cron job script from standard input. Run as root on the VPS.
set -eu
staged_script="$(mktemp /usr/local/sbin/.security-updates.XXXXXX)"
trap 'rm -f -- "$staged_script"' EXIT
cat > "$staged_script"
bash -n "$staged_script"

if ! command -v cron >/dev/null || ! command -v unattended-upgrade >/dev/null ||
   [ ! -f /usr/share/zoneinfo/Europe/Helsinki ]; then
  apt-get -o APT::Update::Error-Mode=any update
  DEBIAN_FRONTEND=noninteractive apt-get install -y cron tzdata unattended-upgrades
fi

chmod 0755 "$staged_script"
mv -fT -- "$staged_script" /usr/local/sbin/security-updates.sh

printf '%s\n' 'APT::Periodic::Unattended-Upgrade "0";' \
  > /etc/apt/apt.conf.d/99josil-security-updates

cat > /etc/cron.d/josil-security-updates <<'CRON'
* * * * * root /usr/bin/systemd-cat -t josil-security-updates /usr/local/sbin/security-updates.sh
CRON
chmod 0644 /etc/cron.d/josil-security-updates
systemctl enable --now cron
