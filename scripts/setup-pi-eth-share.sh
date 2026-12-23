#!/usr/bin/env bash
set -euo pipefail

# Configure Raspberry Pi eth0 to share wlan0 internet via NetworkManager.
# Usage:
#   ./scripts/setup-pi-eth-share.sh [ETH_IFACE] [WIFI_IFACE] [CON_NAME]

ETH_IFACE="${1:-eth0}"
WIFI_IFACE="${2:-wlan0}"
CON_NAME="${3:-eth-share}"

echo "[1/4] Checking dnsmasq-base..."
if ! dpkg -s dnsmasq-base >/dev/null 2>&1; then
  echo "dnsmasq-base not found. Installing dnsmasq-base only (avoids port 53 conflict)..."
  sudo apt update && sudo apt install -y dnsmasq-base
else
  echo "dnsmasq-base is installed."
fi

echo "[2/4] Checking $WIFI_IFACE IP and internet..."
WIFI_IP="$(ip -4 -brief addr show "$WIFI_IFACE" | awk '{print $3}' || true)"
if [[ -z "$WIFI_IP" ]]; then
  echo "ERROR: $WIFI_IFACE has no IPv4 address. Connect to your mobile hotspot first."
  exit 1
fi
if [[ "$WIFI_IP" == 10.42.0.* ]]; then
  echo "ERROR: $WIFI_IFACE ($WIFI_IP) clashes with NetworkManager's default 10.42.0.0/24 shared subnet."
  exit 1
fi
echo "$WIFI_IFACE IP: $WIFI_IP"
ping -c 3 -I "$WIFI_IFACE" 8.8.8.8

echo "[3/4] Creating/updating NetworkManager profile '$CON_NAME'..."
if nmcli -t -f NAME connection show | grep -Fxq "$CON_NAME"; then
  sudo nmcli connection modify "$CON_NAME" \
    ipv4.method shared \
    ipv6.method ignore \
    connection.autoconnect yes \
    connection.autoconnect-priority 100
else
  sudo nmcli connection add \
    con-name "$CON_NAME" \
    type ethernet \
    ifname "$ETH_IFACE" \
    ipv4.method shared \
    ipv6.method ignore \
    connection.autoconnect yes \
    connection.autoconnect-priority 100
fi

echo "[4/4] Ready to activate '$CON_NAME' on $ETH_IFACE."
echo "WARNING: If you are connected over SSH on $ETH_IFACE, your session WILL drop now."
echo "Afterwards, switch your laptop Ethernet back to 'auto' and reconnect via: ssh <pi-user>@10.42.0.1"
read -r -p "Proceed with activating '$CON_NAME'? [y/N] " REPLY
if [[ "$REPLY" =~ ^[Yy]$ ]]; then
  sudo nmcli connection up "$CON_NAME"
else
  echo "Skipped activation. Run manually when ready: sudo nmcli connection up \"$CON_NAME\""
fi
