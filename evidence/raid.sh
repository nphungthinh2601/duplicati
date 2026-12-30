#!/bin/bash
# A FAT32 partition that becomes a member of a Linux RAID, backed up as a disk image and restored
set -euo pipefail
CLI=$1
apt-get install -y -q mdadm dosfstools "linux-modules-extra-$(uname -r)" > /dev/null 2>&1 || apt-get install -y -q mdadm dosfstools > /dev/null
modprobe raid1; mdadm --version
# Otherwise udev can start the array of the partition again on its own
udevadm control --stop-exec-queue
N=70
W=$(mktemp -d); cd "$W"
for META in 0.90 1.0 1.2; do
  echo; echo "=== metadata $META"
  N=$((N + 1)); MD=/dev/md$N
  rm -rf disk.img out.img db* target; truncate -s 200M disk.img
  echo 'start=2048, type=c' | sfdisk -q disk.img
  LOOP=$(losetup -Pf --show disk.img)
  mkfs.vfat -F 32 "${LOOP}p1" > /dev/null
  yes | mdadm --create $MD --run --level=1 --raid-devices=2 --metadata=$META "${LOOP}p1" missing 2>&1 | sed 's/^/  /' || true
  # Data in the space that was free in the FAT
  dd if=/dev/urandom of=$MD bs=1M seek=100 count=50 conv=fsync status=none
  mdadm --stop $MD 2>&1 | sed 's/^/  /'; sync; blockdev --flushbufs "$LOOP"
  SIZE=$(blockdev --getsize64 "${LOOP}p1")
  case $META in 0.90) POS=$((SIZE / 65536 * 65536 - 65536));; 1.0) POS=$(((SIZE - 8192) / 4096 * 4096));; 1.2) POS=4096;; esac
  echo "partition of $SIZE bytes, first sector:"; xxd -l 96 "${LOOP}p1"
  echo "at $POS:"; xxd -s $POS -l 16 "${LOOP}p1"
  mdadm --examine "${LOOP}p1" | grep -E 'Magic|Version|Raid Level' || true
  dotnet "$CLI" backup "file://$W/target" "@/disk|diskimage://$LOOP" --dbpath="$W/db.sqlite" --no-encryption --diskimage-filesystem-parsed=true > backup.log 2>&1 || echo "backup exit $?"
  grep -E '^\s*(Warning|Error|\[Warning|\[Error|=>)|Warnings|Size of' backup.log | cut -c1-250 | head -6 || true
  echo "paths:"; dotnet "$CLI" find "file://$W/target" '*' --dbpath="$W/db.sqlite" --no-encryption 2>/dev/null | grep -iE 'part_|fs_' | sed -E 's/ \(.*//' | awk -F/ '{print $1"/"$2"/"$3"/"$4"/"$5}' | sort | uniq -c | head -5
  dotnet "$CLI" restore "file://$W/target" --dbpath="$W/db.sqlite" --no-encryption "--restore-path=@diskimage-file://$W/out.img" --overwrite=true > restore.log 2>&1 || { echo "restore exit $?"; tail -5 restore.log; }
  echo "bytes of the partition that differ after the restore: $(cmp -l -i 1048576:1048576 -n "$SIZE" disk.img out.img 2>/dev/null | wc -l)"
  losetup -d "$LOOP"
done
