# Pi Hotspot-to-Ethernet Router (`nmcli` Edition)

Turn a **Raspberry Pi 4** into a zero-script, persistent **Wi-Fi-to-Ethernet NAT router** using only built-in **NetworkManager (`nmcli`)** — no legacy `dhcpcd`, no custom `hostapd`, no manual `iptables`, and no hand-edited `dnsmasq.conf`.

Built to keep an **Arch Linux laptop** with a dead Wi-Fi adapter online by routing a smartphone hotspot through a Raspberry Pi over a standard LAN cable.

![OS](https://img.shields.io/badge/Raspberry%20Pi%20OS-Bookworm%20%2F%20Trixie-C51A4A)
![Client](https://img.shields.io/badge/Laptop-Arch%20Linux-1793D1)
![Networking](https://img.shields.io/badge/Stack-NetworkManager%20(%60nmcli%60)-2E8B57)
![License](https://img.shields.io/badge/License-MIT-blue)

---

## Why I Built This

My laptop's built-in Wi-Fi adapter failed, so I needed a clean way to get reliable internet over Ethernet using hardware I already had on my desk.

Instead of fighting legacy tutorials written for `dhcpcd` and manual `iptables` rules, this setup uses **NetworkManager's `ipv4.method shared` mode**, which automatically handles:
- DHCP server (via internal `dnsmasq`)
- DNS forwarding
- Kernel IPv4 forwarding (`ip_forward`)
- NAT / masquerading

And because no monitor or keyboard was connected to the Pi, the guide also documents how to **bootstrap headless SSH directly over an Ethernet cable** when `.local` (mDNS) doesn't resolve on Arch Linux.

---

## Architecture

```text
[ Smartphone Hotspot ]
          │
          │  Wi-Fi (e.g. 172.19.59.100/24)
          ▼
[ Raspberry Pi 4 - wlan0 ]
          │
          │  NetworkManager ipv4.method=shared
          │  (NAT + IPv4 forwarding + internal dnsmasq)
          ▼
[ Raspberry Pi 4 - eth0 ]  ── fixed gateway: 10.42.0.1/24
          │
          │  Ethernet cable (Cat5e/Cat6)
          ▼
[ Arch Linux Laptop - eno1 ] ── DHCP client: 10.42.0.253/24
```

> **Note:** Make sure the smartphone hotspot subnet (here `172.19.59.0/24`) is **not** `10.42.0.0/24`, otherwise routing will clash with NetworkManager's default shared subnet.

---

## Setup & Hardware Tested

| Component | Details |
| :--- | :--- |
| Router node | Raspberry Pi 4 (headless, Wi-Fi + Ethernet) |
| Pi OS | Modern Raspberry Pi OS (Netplan + NetworkManager, `dnsmasq-base`) |
| Client machine | Laptop running Arch Linux (`NetworkManager`, built-in Ethernet `eno1`) |
| Upstream internet | Smartphone mobile hotspot (2.4 GHz recommended for stability) |
| Cable | Standard Cat5e/Cat6 Ethernet cable |

---

## Step-by-Step Guide (Complete Walkthrough)

### Phase 1 — Inspect Interfaces on the Laptop (Arch Linux)

First, verify which interface is your built-in Ethernet port (don't run Pi `wlan0` commands on the laptop!).

```bash
nmcli connection show
```

Example laptop interfaces observed:
- `eno1` (`Wired connection 1`) — built-in Ethernet port (connected to the Pi)
- `wlp3s0` — laptop Wi-Fi interface (not `wlan0`)
- `enp6s0f4u1` (`Wired connection 2`) — active USB tethering (left untouched)

---

### Phase 2 — Bootstrap Headless SSH Over Direct Ethernet

On Arch Linux, `ssh <pi-user>@raspberrypi.local` fails out of the box if `avahi` + `nss-mdns` are not configured. To find the Pi and SSH into it directly over the LAN cable, temporarily switch the **laptop's** Ethernet port to `shared` mode so it acts as a DHCP server for the Pi.

#### 1. Install `dnsmasq` on Arch Linux
```bash
sudo pacman -S --needed dnsmasq
```
> **Important:** Do **not** enable or start `dnsmasq.service`. NetworkManager spawns its own managed `dnsmasq` instance when `ipv4.method shared` is active. (Tested with `dnsmasq-2.93-2`.)

#### 2. Check & clear existing static DNS (if any)
If your wired profile has a custom DNS set, NetworkManager will reject `method=shared`. Check first:
```bash
nmcli -g ipv4.dns,ipv4.addresses,ipv4.gateway connection show "Wired connection 1"
# Example output: 8.8.8.8,8.8.4.4
```
Save that value if you want to restore it later, then clear it and enable `shared`:
```bash
sudo nmcli connection modify "Wired connection 1" \
  ipv4.dns "" \
  ipv4.ignore-auto-dns no \
  ipv4.method shared \
  ipv6.method ignore

sudo nmcli connection up "Wired connection 1"
```

#### 3. Discover the Pi's IP and SSH in
Wait ~10–15 seconds, then inspect the ARP table on `eno1`:
```bash
ip neigh show dev eno1
# Output: 10.42.0.11 lladdr <PI_MAC_ADDRESS> STALE
```
> `STALE` in the ARP cache simply means no recent packets crossed the link — SSH works normally.

Log into the Pi using the actual IP (replace `<pi-user>` with the username set in Raspberry Pi Imager):
```bash
ssh <pi-user>@10.42.0.11
```
Once the prompt changes to `<pi-user>@raspberrypi:~ $`, you are inside the Pi.

---

### Phase 3 — Audit the Raspberry Pi Side

> Do **not** switch the Pi's `eth0` to `shared` yet, or your active SSH session (`10.42.0.11`) will drop immediately.

#### 1. Check existing connections
```bash
nmcli connection show
```
*(If `nmcli` opens inside a pager showing `lines 1-4/4 (END)`, press **`q`** to return to the shell.)*

On modern Raspberry Pi OS (Netplan-backed NetworkManager), you will typically see:
- `netplan-eth0` (ethernet, `eth0`)
- `netplan-wlan0-<HOTSPOT_SSID>` (wifi, `wlan0` — pre-configured via Raspberry Pi Imager)
- `lo` (loopback)

If your Pi is **not** already connected to your hotspot, connect it now:
```bash
sudo nmcli dev wifi connect "<HOTSPOT_SSID>" password "<HOTSPOT_PASSWORD>" ifname wlan0
```

#### 2. Verify `dnsmasq-base` is installed
```bash
dpkg -s dnsmasq-base | grep Status
# Expected: Status: install ok installed
```
If it is missing, install **only `dnsmasq-base`** (while the Pi still has internet through the laptop's temporary shared Ethernet):
```bash
sudo apt update && sudo apt install -y dnsmasq-base
```
> Do **not** install the full `dnsmasq` package on Raspberry Pi OS — its standalone service binds to port 53 and can conflict with NetworkManager's internal `dnsmasq`.

#### 3. Confirm `wlan0` IP & upstream internet
```bash
ip -brief addr show wlan0
# Output: wlan0  UP  172.19.59.100/24 ...

ping -c 3 -I wlan0 8.8.8.8
```
Measured baseline from the Pi over Wi-Fi:
```text
--- 8.8.8.8 ping statistics ---
3 packets transmitted, 3 received, 0% packet loss, time 2003ms
rtt min/avg/max/mdev = 28.061/42.474/55.355/11.195 ms
ttl=113
```

---

### Phase 4 — Configure Persistent Ethernet Sharing on the Pi

Netplan-generated profiles (`netplan-eth0`) do not natively manage NetworkManager's `ipv4.method shared`. Instead of hacking the generated Netplan file, create a dedicated NetworkManager connection profile with a higher autoconnect priority (`100`) so it cleanly takes over `eth0` on every boot:

```bash
sudo nmcli connection add \
  con-name "eth-share" \
  type ethernet \
  ifname eth0 \
  ipv4.method shared \
  ipv6.method ignore \
  connection.autoconnect yes \
  connection.autoconnect-priority 100
```

#### The Cutover (Order Matters)

1. **On the Pi terminal**, activate `eth-share`:
   ```bash
   sudo nmcli connection up "eth-share"
   ```
   > **Expected behavior:** This SSH tab will immediately freeze/disconnect because `eth0` switches from DHCP client (`10.42.0.11`) to NAT gateway (`10.42.0.1`). Press `Enter` then type **`~.`** to cleanly close the hung SSH session (or close the tab).

2. **On a new laptop terminal tab**, flip the laptop's Ethernet port back to normal DHCP client (`auto`) so both sides don't fight over `10.42.0.1`:
   ```bash
   sudo nmcli connection modify "Wired connection 1" ipv4.method auto ipv6.method auto
   sudo nmcli connection up "Wired connection 1"
   ```

---

### Phase 5 — Verification & Benchmark Results

Run these checks on the **Arch Linux laptop**:

```bash
ip -brief addr show eno1
ping -c 3 10.42.0.1
ping -c 3 -I eno1 8.8.8.8
```

Actual measured results:
```text
eno1             UP             10.42.0.253/24

--- 10.42.0.1 ping statistics ---
3 packets transmitted, 3 received, 0% packet loss, time 2086ms
rtt min/avg/max/mdev = 0.157/0.261/0.334/0.075 ms     (ttl=64)

--- 8.8.8.8 ping statistics ---
3 packets transmitted, 3 received, 0% packet loss, time 2002ms
rtt min/avg/max/mdev = 67.078/78.349/92.829/10.754 ms (ttl=112)
```

**Proof of routing (TTL hop check):**
- Direct from Pi (`wlan0` → `8.8.8.8`): **`ttl=113`**
- From Laptop (`eno1` → Pi → `wlan0` → `8.8.8.8`): **`ttl=112`**

The exact `-1` TTL decrement confirms packets are routed through the Raspberry Pi as a single NAT hop.

Finally, disable Wi-Fi / USB tethering on the laptop and confirm DNS resolution:
```bash
ping -c 3 google.com
```

---

## Daily Usage

No scripts or manual commands needed after setup:
1. Turn on your smartphone hotspot.
2. Power on the Raspberry Pi 4.
3. Plug the Ethernet cable into your laptop.

Both sides auto-connect (`eth-share` at priority `100` on the Pi, `Wired connection 1` on `auto` on the laptop). To SSH into the Pi anytime, skip mDNS and go straight to its fixed gateway IP:

```bash
ssh <pi-user>@10.42.0.1
```

---

## Troubleshooting & Real Gotchas Hit Along the Way

| Error / Symptom | Root Cause | Fix |
| :--- | :--- | :--- |
| `Error: Device 'wlan0' is not a Wi-Fi device.` | Ran the Pi Wi-Fi command inside the local Arch laptop terminal (laptop Wi-Fi is `wlp3s0`, not `wlan0`). | SSH into the Pi first and confirm the prompt reads `<pi-user>@raspberrypi:~ $`. |
| `ssh: Could not resolve hostname raspberrypi.local: Name or service not known` | Arch Linux doesn't resolve `.local` mDNS out of the box without `avahi` + `nss-mdns`. | Temporarily share Ethernet from laptop → Pi and discover the real IP via `ip neigh show dev eno1`. |
| `ssh: Could not resolve hostname pi_hotspot_ip` / `10.42.0.x` | Literally pasted placeholder text instead of replacing with an actual IP. | Replace placeholders with real values returned by `ip neigh`. |
| `ipv4.dns: this property is not allowed for 'method=shared'` | Static DNS (`8.8.8.8,8.8.4.4`) was already configured on `"Wired connection 1"`. | Clear it first: `ipv4.dns "" ipv4.ignore-auto-dns no`. |
| `IP configuration could not be reserved (no available address, timeout, etc.)` | Previous `modify` failed, so `up` retried DHCP client mode with no DHCP server on the cable. | Fix the `modify` error first, then re-run `nmcli connection up`. |
| SSH terminal froze right after `sudo nmcli connection up "eth-share"` | Expected — `eth0` switched IP from `10.42.0.11` to `10.42.0.1`. | Escape with `Enter` + `~.`. Switch laptop Ethernet to `auto` and reconnect with `ssh <pi-user>@10.42.0.1`. |
| `8.8.8.8` pings fine, `google.com` doesn't resolve | DNS forwarding hiccup on client side. | Restore DNS manually on laptop: `sudo nmcli connection modify "Wired connection 1" ipv4.dns "8.8.8.8,8.8.4.4" && sudo nmcli connection up "Wired connection 1"`. |
| `Connection 'eth-share' failed` citing missing `dnsmasq` | `dnsmasq-base` missing on Pi OS. | Run `sudo apt update && sudo apt install -y dnsmasq-base` (do **not** install full `dnsmasq`). |
| Connected over LAN, no internet | IP forwarding disabled or wrong method active. | On Pi, check `sysctl net.ipv4.ip_forward` (should be `1`) and `nmcli -f ipv4.method con show eth-share` (should be `shared`). |

---

## Optional Helper Scripts

- `scripts/laptop-bootstrap.sh` — Toggle the Arch Linux laptop's Ethernet profile between `shared` (for headless Pi discovery) and `auto` (normal client mode).
- `scripts/setup-pi-eth-share.sh` — Verify `dnsmasq-base` + `wlan0` internet on the Pi, create `eth-share` idempotently, and activate it with a clear warning before dropping SSH.

---

## Privacy Note

Before posting screenshots or logs from this setup, blur or redact:
- Saved Wi-Fi SSIDs from `nmcli connection show`
- Hardware MAC addresses from `ip neigh`
- Personal usernames / hostnames / phone IPs if desired

## License

[MIT](LICENSE)
