#!/bin/sh
# Arm a ONE-SHOT trial boot of an overclock kernel + DTB. Runs on the board.
#
#   sudo ./trial-boot.sh Image.gz oc-1625-1100.dtb
#   sudo reboot
#
# Uses the existing /boot.scr one-shot path: /boot-once is cleared by U-Boot
# BEFORE it boots the trial, so if the trial hangs or panics, the next reset boots
# the normal default (default.env, stock 7.4 kernel). panic=10 and
# systemd.watchdog_sec=60 cause that reset on their own once systemd is up.
# A hang during early boot (before systemd) needs a manual power-cycle, and that
# also ends up on the safe default.
set -eu
[ "$(id -u)" = 0 ] || { echo "run with sudo" >&2; exit 1; }
[ $# -eq 2 ] || { sed -n '2,13p' "$0"; exit 2; }
IMG=$1 DTB=$2

[ "$(head -c 2 "$IMG" | od -An -tx1 | tr -d ' ')" = 1f8b ] || {
  echo "$IMG is not gzip; copy arch/riscv/boot/Image.gz, not Image" >&2; exit 1; }
fdtget "$DTB" / compatible >/dev/null || { echo "$DTB is not a DTB" >&2; exit 1; }

need=$(( ($(stat -c %s "$IMG") + $(stat -c %s "$DTB")) / 1024 + 1024 ))
have=$(df -k --output=avail /boot | tail -1)
[ "$have" -gt "$need" ] || { echo "/boot too full: need ${need}K, have ${have}K" >&2; exit 1; }

cp "$IMG" /boot/vmlinuz-oc
cp "$DTB" /boot/oc.dtb

[ -e /boot/once.env.pre-oc ] || cp /boot/once.env /boot/once.env.pre-oc
args=$(grep '^once_bootargs=' /boot/default.env | sed 's/vf2\.default=1/vf2.trial=1/; s/^once_bootargs=//')
printf 'once_kernel=/vmlinuz-oc\nonce_fdt=/oc.dtb\nonce_bootargs=%s\n' "$args" > /boot/once.env
cp /boot/boot-tries.1 /boot/boot-once   # single byte "1" = armed
sync

echo "Armed one-shot trial:"
cat /boot/once.env
echo "Now: sudo reboot   (the trial runs once; the following reboot returns to stock)"
