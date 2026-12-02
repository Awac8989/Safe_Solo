#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# SafeSolo Azure for Students - Script tao nhanh VM + Storage trong Azure Cloud Shell
# Tu dong kiem tra Azure Policy Allowed Regions & chon VM SKU 2-4GB RAM kha dung.
# ==============================================================================

RG_NAME="${RG_NAME:-rg-safesolo-prod}"
VM_NAME="${VM_NAME:-safesolo-vm}"
ADMIN_USER="${ADMIN_USER:-azureuser}"
SUFFIX="$(date +%s | tail -c 7)"
DNS_LABEL="${DNS_LABEL:-safesolo-${SUFFIX}}"
STORAGE_NAME="${STORAGE_NAME:-safesolostor${SUFFIX}}"
SSH_KEY_PATH="${HOME}/.ssh/safesolo_azure_ed25519"
SSH_PUB_KEY="${SSH_PUB_KEY:-}"

echo "=================================================================="
echo "  SAFESOLO - KHOI TAO AZURE FOR STUDENTS TU DONG (CLOUD SHELL)"
echo "=================================================================="

if ! command -v az >/dev/null 2>&1; then
  echo "[LOI] Khong tim thay Azure CLI (az). Hay chay trong Azure Cloud Shell (shell.azure.com)."
  exit 1
fi

echo "[1/5] Dang ky Resource Providers (Compute, Network, Storage)..."
for ns in Microsoft.Compute Microsoft.Network Microsoft.Storage; do
  STATE=$(az provider show --namespace "$ns" --query "registrationState" -o tsv 2>/dev/null || echo "NotRegistered")
  if [[ "$STATE" != "Registered" ]]; then
    az provider register --namespace "$ns" --wait >/dev/null 2>&1 || true
  fi
done

echo "[2/5] Kiem tra Region duoc phep trong Azure Policy cua Student..."
ALLOWED_REGIONS=$(az policy assignment list --query "[].parameters.listOfAllowedLocations.value[]" -o tsv 2>/dev/null || true)

PREFERRED=("southeastasia" "eastasia" "japaneast" "japanwest" "koreacentral" "australiaeast" "eastus" "eastus2" "westus2" "centralus" "francecentral" "northeurope" "westeurope" "germanywestcentral" "swedencentral")
CANDIDATE_REGIONS=()

if [[ -n "${AZURE_LOCATION:-}" ]]; then
  CANDIDATE_REGIONS=("${AZURE_LOCATION}")
elif [[ -z "${ALLOWED_REGIONS}" ]]; then
  echo "  -> Khong thay gioi han Policy cung, uu tien danh sach region chau A."
  CANDIDATE_REGIONS=("${PREFERRED[@]}")
else
  echo "  -> Regions duoc phep:"
  echo "${ALLOWED_REGIONS}" | sed 's/^/     - /'
  for p in "${PREFERRED[@]}"; do
    if echo "${ALLOWED_REGIONS}" | grep -iq "^${p}$"; then
      CANDIDATE_REGIONS+=("${p}")
    fi
  done
  while IFS= read -r r; do
    r_clean=$(echo "$r" | tr -d '\r' | xargs)
    if [[ -n "$r_clean" ]] && ! printf '%s\n' "${CANDIDATE_REGIONS[@]}" | grep -iq "^${r_clean}$"; then
      CANDIDATE_REGIONS+=("$r_clean")
    fi
  done <<< "${ALLOWED_REGIONS}"
fi

echo "[3/5] Chuan bi SSH Public Key..."
if [[ -n "${SSH_PUB_KEY}" ]]; then
  PUB_KEY_FILE="/tmp/safesolo_pub.key"
  printf '%s\n' "${SSH_PUB_KEY}" > "${PUB_KEY_FILE}"
else
  mkdir -p "${HOME}/.ssh"
  if [[ ! -f "${SSH_KEY_PATH}" ]]; then
    ssh-keygen -t ed25519 -f "${SSH_KEY_PATH}" -N "" -C "safesolo-azure" >/dev/null
  fi
  PUB_KEY_FILE="${SSH_KEY_PATH}.pub"
fi

echo "[4/5] Tim Region & SKU (uu tien 2-4GB RAM) va tao Azure VM Ubuntu 24.04..."
SKUS=("Standard_B2ls_v2" "Standard_B2s" "Standard_B2als_v2" "Standard_B1ms" "Standard_D2s_v3" "Standard_D2as_v5" "Standard_B2ats_v2" "Standard_B1s")
SELECTED_LOCATION=""
SELECTED_SKU=""
VM_CREATED="false"

for reg in "${CANDIDATE_REGIONS[@]}"; do
  AVAILABLE_SKUS=()
  for sku in "${SKUS[@]}"; do
    RESTRICTED=$(az vm list-skus --location "$reg" --size "$sku" --query "[0].restrictions[?type=='Location' || reasonCode=='NotAvailableForSubscription'] | length(@)" -o tsv 2>/dev/null || echo "1")
    if [[ "$RESTRICTED" == "0" ]]; then
      AVAILABLE_SKUS+=("$sku")
    fi
  done

  if [[ ${#AVAILABLE_SKUS[@]} -eq 0 ]]; then
    continue
  fi

  RG_FOR_REG="${RG_NAME}-${reg}"
  if ! az group create --name "${RG_FOR_REG}" --location "${reg}" --output none 2>/dev/null; then
    continue
  fi

  for sku in "${AVAILABLE_SKUS[@]}"; do
    echo "  -> Thu tao VM tai Region=${reg}, SKU=${sku}..."
    if az vm create \
      --resource-group "${RG_FOR_REG}" \
      --name "${VM_NAME}" \
      --location "${reg}" \
      --image Canonical:ubuntu-24_04-lts:server:latest \
      --size "${sku}" \
      --admin-username "${ADMIN_USER}" \
      --ssh-key-values "${PUB_KEY_FILE}" \
      --public-ip-sku Standard \
      --public-ip-address-dns-name "${DNS_LABEL}" \
      --os-disk-size-gb 30 \
      --storage-sku StandardSSD_LRS \
      --output none 2>/tmp/az_vm_err.log; then
      RG_NAME="${RG_FOR_REG}"
      SELECTED_LOCATION="${reg}"
      SELECTED_SKU="${sku}"
      VM_CREATED="true"
      break 2
    else
      ERR_MSG=$(tr '\n' ' ' < /tmp/az_vm_err.log)
      echo "     [Skip] ${ERR_MSG:0:180}"
      if echo "$ERR_MSG" | grep -qiE "RequestDisallowedByAzure|AuthorizationFailed|Location"; then
        az group delete --name "${RG_FOR_REG}" --yes --no-wait >/dev/null 2>&1 || true
        break
      fi
    fi
  done
  if [[ "${VM_CREATED}" != "true" ]]; then
    az group delete --name "${RG_FOR_REG}" --yes --no-wait >/dev/null 2>&1 || true
  fi
done

if [[ "${VM_CREATED}" != "true" ]]; then
  echo "[LOI] Khong tao duoc VM. Chi tiet loi:"
  cat /tmp/az_vm_err.log || true
  exit 1
fi

az vm open-port --resource-group "${RG_NAME}" --name "${VM_NAME}" --port 80 --priority 1010 --output none
az vm open-port --resource-group "${RG_NAME}" --name "${VM_NAME}" --port 443 --priority 1020 --output none

echo "[5/5] Tao Azure Storage Account '${STORAGE_NAME}' (uploads + backups)..."
az storage account create \
  --name "${STORAGE_NAME}" \
  --resource-group "${RG_NAME}" \
  --location "${SELECTED_LOCATION}" \
  --sku Standard_LRS \
  --kind StorageV2 \
  --allow-blob-public-access true \
  --output none 2>/dev/null || \
az storage account create \
  --name "${STORAGE_NAME}" \
  --resource-group "${RG_NAME}" \
  --location "${SELECTED_LOCATION}" \
  --sku Standard_LRS \
  --kind StorageV2 \
  --output none || true

CONN_STR=$(az storage account show-connection-string --name "${STORAGE_NAME}" --resource-group "${RG_NAME}" --query connectionString -o tsv 2>/dev/null || true)
if [[ -n "$CONN_STR" ]]; then
  az storage container create --name uploads --connection-string "$CONN_STR" --public-access blob --output none 2>/dev/null || \
  az storage container create --name uploads --connection-string "$CONN_STR" --output none 2>/dev/null || true
  az storage container create --name backups --connection-string "$CONN_STR" --output none 2>/dev/null || true
fi

VM_IP=$(az vm show -d -g "${RG_NAME}" -n "${VM_NAME}" --query publicIps -o tsv)
VM_FQDN=$(az network public-ip show -g "${RG_NAME}" -n "${VM_NAME}PublicIP" --query dnsSettings.fqdn -o tsv 2>/dev/null || echo "${DNS_LABEL}.${SELECTED_LOCATION}.cloudapp.azure.com")

echo ""
echo "SAFESOLO_AZURE_RESULT_BEGIN"
echo "VM_IP=${VM_IP}"
echo "VM_FQDN=${VM_FQDN}"
echo "VM_REGION=${SELECTED_LOCATION}"
echo "VM_SKU=${SELECTED_SKU}"
echo "ADMIN_USER=${ADMIN_USER}"
echo "STORAGE_NAME=${STORAGE_NAME}"
echo "CONN_STR=${CONN_STR}"
echo "SAFESOLO_AZURE_RESULT_END"
