# netcheck [name] [--deep] [--no-speed] — survey the network this PC is on and
# save a report onto the stick. Packaged by Hosts/Apollo/system.nix.
#
#   netcheck               ~2 minutes, into ~/Stick/netcheck/<date>/
#   netcheck mums-house    the same, with a name on the folder
#   netcheck --deep        also every device's common open ports (slower)
#   netcheck --no-speed    skip the speed test
#
# What it records, each as report.txt plus the tools' own output in raw/:
#   this PC      address, router, DNS, and the cable's link speed (or Wi-Fi's
#                signal and rate)
#   devices      everything that answers on the network: address, maker (from
#                its MAC), its name, and what it announces about itself (mDNS
#                and UPnP — Sonos, printers, TVs, Chromecasts, the router)
#   Sonos        every speaker: room, model, software version; the household's
#                rooms and groups
#   the router   its UPnP status and port forwards
#   the line     loss and delay to the router and to the internet, DNS speed,
#                where along the way delay starts, and a speed test
#
# Local and read-only, except the speed test (Ookla's servers) and a few
# pings and DNS lookups to the internet. Best effort: a section that can't run
# says so and the rest carry on.
set +e
deep=0 speed=1 name=""
for a in "$@"; do
  case "$a" in
    --deep) deep=1 ;;
    --no-speed) speed=0 ;;
    -h|--help)
      cat <<'USAGE'
netcheck               survey this network, ~2 minutes, into ~/Stick/netcheck/<date>/
netcheck mums-house    the same, with a name on the folder
netcheck --deep        also every device's common open ports (slower)
netcheck --no-speed    skip the speed test
USAGE
      exit 0 ;;
    -*) echo "unknown option: $a"; exit 2 ;;
    *) name="$a" ;;
  esac
done

read -r iface gw < <(ip -4 route show default | awk '{print $5, $3; exit}')
[ -n "$iface" ] || { echo "no network — plug in a cable, or nmtui for Wi-Fi"; exit 1; }
cidr=$(ip -4 -o addr show dev "$iface" | awk '{print $4; exit}')
myip=${cidr%/*}
# What to sweep: the network itself, unless it is bigger than a /22 (1024
# addresses) — then only this PC's /24, which is where a home's devices are.
scan="$cidr"
if [ "${cidr#*/}" -lt 22 ]; then
  scan="${myip%.*}.0/24"
fi

base=/stick/netcheck
if ! mountpoint -q /stick; then
  echo "! the stick's drive part isn't mounted — saving to ~/netcheck, which is gone at reboot"
  base="$HOME/netcheck"
fi
dir="$base/$(date +%F_%H%M)${name:+-$name}"
raw="$dir/raw"
mkdir -p "$raw"
report="$dir/report.txt"
: > "$report"

out()  { printf '%s\n' "$*" | tee -a "$report"; }
head_() { out ""; out "── $* $(printf '─%.0s' $(seq 1 $((60 - ${#1}))))"; }
note() { FINDINGS+=("$*"); }
FINDINGS=()
# sudo once up front, so the scans don't stop halfway for it.
sudo -v

out "netcheck  $(date '+%a %d %b %Y %H:%M')${name:+  ($name)}"
out "saved to  $dir"

# ── this PC ──────────────────────────────────────────────────────────────────
head_ "This PC"
{ ip addr; echo; ip route; echo; cat /etc/resolv.conf; echo; nmcli dev show "$iface"; } > "$raw/this-pc.txt" 2>&1
dns=$(awk '/^nameserver/ {print $2}' /etc/resolv.conf | paste -sd' ')
out "interface  $iface  $cidr"
out "router     $gw"
out "dns        ${dns:-none}"
if [ -d "/sys/class/net/$iface/wireless" ]; then
  iw dev "$iface" link > "$raw/wifi.txt" 2>&1
  ssid=$(awk -F': ' '/SSID/ {print $2; exit}' "$raw/wifi.txt")
  sig=$(awk '/signal/ {print $2; exit}' "$raw/wifi.txt")
  rate=$(awk -F': ' '/tx bitrate/ {print $2; exit}' "$raw/wifi.txt")
  freq=$(awk '/freq/ {print $2; exit}' "$raw/wifi.txt")
  out "wi-fi      '$ssid'  signal ${sig:-?} dBm  ${freq:-?} MHz  ${rate:-?}"
  [ -n "$sig" ] && [ "${sig%.*}" -lt -70 ] && note "Wi-Fi signal here is weak (${sig} dBm) — results below are about this spot as much as the network"
else
  sudo ethtool "$iface" > "$raw/link.txt" 2>&1
  lspeed=$(awk -F': ' '/Speed:/ {print $2}' "$raw/link.txt")
  duplex=$(awk -F': ' '/Duplex:/ {print $2}' "$raw/link.txt")
  out "cable      ${lspeed:-?} ${duplex:-} duplex"
  case "$lspeed" in
    10Mb/s|100Mb/s) note "the cable came up at $lspeed, not 1000Mb/s — a damaged cable, a 2-pair cable, or an old switch/port in the way" ;;
  esac
  [ "$duplex" = "Half" ] && note "the cable is at half duplex — something in the way is misconfigured or failing"
fi
sudo lldpcli show neighbors > "$raw/lldp.txt" 2>&1
sw=$(awk -F': *' '/SysName/ {print $2; exit}' "$raw/lldp.txt")
port=$(awk -F': *' '/PortDescr|PortID/ {print $2; exit}' "$raw/lldp.txt")
[ -n "$sw" ] && out "switch     $sw  port ${port:-?}"

# ── devices ──────────────────────────────────────────────────────────────────
head_ "Devices"
out "looking at $scan (ARP, mDNS, UPnP — about 30 seconds)…"
[ "$scan" != "$cidr" ] && out "(the network is $cidr; only this PC's /24 is swept)"
sudo arp-scan --interface="$iface" --plain "$scan" > "$raw/arp-scan.txt" 2>&1
sudo nmap -sn -oG "$raw/nmap-hosts.gnmap" "$scan" > /dev/null 2>&1
timeout 12 avahi-browse -aprt > "$raw/mdns.txt" 2>/dev/null
sudo timeout 20 nmap -e "$iface" --script broadcast-upnp-info,broadcast-dhcp-discover > "$raw/upnp-broadcast.txt" 2>&1

# One table: address → maker, name, what it announces.
declare -A MAC VENDOR NAME SVC
while IFS=$'\t' read -r ip mac vendor; do
  [[ "$ip" =~ ^[0-9.]+$ ]] || continue
  MAC[$ip]=$mac; VENDOR[$ip]=$vendor
done < "$raw/arp-scan.txt"
while read -r line; do
  ip=$(awk '{print $2}' <<<"$line")
  n=$(sed -n 's/^Host: [0-9.]* (\([^)]*\)).*/\1/p' <<<"$line")
  [[ "$ip" =~ ^[0-9.]+$ ]] || continue
  [ -n "$n" ] && NAME[$ip]=$n
  : "${MAC[$ip]:=}"
done < <(grep 'Status: Up' "$raw/nmap-hosts.gnmap")
# avahi -p -r: "=;iface;IPv4;name;type;domain;host.local;address;port;txt"
while IFS=';' read -r kind _ proto svname svtype _ host addr _; do
  [ "$kind" = "=" ] && [ "$proto" = "IPv4" ] || continue
  [[ "$addr" =~ ^[0-9.]+$ ]] || continue
  : "${MAC[$addr]:=}"
  [ -n "${NAME[$addr]:-}" ] || NAME[$addr]=${host%.local}
  case " ${SVC[$addr]:-} " in *" ${svtype#_} "*) ;; *) SVC[$addr]="${SVC[$addr]:-} ${svtype#_}" ;; esac
  : "$svname"
done < "$raw/mdns.txt"

mapfile -t IPS < <(printf '%s\n' "${!MAC[@]}" | sed '/^$/d' | sort -t. -k1,1n -k2,2n -k3,3n -k4,4n)
out "$(printf '%-15s  %-17s  %-24s  %-26s  %s' address mac maker name announces)"
for ip in "${IPS[@]}"; do
  tag=""
  [ "$ip" = "$gw" ] && tag=" (router)"
  [ "$ip" = "$myip" ] && tag=" (this PC)"
  svc=$(sed 's/\._tcp//g; s/\._udp//g; s/^ //' <<<"${SVC[$ip]:-}")
  out "$(printf '%-15s  %-17s  %-24.24s  %-26.26s  %s' "$ip" "${MAC[$ip]:--}" "${VENDOR[$ip]:--}" "${NAME[$ip]:--}$tag" "$svc")"
done
out "${#IPS[@]} devices answered."

# ── Sonos ────────────────────────────────────────────────────────────────────
head_ "Sonos"
# Every live address, asked for a Sonos device description on port 1400 —
# the speakers' own web server. Works whether or not multicast discovery does.
sonos=()
for ip in "${IPS[@]}"; do
  (
    f="$raw/sonos-$ip.xml"
    if ! { curl -s -m 3 "http://$ip:1400/xml/device_description.xml" -o "$f" && grep -q -i sonos "$f"; }; then
      rm -f "$f"
    fi
  ) &
done
wait
tag() { grep -o "<$2>[^<]*</$2>" "$1" | head -1 | sed "s/<[^>]*>//g"; }
for f in "$raw"/sonos-*.xml; do
  [ -f "$f" ] || continue
  ip=${f##*/sonos-}; ip=${ip%.xml}
  sonos+=("$ip")
  out "$(printf '%-15s  %-18s  %-22s  software %s  serial %s' "$ip" \
    "$(tag "$f" roomName)" "$(tag "$f" modelName)" "$(tag "$f" softwareVersion)" "$(tag "$f" serialNum)")"
done
if [ ${#sonos[@]} -gt 0 ]; then
  sonos "${sonos[0]}" sysinfo > "$raw/sonos-sysinfo.txt" 2>&1
  sonos "${sonos[0]}" groups > "$raw/sonos-groups.txt" 2>&1
  out ""
  out "groups:"
  sed 's/^/  /' "$raw/sonos-groups.txt" | tee -a "$report"
  out "(raw/sonos-sysinfo.txt: every speaker in the household, as Sonos sees it)"
  note "${#sonos[@]} Sonos speaker(s) found — detail in the Sonos section and raw/sonos-*"
else
  out "none answered on port 1400."
  out "Sonos speakers on another network (a guest Wi-Fi, a separate mesh node"
  out "network, a VLAN) or behind client isolation won't show from here."
fi

# ── the router ───────────────────────────────────────────────────────────────
head_ "Router"
curl -s -m 5 -I "http://$gw" > "$raw/router-http.txt" 2>&1
server=$(awk -F': ' 'tolower($1) == "server" {print $2}' "$raw/router-http.txt" | tr -d '\r')
out "address    $gw  maker ${VENDOR[$gw]:-?}${server:+  web server: $server}"
upnpc -s > "$raw/upnp-status.txt" 2>&1
upnpc -l > "$raw/upnp-forwards.txt" 2>&1
if grep -q "Found valid IGD" "$raw/upnp-status.txt"; then
  ext=$(awk -F'= ' '/ExternalIPAddress/ {print $2}' "$raw/upnp-status.txt")
  fwd=$(grep -cE '^ *[0-9]+ (TCP|UDP)' "$raw/upnp-forwards.txt")
  out "UPnP       on — public address ${ext:-?}, ${fwd:-0} port forward(s) made by devices (raw/upnp-forwards.txt)"
  [ "${fwd:-0}" -gt 0 ] && note "the router has ${fwd} UPnP port forward(s) open — raw/upnp-forwards.txt lists which device asked for each"
else
  out "UPnP       off, or not answering"
fi

# ── the line ─────────────────────────────────────────────────────────────────
head_ "The line"
pingsum() {  # pingsum HOST → "loss% avg max" (ms)
  ping -n -q -c 20 -i 0.2 -W 2 "$1" 2>/dev/null | awk -F'[ /]' '
    /packet loss/ { for (i = 1; i <= NF; i++) if ($i ~ /%$/) loss = $i }
    /^rtt|^round-trip/ { avg = $8; max = $9 }
    END { printf "%s %s %s", (loss == "" ? "100%" : loss), (avg == "" ? "-" : avg), (max == "" ? "-" : max) }'
}
read -r gl ga gm < <(pingsum "$gw")
read -r il ia im < <(pingsum 1.1.1.1)
out "to the router     loss $gl  avg ${ga} ms  worst ${gm} ms"
out "to the internet   loss $il  avg ${ia} ms  worst ${im} ms  (1.1.1.1)"
case "$gl" in
  0%) ;;
  100%) note "the router didn't answer ping at all — some are set not to; if pages load, that's all it is" ;;
  *) note "packets are being lost between this PC and the router ($gl) — the cable, the switch, or the router itself" ;;
esac
[ "$gl" = "0%" ] && [ "$il" != "0%" ] && note "the router is clean but the internet loses $il — beyond the router: the modem or the provider"

dnsq() { dig +tries=1 +time=3 "$1" "$2" | awk '/Query time/ {print $4}'; }
first=${dns%% *}
if [ -n "$first" ]; then
  d1=$(dnsq "@$first" "nixos.org"); d2=$(dnsq "@1.1.1.1" "nixos.org")
  out "dns lookup        ${d1:-failed} ms via $first, ${d2:-failed} ms via 1.1.1.1"
  [ -z "$d1" ] && note "the network's own DNS ($first) didn't answer — pages would fail to load while the line is fine"
  [ -n "$d1" ] && [ "$d1" -gt 150 ] && note "the network's DNS is slow (${d1} ms) — pages would hang before they load"
fi
sudo mtr -r -w -c 10 -n 1.1.1.1 > "$raw/mtr.txt" 2>&1
out "route to the internet (raw/mtr.txt):"
sed -n '3,$p' "$raw/mtr.txt" | sed 's/^/  /' | tee -a "$report"

if [ "$speed" = 1 ]; then
  out ""
  out "speed test (Ookla, ~30 seconds)…"
  speedtest --accept-license --accept-gdpr -f json > "$raw/speedtest.json" 2>"$raw/speedtest.err"
  if jq -e .download >/dev/null 2>&1 < "$raw/speedtest.json"; then
    jq -r '"down \(.download.bandwidth * 8 / 1e6 | floor) Mb/s  up \(.upload.bandwidth * 8 / 1e6 | floor) Mb/s  ping \(.ping.latency | floor) ms  jitter \(.ping.jitter | floor) ms  loss \(.packetLoss // 0)%\nisp \(.isp)  server \(.server.name), \(.server.location)\nresult \(.result.url)"' \
      < "$raw/speedtest.json" | tee -a "$report"
  else
    out "the speed test didn't run (raw/speedtest.err)"
  fi
fi

# ── deep ─────────────────────────────────────────────────────────────────────
if [ "$deep" = 1 ]; then
  head_ "Open ports (--deep)"
  out "the 100 most common ports on every device (a few minutes)…"
  sudo nmap -T4 --top-ports 100 --open -sV --version-light -oN "$raw/ports.txt" "${IPS[@]}" > /dev/null 2>&1
  grep -E '^Nmap scan report|^[0-9]+/(tcp|udp) +open' "$raw/ports.txt" \
    | sed 's/^Nmap scan report for /\n/' | tee -a "$report"
fi

# ── summary ──────────────────────────────────────────────────────────────────
head_ "Worth a look"
if [ ${#FINDINGS[@]} -eq 0 ]; then
  out "nothing stood out."
else
  for f in "${FINDINGS[@]}"; do out "• $f"; done
fi
out ""
out "Everything is in $dir"
sync
