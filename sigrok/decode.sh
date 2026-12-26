#!/bin/sh
# SPDX-License-Identifier: MIT-0
# Copyright (c) 2026 Koen De Vleeschauwer
#
# The commands of a capture and their data, by DSView's st7789 decoder
# (pd/st7789) under sigrok-cli: one line a command, as
# "st7789-1: CASET(2A):  00 00 00 EF". The datasheet's names of the 4-line
# serial interface: CSX chip select, DCX the clock, SDO the data, WRX data
# or command.
#
#     sh decode.sh IN.sr
set -e
here=$(dirname "$(realpath "$0")")
SIGROKDECODE_DIR="$here/pd" sigrok-cli -i "$1" \
    -P st7789:csx=CS:dcx=SCK:sdo=SDA:wrx=DC \
    -A st7789=cmd_data
