#!/bin/sh
# SPDX-License-Identifier: MIT-0
# Copyright (c) 2026 Koen De Vleeschauwer
#
# A capture of the ST7789's SPI with the DSLogic Plus and sigrok-cli, to a
# .sr file. The channels: 0 SCK, 1 SDA, 2 DC, 3 CS, 4 RES. Threshold 1.6 V
# (3.3 V logic). The trigger in sigrok's form, by channel name: CS=f (the
# first chip select), RES=r (the reset), or none.
#
#     sh capture.sh OUT.sr [RATE] [SAMPLES] [TRIGGER]
#     sh capture.sh r.sr 100MHz 4000000 CS=f
#
# Default: 100 MHz, 4 M samples (40 ms), trigger CS=f, 5 % before it.
# The capture waits for the trigger: start the traffic after it is armed,
# some seconds after the start (the analyzer loads its FPGA first).
set -e
out=$1
rate=${2:-100MHz}
samples=${3:-4000000}
trigger=${4:-CS=f}
if [ "$trigger" = none ]; then t=""; else t="-t $trigger"; fi
sigrok-cli -d dreamsourcelab-dslogic \
    -C 0=SCK,1=SDA,2=DC,3=CS,4=RES \
    -c samplerate=$rate:voltage_threshold=1.6-1.6:captureratio=5 \
    --samples "$samples" $t -o "$out"
