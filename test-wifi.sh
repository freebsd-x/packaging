#!/bin/sh
# What rc.d/freebsdx_wifi writes for an adapter nobody has set up, and that it changes nothing
# where somebody has. As a normal user, in a temporary folder; the system isn't touched.
#   packaging/test-wifi.sh
set -eu
rc=${WIFI:-$(cd "$(dirname "$0")" && pwd)/../core/xserver/rc.d/freebsdx_wifi}
w=$(mktemp -d -t fbx-wifi); trap 'rm -rf "$w"' EXIT
mkdir -p "$w/etc" "$w/var/db"
printf '#!/bin/sh\necho "$*" >> %s/started\n' "$w" > "$w/netif"; chmod +x "$w/netif"
fresh() { rm -f "$w/started" "$w/etc/wpa_supplicant.conf"; echo 'hostname="x"' > "$w/etc/rc.conf"; echo Asia/Seoul > "$w/var/db/zoneinfo"; }
start() { FBX_WIFI_ROOT="$w" FBX_WIFI_DEVICES="$1" FBX_WIFI_NETIF="$w/netif" sh "$rc" onestart > "$w/out" 2>&1 || true; }
has() { sysrc -f "$w/etc/rc.conf" -n -i "$1"; }
same() { [ "$2" = "$3" ] || { echo "FAIL $1: '$2', not '$3'" >&2; cat "$w/out" "$w/etc/rc.conf" >&2; exit 1; }; echo "ok   $1"; }

fresh; start "iwm0"
same "an adapter gets an interface" "$(has wlans_iwm0), $(has ifconfig_wlan0), $(has create_args_wlan0)" "wlan0, WPA DHCP, country KR"
same "it's started at once" "$(cat "$w/started")" wlan0
same "the list of networks is root's alone" "$(stat -f %Lp "$w/etc/wpa_supplicant.conf") $(grep -c network= "$w/etc/wpa_supplicant.conf")" "600 0"
echo 'network={ ssid="mine" }' >> "$w/etc/wpa_supplicant.conf"; cp "$w/etc/rc.conf" "$w/before"; cp "$w/etc/wpa_supplicant.conf" "$w/nets"; rm "$w/started"
start "iwm0"
cmp -s "$w/etc/rc.conf" "$w/before" && cmp -s "$w/etc/wpa_supplicant.conf" "$w/nets" && [ ! -e "$w/started" ] && echo "ok   the next start changes nothing" || { echo "FAIL the next start" >&2; exit 1; }
start "iwm0 rtwn0"; same "another adapter gets the next one" "$(has wlans_iwm0) $(has wlans_rtwn0) $(cat "$w/started")" "wlan0 wlan1 wlan1"
fresh; printf 'wlans_ath0="wlan0"\nifconfig_wlan0="WPA SYNCDHCP"\n' >> "$w/etc/rc.conf"; cp "$w/etc/rc.conf" "$w/before"
start "ath0"; cmp -s "$w/etc/rc.conf" "$w/before" && [ ! -e "$w/started" ] && echo "ok   one that somebody set up stays as it is" || { echo "FAIL somebody's own" >&2; exit 1; }
fresh; echo UTC > "$w/var/db/zoneinfo"; start "iwm0"; same "no country where the time zone says none" "$(has wlans_iwm0), $(has create_args_wlan0)" "wlan0, "
fresh; rm "$w/var/db/zoneinfo"; start "iwm0"; same "nor without a time zone" "$(has wlans_iwm0), $(has create_args_wlan0)" "wlan0, "
fresh; start ""; [ ! -e "$w/etc/wpa_supplicant.conf" ] && same "no adapter, nothing done" "$(wc -l < "$w/etc/rc.conf" | tr -d ' ')" 1
