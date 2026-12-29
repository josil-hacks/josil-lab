#!/usr/bin/env bash
set -euo pipefail

# Install as /usr/local/sbin/security-updates.sh and use this entry in root's crontab:
# * * * * * /usr/local/sbin/security-updates.sh
# Ubuntu cron uses the host timezone. Check Helsinki time here for DST support
# even when the host runs on UTC. Requires tzdata and unattended-upgrades.
# At deployment, set APT::Periodic::Unattended-Upgrade to "0" in a local
# APT config fragment so Ubuntu's default timer does not also install updates.

export PATH=/usr/sbin:/usr/bin:/sbin:/bin
[[ "$(TZ=Europe/Helsinki date +%H:%M)" == 04:30 ]] || exit 0

if (( EUID != 0 )); then
    printf 'Security updates must run as root.\n' >&2
    exit 1
fi

if ! command -v unattended-upgrade >/dev/null; then
    printf 'Install the unattended-upgrades package before enabling this job.\n' >&2
    exit 1
fi

exec 9>/run/lock/josil-security-updates.lock
flock -n 9 || exit 0

export DEBIAN_FRONTEND=noninteractive

config_dir="$(mktemp -d)"
trap 'rm -rf -- "$config_dir"' EXIT
mkdir "$config_dir/empty" "$config_dir/sources.list.d"

# Refresh only the official security archive for each installed architecture.
# Hetzner CAX servers use Ubuntu Ports. x86 servers use the security mirror.
source /etc/os-release
architectures="$(dpkg --print-architecture && dpkg --print-foreign-architectures)"
while read -r arch; do
    case "$arch" in
        amd64|i386) archive=https://security.ubuntu.com/ubuntu ;;
        *)          archive=https://ports.ubuntu.com/ubuntu-ports ;;
    esac
    printf 'deb [arch=%s signed-by=/usr/share/keyrings/ubuntu-archive-keyring.gpg] %s %s-security main restricted universe multiverse\n' \
        "$arch" "$archive" "${VERSION_CODENAME:?}" >> "$config_dir/security.list"
done <<< "$architectures"

# Keep Ubuntu Pro's enabled ESM sources, including their signing-key settings.
for source_file in /etc/apt/sources.list.d/ubuntu-esm-{apps,infra}.{list,sources}; do
    if [[ -f "$source_file" ]]; then
        ln -s "$source_file" "$config_dir/sources.list.d/"
    fi
done

# Cache the security indexes between runs, independently of normal apt updates.
install -d -m 0755 /var/lib/josil-security-updates/lists

# Load the host's APT settings before clearing its update origins. Point the
# subsequent APT config lookup at empty locations so it cannot re-add origins.
{
    printf '#include "/etc/apt/apt.conf.d/";\n'
    if [[ -f /etc/apt/apt.conf ]]; then
        printf '#include "/etc/apt/apt.conf";\n'
    fi
    cat <<'APT_POLICY'
#clear Unattended-Upgrade::Allowed-Origins;
#clear Unattended-Upgrade::Origins-Pattern;
Unattended-Upgrade::Allowed-Origins {
    "${distro_id}:${distro_codename}-security";
    "${distro_id}ESMApps:${distro_codename}-apps-security";
    "${distro_id}ESM:${distro_codename}-infra-security";
};
Unattended-Upgrade::Automatic-Reboot "false";
Dir::State::lists "/var/lib/josil-security-updates/lists";
Dir::Cache::pkgcache "";
Dir::Cache::srcpkgcache "";
APT_POLICY
    printf 'Dir::Etc::sourcelist "%s/security.list";\n' "$config_dir"
    printf 'Dir::Etc::sourceparts "%s/sources.list.d";\n' "$config_dir"
    printf 'Dir::Etc::Parts "%s/empty";\nDir::Etc::main "/dev/null";\n' "$config_dir"
} > "$config_dir/security.conf"

export APT_CONFIG="$config_dir/security.conf"
apt-get -o APT::Update::Error-Mode=any -o Acquire::Retries=3 update
unattended-upgrade --verbose

if [[ -f /run/reboot-required ]]; then
    printf 'A reboot is required to finish applying updates.\n'
fi
