#!/usr/bin/env bash
# One-time preparation of an Ubuntu server for dem-deploy. Run as root:
#   bash server-bootstrap.sh <deploy public key file>
# Installs Docker Engine with the compose plugin, limits container logs, creates the deploy user
# that GitHub Actions logs in as, the stack directory and a firewall for SSH/HTTP/HTTPS.
# Safe to run again.
set -euo pipefail

pubkey_file="${1:?usage: server-bootstrap.sh <deploy public key file>}"
deploy_user="${DEPLOY_USER:-deploy}"
deploy_path="${DEPLOY_PATH:-/opt/dem}"

if [ "$(id -u)" -ne 0 ]; then
  echo "Run as root" >&2
  exit 1
fi
key="$(tr -d '\r' < "$pubkey_file")"
case "$key" in
  ssh-* | ecdsa-*) ;;
  *)
    echo "$pubkey_file is not an SSH public key" >&2
    exit 1
    ;;
esac

# Ubuntu runs unattended-upgrades after boot and daily; wait for it instead of failing on the lock.
wait_for_apt() {
  local waited=0
  while fuser /var/lib/dpkg/lock-frontend /var/lib/dpkg/lock /var/lib/apt/lists/lock > /dev/null 2>&1; do
    if [ "$waited" -ge 900 ]; then
      echo "apt is still busy after 15 minutes, try again later" >&2
      exit 1
    fi
    [ "$waited" -eq 0 ] && echo "Waiting for another apt process (usually automatic updates) to finish..."
    sleep 5
    waited=$((waited + 5))
  done
}
apt_get() {
  wait_for_apt
  apt-get -o DPkg::Lock::Timeout=300 "$@"
}

echo "== Docker Engine from the official repository"
if ! command -v docker > /dev/null; then
  apt_get update
  apt_get install -y ca-certificates curl
  install -m 0755 -d /etc/apt/keyrings
  curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
  chmod a+r /etc/apt/keyrings/docker.asc
  # shellcheck disable=SC1091
  . /etc/os-release
  echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu ${UBUNTU_CODENAME:-$VERSION_CODENAME} stable" \
    > /etc/apt/sources.list.d/docker.list
  apt_get update
  apt_get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
fi

echo "== Container log rotation (the disk is small)"
if [ ! -f /etc/docker/daemon.json ]; then
  mkdir -p /etc/docker
  printf '{\n  "log-driver": "local",\n  "log-opts": { "max-size": "10m", "max-file": "3" }\n}\n' \
    > /etc/docker/daemon.json
  systemctl restart docker
fi
systemctl enable --now docker

echo "== User $deploy_user (member of the docker group)"
id "$deploy_user" > /dev/null 2>&1 || useradd --create-home --shell /bin/bash "$deploy_user"
usermod -aG docker "$deploy_user"
home="$(getent passwd "$deploy_user" | cut -d: -f6)"
install -d -m 700 -o "$deploy_user" -g "$deploy_user" "$home/.ssh"
touch "$home/.ssh/authorized_keys"
grep -qxF "$key" "$home/.ssh/authorized_keys" || echo "$key" >> "$home/.ssh/authorized_keys"
chown "$deploy_user:$deploy_user" "$home/.ssh/authorized_keys"
chmod 600 "$home/.ssh/authorized_keys"

echo "== Stack directory $deploy_path"
install -d -m 750 -o "$deploy_user" -g "$deploy_user" "$deploy_path"

echo "== Firewall: SSH, HTTP, HTTPS"
# Docker publishes container ports past ufw; only the frontend port is published by compose.yaml.
if command -v ufw > /dev/null; then
  ufw allow OpenSSH
  ufw allow 80/tcp
  ufw allow 443/tcp
  ufw --force enable
fi

echo
docker version --format 'Docker Engine {{.Server.Version}}'
docker compose version
free -h
