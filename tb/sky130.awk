# area and gate equivalents of a yosys "stat -liberty" report in SKY130 HD
# cells, without and with scan, for make sky130.
#   awk -v n=NAME -f tb/sky130.awk LIBERTY STAT [STAT ...]
# Several reports are added (the engine and its bus adapters).
# Gate equivalents: area / area of nand2_1.
# Scan: each flip-flop sky130_fd_sc_hd__dfXXX counted at the area of its
# scan flip-flop sky130_fd_sc_hd__sdfXXX (cell swap, area only; no chain
# wiring, no test control, no test pins).
FNR == 1 { file++ }
file == 1 && /^ *cell *\(/ { c = $0; gsub(/.*\( *"?|"? *\).*/, "", c); next }
file == 1 && /^ *area *:/ && c != "" { a = $3; sub(/;/, "", a); area[c] = a; c = ""; next }
file > 1 && $3 ~ /^sky130_fd_sc_hd__/ {
	if (!($3 in area)) { print n ": no area for " $3 > "/dev/stderr"; exit 1 }
	base += $1 * area[$3]
	s = $3; sub(/__df/, "__sdf", s)
	if (s != $3) {
		if (!(s in area)) { print n ": no scan flip-flop for " $3 > "/dev/stderr"; exit 1 }
		ff += $1; scan += $1 * (area[s] - area[$3])
	}
}
END {
	g = area["sky130_fd_sc_hd__nand2_1"]
	printf "%s: %d flip-flops, %.0f um2, %.0f GE; with scan %.0f um2, %.0f GE\n", n, ff, base, base / g, base + scan, (base + scan) / g
}
