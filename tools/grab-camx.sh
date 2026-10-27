#!/system/bin/sh
# grab-camx.sh -- collect camera config from an Android phone
# usage: sh /sdcard/grab-camx.sh      (root not required, but su gives more)
# output: /sdcard/dada-camx.txt  (+ .zip when a zip binary exists, else .tar.gz)

O=/sdcard/dada-camx.txt
: > "$O" 2>/dev/null

{
  echo "=== ID ==="
  echo "uid=$(id)"
  echo "device=$(getprop ro.product.device)"
  echo "model=$(getprop ro.product.model)"
  echo "platform=$(getprop ro.board.platform)"
  echo "soc=$(getprop ro.soc.model)"
  echo "=== VENDOR_CAMERA ==="
  ls -lR /vendor/etc/camera 2>&1
  echo "=== ODM_CAMERA ==="
  ls -l /odm/etc/camera 2>&1
  echo "=== CAMX_VENDOR ==="
  cat /vendor/etc/camera/camxoverridesettings.txt 2>&1
  echo "=== CAMX_ODM ==="
  cat /odm/etc/camera/camxoverridesettings.txt 2>&1
  echo "=== PROPS ==="
  getprop 2>&1
} >> "$O"

cd /sdcard 2>/dev/null || exit 1
rm -f dada-camx.zip dada-camx.tar.gz
echo "----------"
ls -l "$O" 2>&1

# find a zip-capable binary: plain zip, vendor zip, busybox zip, termux zip
PACKED=""
for z in zip /system/bin/zip /system/xbin/zip /system/bin/busybox /data/adb/magisk/busybox /data/adb/ksu/bin/busybox /data/data/com.termux/files/usr/bin/zip; do
  case "$z" in
    *busybox)
      [ -x "$z" ] || continue
      if "$z" zip -q dada-camx.zip dada-camx.txt 2>/dev/null; then
        PACKED="OK zip (busybox) -> /sdcard/dada-camx.zip"; break
      fi
      ;;
    *)
      command -v "$z" >/dev/null 2>&1 || continue
      if "$z" -q dada-camx.zip dada-camx.txt 2>/dev/null; then
        PACKED="OK zip -> /sdcard/dada-camx.zip"; break
      fi
      ;;
  esac
done

if [ -z "$PACKED" ]; then
  rm -f dada-camx.zip
  if tar -czf dada-camx.tar.gz dada-camx.txt 2>/dev/null; then
    PACKED="OK tar.gz -> /sdcard/dada-camx.tar.gz (no zip on this ROM)"
  else
    PACKED="OK txt -> /sdcard/dada-camx.txt (no packer)"
  fi
fi

echo "$PACKED"
ls -l /sdcard/dada-camx.* 2>&1
echo "ALL DONE"
