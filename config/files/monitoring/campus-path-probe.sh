#!/usr/bin/env bash
# campus-path-probe.sh - measures the path from this node out to the PNU campus
# network (10.125.x), exported via node_exporter's textfile collector
# (/run/prometheus is already mounted into the container).
#
# Why this exists (2026-09-11): a report of "the internet is fine but 10.125 keeps
# cutting out" could not be confirmed or denied after the fact, because nothing
# measured that path - Prometheus only watches the six 192.168.0.x boxes. Five
# minutes of live pinging showed 0% loss everywhere, which proves nothing about
# what happened yesterday. sshd had logged four preauth disconnects from
# 10.125.195.21 the morning before while the head node itself was idle (disk 8%,
# load1 2.83, ldap probe 0.01s), so the drop was in the path, not in the server.
#
# Note that 10.125.x is NOT a separate link: it leaves via the same default
# gateway (192.168.0.1) as internet traffic. So 192.168.0.1 and 8.8.8.8 are
# measured alongside it purely to localise a fault - if all four degrade together
# it is the lab uplink, if only the 10.125 targets do it is the campus side.
set -uo pipefail

OUT=/run/prometheus/campus_path.prom
TMP="$OUT.$$"
COUNT=5
INTERVAL=0.2
DEADLINE=1

# target|role - role is a label so a graph can be read without knowing the IPs.
TARGETS=(
  "192.168.0.1|lab_router"
  "10.125.195.250|campus_wan"
  "10.125.192.99|campus_server"  # med-bmi-g01 (moved from 10.125.210.15 on 2026-12-10)
  "8.8.8.8|internet"
)

mkdir -p /run/prometheus

{
  echo "# HELP campus_path_up Whether the target answered at least one ICMP echo."
  echo "# TYPE campus_path_up gauge"
  echo "# HELP campus_path_loss_ratio Fraction of ICMP echoes lost (0.0-1.0)."
  echo "# TYPE campus_path_loss_ratio gauge"
  echo "# HELP campus_path_rtt_seconds Average round-trip time."
  echo "# TYPE campus_path_rtt_seconds gauge"
} > "$TMP"

for entry in "${TARGETS[@]}"; do
  target="${entry%%|*}"
  role="${entry##*|}"

  out=$(ping -n -q -c "$COUNT" -i "$INTERVAL" -W "$DEADLINE" "$target" 2>/dev/null)

  # "5 packets transmitted, 4 received, 20% packet loss"
  recv=$(printf '%s' "$out" | awk '/packets transmitted/{print $4}')
  [ -z "$recv" ] && recv=0

  # rtt min/avg/max/mdev = 0.100/0.176/1.078/0.066 ms  -> field 2 is avg, in ms.
  avg_ms=$(printf '%s' "$out" | awk -F'[ /]' '/^rtt|^round-trip/{print $8}')

  if [ "$recv" -gt 0 ]; then
    up=1
  else
    up=0
  fi
  loss=$(awk -v r="$recv" -v c="$COUNT" 'BEGIN{printf "%.4f", (c-r)/c}')

  {
    echo "campus_path_up{target=\"$target\",role=\"$role\"} $up"
    echo "campus_path_loss_ratio{target=\"$target\",role=\"$role\"} $loss"
    # Emit RTT only when we actually have one. A zero here would be a lie that
    # drags any avg_over_time() graph toward zero exactly when the path is worst.
    if [ -n "$avg_ms" ]; then
      awk -v m="$avg_ms" -v t="$target" -v r="$role" \
        'BEGIN{printf "campus_path_rtt_seconds{target=\"%s\",role=\"%s\"} %.6f\n", t, r, m/1000}'
    fi
  } >> "$TMP"
done

# Counter of sshd sessions dropped during auth by clients on the campus range.
# This is the machine-readable version of the only hard evidence the original
# report left behind. journalctl --since keeps this bounded; the value is a
# running total for the current boot, which is what a counter should be.
preauth=$(journalctl -u ssh --since "@$(cut -d. -f1 /proc/uptime | \
            awk -v n="$(date +%s)" '{printf "%d", n-$1}')" --no-pager 2>/dev/null |
          grep -c 'Connection closed by authenticating user .* 10\.125\.' || true)
[ -z "$preauth" ] && preauth=0

{
  echo "# HELP campus_sshd_preauth_closes_total sshd connections dropped during authentication by clients on 10.125.x, this boot."
  echo "# TYPE campus_sshd_preauth_closes_total counter"
  echo "campus_sshd_preauth_closes_total $preauth"
} >> "$TMP"

# Atomic replace so node_exporter never reads a half-written file.
mv -f "$TMP" "$OUT"
chmod 644 "$OUT"
