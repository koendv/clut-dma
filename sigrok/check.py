#!/usr/bin/env python3
# SPDX-License-Identifier: MIT-0
# Copyright (c) 2026 Koen De Vleeschauwer
"""A capture of the ST7789's SPI checked and listed: the bytes taken at each
rising edge of SCK while CS is low, eight to a byte.

    python3 check.py IN.sr [N]
    python3 check.py EXPORT.csv [N]

IN.sr: a capture of capture.sh (read through sigrok-cli). EXPORT.csv: an
export of DSView, a line a change, "Time(s), SCK, SDA, DC, CS[, RES]".
N: the commands listed, by default 40; all are counted.

Printed:
- the edges of RES, if captured;
- the framing: a CS fall inside a byte, a byte with DC changing inside it
  (spi_lcd: "Change DC and CS_N only when BUSY is 0");
- the SCK period: inside each byte, its first rising edge to its last
  over 7, the mean of all bytes (at 100 MHz a sample every 10 ns, a single
  interval 30 or 40 ns at 27 MHz);
- each command: its time, the time since the one before, its data bytes,
  the first of them;
- each RAMWR: its time on the wire against its bits at the SCK period, and
  the longest gap between two of its bytes; each RAMWR with a gap of more
  than a bit, its gaps.
"""
import statistics
import subprocess
import sys


def samples(path):
    """(time in s, dict of the channels) at each change."""
    if path.endswith(".csv"):
        cols = None
        for line in open(path):
            if line[0] == ";":
                continue
            p = [x.strip() for x in line.split(",")]
            if cols is None:
                cols = p[1:]
                continue
            yield float(p[0]), dict(zip(cols, map(int, p[1:])))
        return
    proc = subprocess.Popen(["sigrok-cli", "-i", path, "-O", "csv"], stdout=subprocess.PIPE, text=True)
    cols, rate, i, last = None, None, 0, None
    for line in proc.stdout:
        if line.startswith("; Samplerate:"):
            v, unit = line.split(":")[1].split()
            rate = float(v) * {"Hz": 1, "kHz": 1e3, "MHz": 1e6, "GHz": 1e9}[unit]
        elif line.startswith("; Channels"):
            cols = [c.strip() for c in line.split(":")[1].split(",")]
        elif line[0] in ";l":
            continue
        else:
            if line != last:
                yield i / rate, dict(zip(cols, map(int, line.strip().split(","))))
                last = line
            i += 1
    proc.wait()


def main():
    path = sys.argv[1]
    n = int(sys.argv[2]) if len(sys.argv) > 2 else 40
    res_edges = []
    bytes_, cur = [], []  # bytes_: (value, dc, time of its first bit, time of its last bit)
    cut, mixed = 0, 0
    p_sck, p_cs, p_res = 0, 1, None
    for t, v in samples(path):
        sck, cs, res = v["SCK"], v["CS"], v.get("RES")
        if res is not None and p_res is not None and res != p_res:
            res_edges.append((t, res))
        if cs == 0 and p_cs == 1:
            if cur:
                cut += 1
            cur = []
        if cs == 0 and sck == 1 and p_sck == 0:
            cur.append((v["SDA"], v["DC"], t))
            if len(cur) == 8:
                dcs = {b[1] for b in cur}
                if len(dcs) > 1:
                    mixed += 1
                value = 0
                for b in cur:
                    value = value << 1 | b[0]
                bytes_.append((value, cur[-1][1], cur[0][2], cur[-1][2]))
                cur = []
        p_sck, p_cs, p_res = sck, cs, res

    if res_edges:
        print("RES:", ", ".join(f"{t * 1e3:.3f} ms {'high' if r else 'low'}" for t, r in res_edges))
    print(f"{len(bytes_)} bytes; {cut} CS falls inside a byte; {mixed} bytes with DC changing inside")
    period = statistics.fmean([(b[3] - b[2]) / 7 for b in bytes_]) if bytes_ else 0
    if period:
        print(f"SCK period {period * 1e9:.2f} ns, {1e-6 / period:.2f} MHz")

    # commands: a byte with DC low, then its data bytes with DC high
    cmds = []
    for value, dc, t0, t1 in bytes_:
        if dc == 0:
            cmds.append([value, t0, t1, []])
        elif cmds:
            cmds[-1][3].append((value, t0, t1))
    prev = None
    for i, (c, t0, t1, data) in enumerate(cmds):
        if i < n:
            since = f"+{(t0 - prev) * 1e3:9.3f} ms" if prev is not None else " " * 13
            first = " ".join(f"{d[0]:02X}" for d in data[:8])
            print(f"{t0 * 1e3:10.3f} ms {since}  {c:02X} {len(data):6d} B  {first}")
        prev = t0
    print(f"{len(cmds)} commands:", ", ".join(f"{c:02X} x{k}" for c, k in sorted(count(cmds).items())))

    # the RAMWRs: time on the wire against the bits alone; the longest gap
    # between two bytes (the start of one to the start of the next, less
    # eight SCK periods)
    ramwr = [d for c, t0, t1, d in cmds if c == 0x2C and len(d) > 1]
    if ramwr and period:
        wire = [(d[-1][2] - d[0][1] + period, len(d) * 8 * period) for d in ramwr]
        worst = max(max(b[1] - a[1] - 8 * period for a, b in zip(d, d[1:])) for d in ramwr)
        over = [w / b - 1 for w, b in wire]
        print(f"{len(ramwr)} RAMWR with data: on the wire {min(over) * 100:.2f} to {max(over) * 100:.2f} % over the bits alone; "
              f"the longest gap between two bytes {worst * 1e9:.0f} ns")
        # each RAMWR with a gap of more than a bit between two bytes
        for d in ramwr:
            g = [b[1] - a[1] - 8 * period for a, b in zip(d, d[1:])]
            big = [x for x in g if x > period]
            if big:
                print(f"  RAMWR at {d[0][1] * 1e3:.3f} ms, {len(d)} B: {len(big)} gaps over a bit, "
                      f"{min(big) * 1e9:.0f} to {max(big) * 1e9:.0f} ns, {sum(big) * 1e6:.0f} us in all")


def count(cmds):
    k = {}
    for c in cmds:
        k[c[0]] = k.get(c[0], 0) + 1
    return k


main()
