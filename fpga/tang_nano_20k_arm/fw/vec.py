#!/usr/bin/env python3
# SPDX-License-Identifier: BSD-2-Clause
# Copyright (c) 2026 Koen De Vleeschauwer
"""Requests of test vectors on the board: clut_dma reads them from fbmem,
the display's SPI captured with sigrok/ and compared with expected.txt.

    python3 vec.py pack [--rv] OUT SRC...    the requests of SRC in groups for
                                             the fbmem of the Cortex-M1, or --rv
                                             of the GoRV32 with fbmem
    python3 vec.py screen [--rv] OUT SRC FMT a whole screen: the first 240 x 8
                                             request of format FMT in SRC, 30 times
    python3 vec.py sim OUT                   each group through ../../../build/sim
    python3 vec.py run [--rv] OUT            each group on the board: the
                                             Cortex-M1, or --rv the GoRV32 with fbmem

SRC: a directory in the format of tb/tb_clut_dma.v, written by tb/ref.c or
by minimal-ui's examples/rtl_requests.rs: mem.hex (64 KiB), tests.txt (a
request a line: format, tile columns, first tile, w, h, bitmap, map, clut,
hex) and expected.txt (the bytes of each request). The format column: bits
1:0 FORMAT, 2 VERT, 3 NO_MAP, 5:4 DEPTH.

pack: a SRC is 64 KiB, fbmem 16 KiB (Cortex-M1) or 32 KiB (--rv). The data
of a group below the table of vec.c, the table at the fbmem offset of the
target (TARGETS: table, vec_max; vec.c: VEC_OFS, VEC_MAX, set per build in
its Makefile). Each request gets its own copy of the bitmap, map and CLUT
words it reads, at a new address with the same low bits (the bitmap and map
8 bytes, the CLUT 512); the rest of the data 0xA5. A request that does not
fit alone is skipped and listed. A group: what fits below the table, at
most vec_max requests and about 30 ms on the wire at 27 MHz. Each group a
directory gNNNN in OUT, in the same format, and src.txt: the SRC and line
of each request; OUT/target: the target packed for, which run checks.

run: the bitstream in the fpga (make load in ..; --rv: in
../../tang_nano_20k_riscv_fbmem), the probe on SWD (--rv: JTAG) and the
DSLogic on the display (sigrok/README.md). openocd loads vec.elf (make
vec.elf; --rv: make vec.elf in ../../tang_nano_20k_riscv_fbmem/fw) and each
group into fbmem, both verified. For each group a capture
(sigrok/capture.sh), armed before the requests start; its RAMWRs compared
with expected.txt, byte for byte, and listed with sigrok/check.py. Written
to each group directory: cap.sr, check.txt, board.txt (cycles and STATUS of
each request, from vec.c). A summary on stdout and in OUT/run.txt.
"""
import os
import re
import socket
import subprocess
import sys
import time

VEC_READY = 0x56454331
WIRE_MAX = 0.030         # seconds on the wire a group, at 27 MHz
here = os.path.dirname(os.path.realpath(__file__))
repo = os.path.realpath(os.path.join(here, "../../.."))
OPENOCD = os.environ.get("OPENOCD", "/opt/xpack-openocd-0.12.0-4/bin/openocd")
rvdir = os.path.join(here, "../../tang_nano_20k_riscv_fbmem")

# the boards: fbmem as the cpu and clut_dma see it, openocd, the firmware, SCK;
# stop: memory only while the core is halted (the GoRV32: no system bus access);
# table: the fbmem offset of the table of vec.c, the data below it; vec_max:
# the requests in the table, 16 + 48 * vec_max bytes. As VEC_OFS and VEC_MAX
# of vec.c in each build: the Cortex-M1 its defaults, its stack in DTCM, the
# table at the top of the 16 KiB; the GoRV32 its fw/Makefile, the table below
# the stack at the top of the 32 KiB
TARGETS = {
    "m1": dict(fbmem=0x80000000, cfg=os.path.join(here, "../m1.cfg"), elf=os.path.join(here, "vec.elf"),
               sck=27e6, halt="reset halt", go="reset run", stop=False, table=0x3C10, vec_max=20),
    "rv": dict(fbmem=0xE8000000, cfg=os.path.join(rvdir, "rv.cfg"), elf=os.path.join(rvdir, "fw/vec.elf"),
               sck=12e6, halt="halt", go="resume 0x40000000", stop=True, table=0x7000, vec_max=32),
}


def target(name):
    global T, TNAME, DATA, TABLE, VEC_MAX
    T, TNAME = TARGETS[name], name
    DATA = TABLE = T["table"]
    VEC_MAX = T["vec_max"]


target("m1")


# ---------------------------------------------------------------- vectors

def read_src(d):
    mem = bytearray()
    for line in open(os.path.join(d, "mem.hex")):
        line = line.strip()
        if line:
            mem += int(line, 16).to_bytes(4, "little")
    tests = [[int(x, 16) for x in line.split()] for line in open(os.path.join(d, "tests.txt")) if line.strip()]
    exp, cur = [], None
    for line in open(os.path.join(d, "expected.txt")):
        if line.startswith("#"):
            cur = [line.split()[1:], []]
            exp.append(cur)
        elif line.strip():
            cur[1].append(line.strip())
    assert len(exp) == len(tests), d
    return mem, tests, exp


def depth(fmt):
    return 0 if fmt & 4 else (fmt >> 4) & 3


def stride(fmt, tc):
    return 8 * tc if fmt & 4 else tc << ((fmt >> 4) & 3)


def ranges(t):
    """the bitmap, map and CLUT bytes a request reads: (lo, hi) each, the
    CLUT as (base, size), the map None without one"""
    fmt, tc, first, w, h, fb, mp, clut = t
    d = depth(fmt)
    tiles = (w + 7) // 8
    if fmt & 4:
        rows, rb, lo = (h + 7) // 8, 8 * tiles, fb & ~7
    else:
        rows, rb, lo = h, tiles << d, fb & ~3
    hi = (fb + (rows - 1) * stride(fmt, tc) + rb + 3) & ~3
    m = None
    if not (fmt & 8) and d < 2:
        last = first + ((h + 7) // 8 - 1) * tc + tiles - 1
        m = ((mp + first // 2) & ~3, (mp + last // 2 + 4) & ~3)
    c = (clut & ~63, [64, 128, 64, 512][d])
    return (lo, hi), m, c


def wire_time(t, sck=27e6):
    fmt, w, h = t[0], t[3], t[4]
    nbytes = [2 * w * h, (3 * w * h + 1) // 2, 3 * w * h][fmt & 3]
    return (nbytes + 11) * 8 / sck + 30e-6


class Group:
    def __init__(self):
        self.mem = bytearray([0xA5]) * DATA
        self.cur = 0
        self.tests, self.exp, self.src = [], [], []
        self.wire = 0
        self.cluts = {}

    def alloc(self, n, align, low):
        a = ((self.cur + align - 1) & ~(align - 1)) + low
        if a + n > DATA:
            return None
        self.cur = a + n
        return a

    def add(self, mem, t, e, src):
        if len(self.tests) >= VEC_MAX or self.wire + wire_time(t) > WIRE_MAX and self.tests:
            return False
        save = self.cur
        (lo, hi), m, (cb, cs) = ranges(t)
        fmt, tc, first, w, h, fb, mp, clut = t
        # a CLUT slot of 512 bytes for each CLUT of the group
        key = cb & ~511
        nc = self.cluts.get(key)
        if nc is None:
            nc = self.alloc(512, 512, 0)
        nl = self.alloc(hi - lo, 8, lo & 7) if nc is not None else None
        nm = self.alloc(m[1] - m[0], 8, m[0] & 7) if m and nl is not None else None
        if nc is None or nl is None or (m and nm is None):
            self.cur = save
            return False
        self.cluts[key] = nc
        # the clut: the engine reads (CLUT & ~63) | offset
        ncl = nc + (cb & 511)
        for off in range(cs):
            self.mem[ncl | off] = mem[cb | off]
        self.mem[nl:nl + hi - lo] = mem[lo:hi]
        nfb = fb + nl - lo
        nmp = mp
        if m:
            self.mem[nm:nm + m[1] - m[0]] = mem[m[0]:m[1]]
            nmp = mp + nm - m[0]
        self.tests.append([fmt, tc, first, w, h, nfb, nmp, ncl | (clut & 63)])
        self.exp.append(e)
        self.src.append(src)
        self.wire += wire_time(t)
        return True

    def write(self, d):
        os.makedirs(d, exist_ok=True)
        img = self.mem + bytes(65536 - DATA)
        with open(os.path.join(d, "mem.hex"), "w") as f:
            for i in range(0, len(img), 4):
                f.write("%08x\n" % int.from_bytes(img[i:i + 4], "little"))
        with open(os.path.join(d, "tests.txt"), "w") as f:
            for t in self.tests:
                f.write(" ".join("%x" % x for x in t) + "\n")
        with open(os.path.join(d, "expected.txt"), "w") as f:
            for i, (hdr, data) in enumerate(self.exp):
                f.write("# %d %s\n" % (i, " ".join(hdr[1:])))
                for b in data:
                    f.write(b + "\n")
        with open(os.path.join(d, "src.txt"), "w") as f:
            for s in self.src:
                f.write("%s %d\n" % s)


def mark(out):
    """OUT/target: the target the groups were packed for"""
    f = os.path.join(out, "target")
    if os.path.exists(f) and open(f).read().strip() != TNAME:
        sys.exit("pack: %s was packed for %s" % (out, open(f).read().strip()))
    open(f, "w").write(TNAME + "\n")


def pack(out, srcs):
    os.makedirs(out, exist_ok=True)
    mark(out)
    n = len([x for x in os.listdir(out) if x.startswith("g")])
    total = 0
    for s in srcs:
        mem, tests, exp = read_src(s)
        g = Group()
        for i, (t, e) in enumerate(zip(tests, exp)):
            if not g.add(mem, t, e, (os.path.realpath(s), i)):
                g.write(os.path.join(out, "g%04d" % n))
                n += 1
                g = Group()
                if not g.add(mem, t, e, (os.path.realpath(s), i)):
                    print("pack: too large for fbmem, skipped: %s line %d" % (s, i))
                    continue
            total += 1
        if g.tests:
            g.write(os.path.join(out, "g%04d" % n))
            n += 1
    print("pack: %d requests in %d groups" % (total, n))


def screen(out, src, fmt):
    mem, tests, exp = read_src(src)
    i = next(i for i, t in enumerate(tests) if t[0] == fmt and t[3] == 240 and t[4] == 8)
    g = Group()
    g.add(mem, tests[i], exp[i], (os.path.realpath(src), i))
    for _ in range(29):
        g.tests.append(g.tests[0])
        g.exp.append(g.exp[0])
        g.src.append(g.src[0])
    g.write(out)
    mark(out)
    print("screen: %s line %d, 30 times, in %s" % (src, i, out))


def groups(out):
    return sorted(os.path.join(out, x) for x in os.listdir(out)
                  if x.startswith("g") and os.path.isfile(os.path.join(out, x, "tests.txt")))


def sim(out):
    bad = 0
    gs = groups(out) if not os.path.isfile(os.path.join(out, "tests.txt")) else [out]
    for d in gs:
        r = subprocess.run(["vvp", "-n", os.path.join(repo, "build/sim")], cwd=d, capture_output=True, text=True)
        ok = " 0 errors" in r.stdout and open(os.path.join(d, "out.txt")).read() == open(os.path.join(d, "expected.txt")).read()
        if not ok:
            bad += 1
            print("sim: %s differs" % d)
    print("sim: %d groups, %d differ" % (len(gs), bad))
    return bad


# ---------------------------------------------------------------- board

class Openocd:
    """openocd as a server, its Tcl port"""

    def __init__(self):
        self.p = subprocess.Popen([OPENOCD, "-f", T["cfg"], "-c", "init"],
                                  stdout=subprocess.DEVNULL, stderr=open("/tmp/vec-openocd.log", "w"))
        for _ in range(50):
            try:
                self.s = socket.create_connection(("localhost", 6666))
                break
            except OSError:
                time.sleep(0.2)
        else:
            raise RuntimeError("openocd: no Tcl port")

    def cmd(self, c):
        self.s.sendall(c.encode() + b"\x1a")
        r = b""
        while not r.endswith(b"\x1a"):
            r += self.s.recv(65536)
        return r[:-1].decode()

    def stopped(self, c):
        if not T["stop"]:
            return self.cmd(c)
        self.cmd("halt")
        r = self.cmd(c)
        self.cmd("resume")
        return r

    def read(self, a, n):
        return [int(x, 0) for x in self.stopped("read_memory 0x%x 32 %d" % (a, n)).split()]

    def write(self, a, words):
        self.stopped("write_memory 0x%x 32 {%s}" % (a, " ".join("0x%x" % w for w in words)))

    def load(self, path, addr=None):
        """load and verify, a binary at addr or an elf; a byte wrong written again"""
        a = "" if addr is None else " 0x%x bin" % addr
        if T["stop"] and addr is not None:
            self.cmd("halt")
            try:
                return self.load1(path, a)
            finally:
                self.cmd("resume")
        return self.load1(path, a)

    def load1(self, path, a):
        for _ in range(4):
            self.cmd("load_image %s%s" % (path, a))
            r = self.cmd("verify_image %s%s" % (path, a))
            if "verified" in r and "diff" not in r.lower():
                return
            for m in re.finditer(r"diff \d+ address 0x([0-9a-f]+)\. Was 0x[0-9a-f]+ instead of 0x([0-9a-f]+)", r):
                self.cmd("mwb 0x%s 0x%s" % m.groups())
            r = self.cmd("verify_image %s%s" % (path, a))
            if "verified" in r and "diff" not in r.lower():
                return
        raise RuntimeError("verify failed: %s %s" % (path, r[-300:]))

    def close(self):
        try:
            self.cmd("shutdown")
        except OSError:
            pass
        self.p.wait(timeout=10)


def ctrl(fmt):
    return (fmt & 3) << 1 | ((fmt >> 2) & 15) << 4


COLMOD = [0x05, 0x03, 0x06]


def ramwrs(sr):
    """the data of each RAMWR in a capture, by sigrok/decode.sh"""
    r = subprocess.run(["sh", os.path.join(repo, "sigrok/decode.sh"), sr], capture_output=True, text=True)
    out = []
    for line in r.stdout.splitlines():
        m = re.match(r"st7789-1: RAMWR\(2C\):?\s*(.*)", line)
        if m:
            out.append(m.group(1).split())
    return out


def run_group(oc, d, rate="100MHz"):
    FBMEM = T["fbmem"]
    _, tests, exp = read_src(d)
    data = open(os.path.join(d, "mem.hex")).read().split()[:DATA // 4]
    tab = [0, len(tests), 0, VEC_READY]
    for t in tests:
        fmt, tc, first, w, h, fb, mp, clut = t
        tab += [ctrl(fmt), FBMEM + fb, FBMEM + mp + first // 2, FBMEM + clut, stride(fmt, tc), first & 1,
                h << 16 | w, COLMOD[fmt & 3], 0, 0xFFFFFFFF, 0, 0]
    img = b"".join(int(x, 16).to_bytes(4, "little") for x in data)
    img += b"".join(x.to_bytes(4, "little") for x in tab)
    binf = os.path.join(d, "fbmem.bin")
    open(binf, "wb").write(img)
    oc.load(binf, FBMEM)
    wire = sum(wire_time(t, T["sck"]) for t in tests)
    samples = int((wire + 0.01) * 1e8)
    sr = os.path.join(d, "cap.sr")
    if os.path.exists(sr):
        os.remove(sr)
    for attempt in range(3):
        cap = subprocess.Popen(["sh", os.path.join(repo, "sigrok/capture.sh"), sr, rate, str(samples), "CS=f"],
                               stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, text=True)
        time.sleep(4 + 2 * attempt)
        oc.write(FBMEM + TABLE, [1])
        t0 = time.time()
        time.sleep(1.2 * wire + 0.1)     # the core not halted while the requests run
        while oc.read(FBMEM + TABLE, 1)[0] != 0:
            if time.time() - t0 > 10:
                raise RuntimeError("%s: the firmware does not finish" % d)
            time.sleep(0.05)
        try:
            cap.wait(timeout=20)
        except subprocess.TimeoutExpired:
            cap.kill()
            cap.wait()
        if cap.returncode == 0 and os.path.exists(sr):
            got = ramwrs(sr)
            if len(got) == len(tests):
                break
        print("  %s: capture attempt %d incomplete, again" % (os.path.basename(d), attempt + 1))
    else:
        raise RuntimeError("%s: no complete capture" % d)
    res = oc.read(FBMEM + TABLE + 16, 12 * len(tests))
    bad = []
    with open(os.path.join(d, "board.txt"), "w") as f:
        for i, (t, (hdr, e)) in enumerate(zip(tests, exp)):
            cyc, st = res[12 * i + 8], res[12 * i + 9]
            same = [x.lower() for x in got[i]] == [x.lower() for x in e]
            f.write("%d fmt %02x %dx%d bytes %d cycles %d status %x %s\n"
                    % (i, t[0], t[3], t[4], len(e), cyc, st, "same" if same else "DIFFERS"))
            if not same or st != 2:
                bad.append(i)
    c = subprocess.run(["python3", os.path.join(repo, "sigrok/check.py"), sr, "200"], capture_output=True, text=True)
    open(os.path.join(d, "check.txt"), "w").write(c.stdout + c.stderr)
    return len(tests), bad


def run(out, only=None):
    FBMEM = T["fbmem"]
    f = os.path.join(out, "target")
    packed = open(f).read().strip() if os.path.exists(f) else "m1"
    if packed != TNAME:
        sys.exit("run: %s was packed for %s, not %s" % (out, packed, TNAME))
    gs = groups(out) if not os.path.isfile(os.path.join(out, "tests.txt")) else [out]
    if only:
        gs = [g for g in gs if os.path.basename(g) in only]
    oc = Openocd()
    log = open(os.path.join(out, "run.txt"), "a")
    try:
        oc.write(FBMEM + TABLE, [0, 0, 0, 0])
        oc.cmd(T["halt"])
        oc.load(T["elf"])
        oc.cmd(T["go"])
        t0 = time.time()
        while oc.read(FBMEM + TABLE + 12, 1)[0] != VEC_READY:
            if time.time() - t0 > 5:
                raise RuntimeError("vec.elf: not ready, no table at fbmem 0x%x" % TABLE)
            time.sleep(0.1)
        n = oc.read(FBMEM + TABLE + 4, 1)[0]
        if n != VEC_MAX:
            raise RuntimeError("vec.elf: VEC_MAX %d, vec.py %d" % (n, VEC_MAX))
        total = nbad = 0
        for d in gs:
            n, bad = run_group(oc, d)
            total += n
            nbad += len(bad)
            msg = "%s: %d requests, %s" % (os.path.basename(d), n, "all the same" if not bad else "differ: %s" % bad)
            print(msg)
            log.write(msg + "\n")
            log.flush()
        msg = "run: %d groups, %d requests, %d differ or not DONE" % (len(gs), total, nbad)
        print(msg)
        log.write(msg + "\n")
    finally:
        oc.close()


if __name__ == "__main__":
    a = sys.argv[1:]
    if not a:
        sys.exit(__doc__)
    if len(a) > 1 and a[1] == "--rv":
        target("rv")
        a = a[:1] + a[2:]
    if a[0] == "pack":
        pack(a[1], a[2:])
    elif a[0] == "screen":
        screen(a[1], a[2], int(a[3], 0))
    elif a[0] == "sim":
        sys.exit(1 if sim(a[1]) else 0)
    elif a[0] == "run":
        run(a[1], a[2:])
    else:
        sys.exit(__doc__)
