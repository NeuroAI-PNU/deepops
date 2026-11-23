#!/bin/sh
# neuroai6 (2026-11-20): GPU power limit by time of day (fan noise vs throughput).
# Day 08:00-20:59 -> DAY_W (300 W: two full cards ~8,400-8,900 rpm), night 21:00-07:59 -> NIGHT_W (400 W:
# ~17-20 % more throughput, but fans reach 11-13k rpm). 300 W is the card's minimum (range 300-600 W).
# 2026-11-23: by day also cap the SM clock of DAY_CLOCK_GPU (GPU1, DA:00.0) at DAY_CLOCK_MHZ: that card
# whines (metallic coil noise) under GROMACS; 1800 MHz costs ~2.7 % gmx ns/day. Released at night.
# Run at boot by nvidia-power-limit.service and at 08:00/21:00 by nvidia-power-limit.timer.
DAY_W=${DAY_W:-300}
NIGHT_W=${NIGHT_W:-400}
DAY_CLOCK_GPU=${DAY_CLOCK_GPU:-GPU-1c9d3825-e836-f08e-7f60-e5b11f0dfe6a}
DAY_CLOCK_MHZ=${DAY_CLOCK_MHZ:-1800}
h=$(date +%H)
if [ "$h" -ge 21 ] || [ "$h" -lt 8 ]; then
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
