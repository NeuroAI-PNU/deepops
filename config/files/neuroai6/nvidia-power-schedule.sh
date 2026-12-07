#!/bin/sh
# neuroai6 (2026-11-20): GPU power limit by time of day (fan noise vs throughput).
# Quiet hours NIGHT_END:00-(NIGHT_START-1):59 -> DAY_W (300 W: two full cards ~8,400-8,900 rpm); loud hours
# NIGHT_START:00-(NIGHT_END-1):59 -> NIGHT_W (400 W: ~17-20 % more throughput, but even ONE card at 400 W
# drives the fans to 11-15k rpm). 300 W is the card's minimum (range 300-600 W).
# 2026-11-27: night window moved from 21-08 to 23-07 (reports of loud noise at 21:00; people still in).
# 2026-12-07: GPU0 added (comma-separated UUIDs): it whined all weekend 12/5-6 at ~1970-2000 MHz under GROMACS and went
# quiet the moment it was capped at 1800 MHz.
# 2026-11-23: by day also cap the SM clock of DAY_CLOCK_GPU (GPU1, DA:00.0) at DAY_CLOCK_MHZ: that card
# whines (metallic coil noise) under GROMACS; 1800 MHz costs ~2.7 % gmx ns/day. Released at night.
# Run at boot by nvidia-power-limit.service and at NIGHT_END/NIGHT_START by nvidia-power-limit.timer.
DAY_W=${DAY_W:-300}
NIGHT_W=${NIGHT_W:-400}
DAY_CLOCK_GPU=${DAY_CLOCK_GPU:-GPU-c2be2c34-f8fd-a40b-d14a-107920d56b53,GPU-1c9d3825-e836-f08e-7f60-e5b11f0dfe6a}
DAY_CLOCK_MHZ=${DAY_CLOCK_MHZ:-1800}
NIGHT_START=${NIGHT_START:-23}
NIGHT_END=${NIGHT_END:-7}
h=$(date +%-H)
if [ "$h" -ge "$NIGHT_START" ] || [ "$h" -lt "$NIGHT_END" ]; then
  w=$NIGHT_W
  /usr/bin/nvidia-smi -i "$DAY_CLOCK_GPU" -rgc >/dev/null
  logger -t nvidia-power-schedule "hour $h -> ${w} W, clocks released on $DAY_CLOCK_GPU"
else
  w=$DAY_W
  if [ -n "$DAY_CLOCK_MHZ" ]; then
    /usr/bin/nvidia-smi -i "$DAY_CLOCK_GPU" -lgc 0,"$DAY_CLOCK_MHZ" >/dev/null
  else
    /usr/bin/nvidia-smi -i "$DAY_CLOCK_GPU" -rgc >/dev/null
  fi
  logger -t nvidia-power-schedule "hour $h -> ${w} W, $DAY_CLOCK_GPU clock cap ${DAY_CLOCK_MHZ:-none} MHz"
fi
exec /usr/bin/nvidia-smi -pl "$w"
