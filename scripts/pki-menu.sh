#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPTS_DIR="$ROOT_DIR/scripts"
CLIENT_VPN_DIR="$ROOT_DIR/client-vpn"

run_script() {
  local script_path="$1"

  if [[ ! -f "$script_path" ]]; then
    echo "ERROR: Script not found: $script_path"
    return 1
  fi

  chmod +x "$script_path"

  echo
  echo "Running: $script_path"
  echo "--------------------------------------"
  "$script_path"
}

while true; do
  clear
  echo "======================================"
  echo " PKI-as-a-Service Control Menu"
  echo "======================================"
  echo
  echo "1) Start infrastructure on OVHcloud"
  echo "2) Setup Vault"
  echo "3) Setup WireGuard VPN for Vault"
  echo "4) Setup Vault OTP"
  echo "5) Login / verify OTP"
  echo "6) Extend certificate"
  echo "7) Revoke certificate"
  echo "8) Demo certificate monitoring logs"
  echo "9) Show active certificates"
  echo "10) Show all certificates"
  echo "11) Run PKI tests"
  echo "12) Demo in-place certificate renewal"
  echo "13) Unseal all vault instances (for testing)"
  echo "14) Run all Network-Policies tests"
  echo "15) Backup vault"
  echo "16) Restore vault from backup"
  echo "0) Exit"
  echo
  read -rp "Choose an option: " choice

  case "$choice" in
    1)
      run_script "$SCRIPTS_DIR/startup.sh"
      ;;
    2)
      run_script "$SCRIPTS_DIR/setup-vault.sh"
      ;;
    3)
      run_script "$CLIENT_VPN_DIR/setup-wireguard-vault.sh"
      ;;
    4)
      run_script "$CLIENT_VPN_DIR/setup-vault-otp.sh"
      ;;
    5)
      run_script "$CLIENT_VPN_DIR/vault-otp-login.sh"
      ;;
    6)
      run_script "$SCRIPTS_DIR/extend-certificate.sh"
      ;;
    7)
      run_script "$SCRIPTS_DIR/revoke-cert.sh"
      ;;
    8)
      cd ..
      run_script "$SCRIPTS_DIR/demo-cert-monitoring-logs.sh"
      ;;
    9)
      cd ..
      run_script "$SCRIPTS_DIR/show-active-certificates.sh"
      ;;
    10)
      run_script "$SCRIPTS_DIR/showAllCertificates.sh"
      ;;
    11)
      cd ..
      run_script "$SCRIPTS_DIR/run-pki-tests.sh"
      ;;
    12) 
      cd ..
      run_script "$SCRIPTS_DIR/demo-in-place-renewal.sh"
      ;;
    13)
      run_script "$SCRIPTS_DIR/unseal-vault.sh"
      ;;
    14)
      cd ../kubernetes/network-policies
      kubectl apply -f .
      ;;
    15)
      run_script "$SCRIPTS_DIR/Backup-vault.sh"
      ;;
    16)
      echo "Available backups:"

      mapfile -t BACKUPS < <(find ../vault/backups -name "*.snap" | sort)

      for i in "${!BACKUPS[@]}"; do
        echo "$((i+1))) ${BACKUPS[$i]}"
      done

      echo
      echo "Choose backup number:"
      read -r BACKUP_CHOICE

      BACKUP_PATH="${BACKUPS[$((BACKUP_CHOICE-1))]}"

      if [[ -z "$BACKUP_PATH" ]]; then
        echo "Invalid selection."
      else
        echo
        echo "Running: $SCRIPTS_DIR/restore-vault.sh $BACKUP_PATH"
        echo "--------------------------------------"
        "$SCRIPTS_DIR/restore-vault.sh" "$BACKUP_PATH"
      fi
      ;;
    0)
      echo "Exiting..."
      exit 0
      ;;
    *)
      echo "Invalid option."
      ;;
  esac

  echo
  read -rp "Press Enter to return to menu..."

done