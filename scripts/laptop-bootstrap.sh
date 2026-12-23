#!/usr/bin/env bash
set -euo pipefail

# Toggle laptop Ethernet between temporary DHCP server ("share")
# for headless Pi SSH bootstrap and normal DHCP client ("auto").
# Usage:
#   ./scripts/laptop-bootstrap.sh share [CONNECTION_NAME] [INTERFACE]
#   ./scripts/laptop-bootstrap.sh auto  [CONNECTION_NAME] [OPTIONAL_DNS_LIST]

MODE="${1:-}"
CON_NAME="${2:-Wired connection 1}"
IFACE="${3:-eno1}"

case "$MODE" in
  share)
    if ! command -v dnsmasq >/dev/null 2>&1; then
      echo "Installing dnsmasq (required by NetworkManager shared mode on Arch)..."
      sudo pacman -S --needed dnsmasq
      echo "Note: Do NOT enable dnsmasq.service; NetworkManager spawns its own instance."
    fi

    OLD_DNS="$(nmcli -g ipv4.dns connection show "$CON_NAME" || true)"
    if [[ -n "$OLD_DNS" ]]; then
      echo "Existing static DNS on '$CON_NAME': $OLD_DNS (clearing for method=shared)."
      echo "Save this value if you want to pass it back later in 'auto' mode."
    fi

    sudo nmcli connection modify "$CON_NAME" \
      ipv4.dns "" \
      ipv4.ignore-auto-dns no \
      ipv4.method shared \
      ipv6.method ignore
    sudo nmcli connection up "$CON_NAME"

    echo "Waiting 12s for Raspberry Pi to request a DHCP lease on $IFACE..."
    sleep 12
    ip neigh show dev "$IFACE"
    ;;

  auto)
    DNS_ARG="${3:-}"
    if [[ -n "$DNS_ARG" ]]; then
      sudo nmcli connection modify "$CON_NAME" ipv4.method auto ipv6.method auto ipv4.dns "$DNS_ARG"
    else
      sudo nmcli connection modify "$CON_NAME" ipv4.method auto ipv6.method auto
    fi
    sudo nmcli connection up "$CON_NAME"

    echo "Active IP on '$CON_NAME':"
    nmcli -g IP4.ADDRESS connection show "$CON_NAME"
    ;;

  *)
    echo "Usage:"
    echo "  $0 share [CONNECTION_NAME] [INTERFACE]"
    echo "  $0 auto  [CONNECTION_NAME] [OPTIONAL_DNS_LIST]"
    exit 1
    ;;
esac
