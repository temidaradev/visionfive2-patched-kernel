#!/bin/sh
# Build an overclocked JH7110 device tree from a known-good one. Runs on the board.
#
#   ./make-oc-dtb.sh IN.dtb OUT.dtb MHZ TOP_MICROVOLT
#   ./make-oc-dtb.sh /boot/mainline-...dtb oc-1625-1100.dtb 1625 1100000
#
# MHZ must be 1625 or 1750: the only PLL0 rates added by
# mainline/patches/03-jh7110-pll0-overclock-presets.mbox, and both still divide to exactly
# 125 MHz for USB and Ethernet. On an UNPATCHED kernel the PLL stays at 1500 MHz.
#
# What it changes:
#   * syscrg assigned-clock-rates: PLL0 1500 MHz -> MHZ, and pins usb_125m back to
#     125 MHz (13x or 14x divider) so USB still works, and the same for both
#     GMAC TX clocks.
#   * CPU OPP table: replaced with PLL0/1, /2, /3, /4. Only the top step gets
#     TOP_MICROVOLT; /2 gets 900 mV, the rest 800 mV (like stock).
set -eu

[ $# -eq 4 ] || { sed -n '2,16p' "$0"; exit 2; }
IN=$1 OUT=$2 MHZ=$3 UV=$4

case $MHZ in
  1625) P=1625000000; F2=812500000; F3=541666667; F4=406250000 ;;
  1750) P=1750000000; F2=875000000; F3=583333334; F4=437500000 ;;
  *) echo "MHZ must be 1625 or 1750" >&2; exit 1 ;;
esac
# /3 steps are rounded UP by 1 Hz on purpose: the clock divider uses
# DIV_ROUND_UP(parent, rate), so 541666666 would pick /4 instead of /3.

[ "$UV" -ge 1000000 ] || { echo "TOP_MICROVOLT below 1.0 V makes no sense here" >&2; exit 1; }
if [ "$UV" -gt 1200000 ] && [ "${FORCE:-0}" != 1 ]; then
  echo "Refusing > 1.20 V without FORCE=1 (stock is 1.04 V; rail max is 1.54 V)." >&2
  exit 1
fi

CRG=/soc/clock-controller@13020000
OPP=/opp-table-0
SYSCLK_USB_125M=95
SYSCLK_GMAC1_GTXCLK=100
SYSCLK_GMAC0_GTXCLK=108

cp "$IN" "$OUT"

# --- PLL0 rate; pin usb_125m and gmac gtxclk to 125 MHz (gtxclk would be 203) ---
crg_ph=$(fdtget -t u "$OUT" $CRG phandle)
clocks=$(fdtget -t u "$OUT" $CRG assigned-clocks)
rates=$(fdtget -t u "$OUT" $CRG assigned-clock-rates)

set -- $rates
[ $# -eq 6 ] && [ "$6" = 1500000000 ] || {
  echo "Unexpected syscrg assigned-clock-rates ($rates); is this a stock VF2 mainline DTB?" >&2
  exit 1; }
new_rates="$1 $2 $3 $4 $5 $P 125000000 125000000 125000000"
fdtput -t u "$OUT" $CRG assigned-clocks $clocks "$crg_ph" $SYSCLK_USB_125M "$crg_ph" $SYSCLK_GMAC1_GTXCLK "$crg_ph" $SYSCLK_GMAC0_GTXCLK
fdtput -t u "$OUT" $CRG assigned-clock-rates $new_rates

# --- OPP table -----------------------------------------------------------------
for n in $(fdtget -l "$OUT" $OPP); do fdtput -r "$OUT" "$OPP/$n"; done
add_opp() {  # hz microvolt
  fdtput -c "$OUT" "$OPP/opp-$1"
  fdtput -t u "$OUT" "$OPP/opp-$1" opp-hz 0 "$1"
  fdtput -t u "$OUT" "$OPP/opp-$1" opp-microvolt "$2"
}
add_opp $F4 800000
add_opp $F3 800000
add_opp $F2 900000
add_opp $P "$UV"

echo "Wrote $OUT: PLL0 ${MHZ} MHz, top OPP ${UV} uV"
echo "  assigned-clock-rates: $(fdtget -t u "$OUT" $CRG assigned-clock-rates)"
for n in $(fdtget -l "$OUT" $OPP); do
  echo "  $n: $(fdtget -t u "$OUT" $OPP/$n opp-microvolt) uV"
done
