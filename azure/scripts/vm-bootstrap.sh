#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# SafeSolo Azure VM 24/7 One-Command Bootstrap (Ubuntu 24.04 LTS)
# Chay voi quyen sudo:
#   sudo bash azure/scripts/vm-bootstrap.sh
# ==============================================================================

REPO_DIR="${SAFESOLO_DIR:-/opt/safesolo}"
SWAP_SIZE="${SWAP_SIZE:-2G}"

echo "=================================================================="
echo "  SAFESOLO 24/7 - CAI DAT TU DONG TREN AZURE VM UBUNTU"
echo "=================================================================="

if [[ $EUID -ne 0 ]]; then
  echo "[LOI] Vui long chay bang sudo: sudo bash $0"
  exit 1
fi

echo "[1/5] Tao Swap ${SWAP_SIZE} (chong tran RAM tren Azure B1s 1GB RAM)..."
if ! swapon --show | grep -q '/swapfile'; then
  fallocate -l "${SWAP_SIZE}" /swapfile || dd if=/dev/zero of=/swapfile bs=1M count=2048
  chmod 600 /swapfile
  mkswap /swapfile
  swapon /swapfile
  if ! grep -q '/swapfile' /etc/fstab; then
    echo '/swapfile none swap sw 0 0' >> /etc/fstab
  fi
  sysctl vm.swappiness=20
  echo 'vm.swappiness=20' > /etc/sysctl.d/99-safesolo-swap.conf
else
  echo "  -> Swap da ton tai, bo qua."
fi

echo "[2/5] Cap nhat he thong & cai dat cong cu co ban..."
export DEBIAN_FRONTEND=noninteractive
apt-get update -y
apt-get install -y ca-certificates curl gnupg git unzip jq ufw

echo "[3/5] Cai dat Docker Engine & Docker Compose plugin..."
if ! command -v docker >/dev/null 2>&1; then
  install -m 0755 -d /etc/apt/keyrings
  curl -fsSL https://download.docker.com/linux/ubuntu/gpg | gpg --dearmor -o /etc/apt/keyrings/docker.gpg
  chmod a+r /etc/apt/keyrings/docker.gpg
  . /etc/os-release
  echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/ubuntu ${VERSION_CODENAME} stable" \
    > /etc/apt/sources.list.d/docker.list
  apt-get update -y
  apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
fi

systemctl enable docker
systemctl start docker

TARGET_USER="${SUDO_USER:-azureuser}"
if id "$TARGET_USER" >/dev/null 2>&1; then
  usermod -aG docker "$TARGET_USER" || true
fi

echo "[4/5] Cau hinh Firewall UFW (mo cong 22, 80, 443)..."
ufw allow OpenSSH || true
ufw allow 80/tcp || true
ufw allow 443/tcp || true
ufw --force enable || true

echo "[5/5] Tao systemd service tu dong khoi dong SafeSolo khi reboot..."
if [[ -d "${REPO_DIR}" && -f "${REPO_DIR}/azure/docker-compose.azure.yml" ]]; then
  cat >/etc/systemd/system/safesolo.service <<EOF
[Unit]
Description=SafeSolo 24/7 Emergency Ecosystem (Azure VM Docker Compose)
Requires=docker.service
After=docker.service network-online.target
Wants=network-online.target

[Service]
Type=oneshot
RemainAfterExit=yes
WorkingDirectory=${REPO_DIR}
ExecStart=/usr/bin/docker compose -f azure/docker-compose.azure.yml --env-file azure/.env.azure up -d
ExecStop=/usr/bin/docker compose -f azure/docker-compose.azure.yml --env-file azure/.env.azure down
TimeoutStartSec=300

[Install]
WantedBy=multi-user.target
EOF
  systemctl daemon-reload
  systemctl enable safesolo.service
  echo "  -> Da cai dat safesolo.service!"
else
  echo "  -> Thu muc ${REPO_DIR} chua co code. Sau khi clone code vao ${REPO_DIR}, chay lai lenh nay de bat systemd auto-start."
fi

echo "=================================================================="
echo "  HOAN TAT CAI DAT AZURE VM!"
echo "  Buoc tiep theo:"
echo "    1. Copy file cau hinh: cp ${REPO_DIR}/azure/.env.azure.example ${REPO_DIR}/azure/.env.azure"
echo "    2. Dien MONGODB_URI, JWT_SECRET, DATA_ENCRYPTION_KEY, SAFESOLO_SITE_ADDRESS"
echo "    3. Chay he thong 24/7: bash ${REPO_DIR}/azure/scripts/deploy-vm.sh"
echo "=================================================================="
