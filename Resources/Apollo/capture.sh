# capture [name] [dumpcap options…] — record this network's traffic onto the
# stick. Packaged by Hosts/Apollo/system.nix.
#
# Ctrl-C stops it. Files go to ~/Stick/captures/, 100 MB each, the newest 20
# kept, so a capture left running fills 2 GB at most. Open one with
#   termshark -r <file>          (Wireshark, in the terminal)
# or copy it off the stick and open it in Wireshark anywhere.
#
# What a PC on a switched network can see: its own traffic, plus everything
# sent to all (DHCP, ARP, mDNS, SSDP — which is how Sonos and TVs find each
# other). Not other devices' own traffic: that needs the router's or a managed
# switch's mirror port.
name=""
if [ $# -gt 0 ] && [ "${1#-}" = "$1" ]; then
  name="$1"
  shift
fi

iface=$(ip -4 route show default | awk '{print $5; exit}')
[ -n "$iface" ] || { echo "no network — plug in a cable, or nmtui for Wi-Fi"; exit 1; }

base=/stick/captures
if ! mountpoint -q /stick; then
  echo "! the stick's drive part isn't mounted — recording to ~/captures, which is gone at reboot"
  base="$HOME/captures"
fi
mkdir -p "$base"
file="$base/$(date +%F_%H%M)${name:+-$name}.pcapng"

echo "recording $iface → $file"
echo "(this PC's own traffic and the network's broadcasts; Ctrl-C to stop)"
exec dumpcap -i "$iface" -b filesize:102400 -b files:20 -w "$file" "$@"
