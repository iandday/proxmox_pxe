#!/usr/bin/env bash
set -euo pipefail

ANSIBLE_TOKEN='CHANGE_ME'
ANSIBLE_USER='ansible'
ANSIBLE_KEYS_URL='https://github.com/iandday.keys'

# ── Switch Proxmox enterprise repos to community/no-subscription ─────────────
PVE_CODENAME="$(. /etc/os-release && echo "${VERSION_CODENAME}")"

if [ -f /etc/apt/sources.list.d/pve-enterprise.sources ]; then
	if grep -qE '^[[:space:]]*Enabled:' /etc/apt/sources.list.d/pve-enterprise.sources; then
		sed -i 's/^[[:space:]]*Enabled:.*/Enabled: no/' /etc/apt/sources.list.d/pve-enterprise.sources
	else
		sed -i '$aEnabled: no' /etc/apt/sources.list.d/pve-enterprise.sources
	fi
fi

cat > /etc/apt/sources.list.d/pve-no-subscription.sources <<EOF
Types: deb
URIs: http://download.proxmox.com/debian/pve
Suites: ${PVE_CODENAME}
Components: pve-no-subscription
Signed-By: /usr/share/keyrings/proxmox-archive-keyring.gpg
EOF

# ── Switch Ceph enterprise repos to no-subscription ─────────────────────────
CEPH_SUITE="${PVE_CODENAME}"
CEPH_URI="http://download.proxmox.com/debian/ceph-squid"

if [ -f /etc/apt/sources.list.d/ceph.sources ]; then
	CEPH_URI="$(awk -F': ' '/^URIs:/{print $2; exit}' /etc/apt/sources.list.d/ceph.sources)"
	CEPH_SUITE="$(awk -F': ' '/^Suites:/{print $2; exit}' /etc/apt/sources.list.d/ceph.sources)"
fi

CEPH_URI="${CEPH_URI/enterprise.proxmox.com/download.proxmox.com}"

if [[ "${CEPH_URI}" != *"/debian/ceph-"* ]]; then
	CEPH_URI="http://download.proxmox.com/debian/ceph-squid"
fi

if [ -f /etc/apt/sources.list.d/ceph.sources ]; then
	if grep -qE '^[[:space:]]*Enabled:' /etc/apt/sources.list.d/ceph.sources; then
		sed -i 's/^[[:space:]]*Enabled:.*/Enabled: no/' /etc/apt/sources.list.d/ceph.sources
	else
		sed -i '$aEnabled: no' /etc/apt/sources.list.d/ceph.sources
	fi
fi

cat > /etc/apt/sources.list.d/ceph-no-subscription.sources <<EOF
Types: deb
URIs: ${CEPH_URI}
Suites: ${CEPH_SUITE}
Components: no-subscription
Signed-By: /usr/share/keyrings/proxmox-archive-keyring.gpg
EOF

# ── Update all system and Proxmox packages ───────────────────────────────────
export DEBIAN_FRONTEND=noninteractive
apt-get update
# full-upgrade ensures kernel/Proxmox meta-package transitions are applied
apt-get -y -o Dpkg::Options::="--force-confold" full-upgrade
apt-get -y autoremove --purge
apt-get -y autoclean

# -- Install packages --
apt-get -y install net-tools dkms goss btop glances pipx python3-full python3-pip python3-proxmoxer git

# ── 6. Disable root SSH login ─────────────────────────────────────────────────
SSHD_CONF='/etc/ssh/sshd_config'
sed -i 's/^\s*#\?\s*PermitRootLogin.*/PermitRootLogin no/' "${SSHD_CONF}"
# Add the directive if it wasn't already present
grep -qP '^\s*PermitRootLogin\s' "${SSHD_CONF}" || echo 'PermitRootLogin no' >> "${SSHD_CONF}"
systemctl restart sshd

# ── 2. Create ansible user with password hash ─────────────────────────────────
ANSIBLE_HASH='CHANGE_ME' # Generate with: openssl passwd -6 'CHANGE_ME'
useradd -m -G sudo -s /bin/bash -p "${ANSIBLE_HASH}" ansible || true

# ── 4. Grant ansible passwordless sudo and validate file ───────────────────────────────────────
SUDOERS_FILE='/etc/sudoers.d/ansible'
echo 'ansible ALL=(ALL) NOPASSWD: ALL' > "${SUDOERS_FILE}"
chmod 0440 "${SUDOERS_FILE}"


# -- 5. curl ansible authorized_keys for ansible user ───────────────────────────────────────────────
ANSIBLE_KEYS_FILE='/home/ansible/.ssh/authorized_keys'
mkdir -p /home/ansible/.ssh
curl -sSL "${ANSIBLE_KEYS_URL}" -o "${ANSIBLE_KEYS_FILE}"
chmod 600 "${ANSIBLE_KEYS_FILE}"
chown -R ansible:ansible /home/ansible/.ssh

# --create ansible token file for ansible user
ANSIBLE_TOKEN_FILE='/home/ansible/.ansible_token'
echo "${ANSIBLE_TOKEN}" > "${ANSIBLE_TOKEN_FILE}"
chmod 600 "${ANSIBLE_TOKEN_FILE}"
chown ansible:ansible "${ANSIBLE_TOKEN_FILE}"

# Setup autologin for ansible on tty1
mkdir -p /etc/systemd/system/getty@tty1.service.d  &>> /etc/issue
echo "[Service]
 ExecStart=
 ExecStart=-/sbin/agetty --autologin ansible --noclear %I 38400 linux
 " > /etc/systemd/system/getty@tty1.service.d/override.conf

systemctl enable getty@tty1.service


# install ansible and dependencies
runuser -u ansible -- pipx ensurepath --prepend
runuser -u ansible -- pipx install --include-deps ansible
runuser -u ansible -- /home/ansible/.local/bin/ansible-galaxy collection install community.general

# Reboot
systemctl reboot