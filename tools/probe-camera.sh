#!/system/bin/sh
# xcam-camera probe v2  (read-only, no device changes)
#
# Collects everything needed for one model in a single run:
#   identity, camera config lists + contents, HAL libs, storage usage,
#   module state, override-file comparison, logcat trace of the file CamX
#   actually loaded, full getprop, dumpsys media.camera.
#
# The logcat section asks you to open the camera while it waits 25s, so the
# screen prompt matters -- everything else goes to the report file.
#
# Output: /sdcard/xcam-probe.txt  and  /sdcard/xcam-probe-<device>-<noMod|withMod>.zip
# The suffix records whether the module was installed, so a before/after pair
# never overwrites itself.
#
# Run as root:
#   su
#   sh /sdcard/probe-camera.sh
#
# Design notes:
#   - pure POSIX sh (Android mksh): no [[ ]], no arrays, no local
#   - every section degrades instead of aborting (NOT_FOUND / PERMISSION_DENIED)
#   - text files larger than 256KB are listed but not dumped
#   - report is capped at 8MB; dumpsys section is skipped past the cap

O=/sdcard/xcam-probe.txt
MAX=8388608
TXTMAX=262144

sec() { echo ""; echo "=== $1 ==="; }
kv()  { echo "$1=$(getprop "$1" 2>/dev/null)"; }

# dump every text file under a directory
dumpdir() {
  _d="$1"
  if [ ! -d "$_d" ]; then
    echo "NOT_FOUND: $_d"
    return
  fi
  find "$_d" -type f 2>/dev/null | sort | while read -r _f; do
    case "$_f" in
      *.json|*.xml|*.txt|*.ini|*.conf|*.cfg|*.prop) ;;
      *) continue ;;
    esac
    _s=$(wc -c < "$_f" 2>/dev/null | tr -d ' ')
    if [ -z "$_s" ]; then
      echo "UNREADABLE: $_f"
      continue
    fi
    if [ "$_s" -gt "$TXTMAX" ]; then
      echo "SKIP_LARGE: $_f ($_s bytes)"
      continue
    fi
    echo ""
    echo "=== FILE: $_f ($_s bytes) ==="
    cat "$_f" 2>&1
    echo ""
  done
}

# directory usage in KB
du1() {
  if [ -d "$1" ]; then
    _k=$(du -sk "$1" 2>/dev/null | awk '{print $1}')
    echo "$1  ${_k} KB"
  else
    echo "NOT_FOUND: $1"
  fi
}

exec 3>&1
: > "$O" 2>/dev/null
if [ ! -f "$O" ]; then
  echo "ERROR: cannot write $O (need root ?)"
  exit 1
fi
exec >> "$O" 2>&1

echo "xcam-camera probe v2"
echo "generated: $(date)"
echo "uid: $(id 2>/dev/null)"

# ---------------------------------------------------------------- 1 identity
sec ID
kv ro.product.device
kv ro.product.model
kv ro.product.marketname
kv ro.board.platform
kv ro.soc.model
kv ro.hardware
kv ro.build.version.release
kv ro.build.version.sdk
kv ro.miui.ui.version.name
kv ro.mi.os.version.name
kv ro.build.fingerprint
kv ro.boot.slot_suffix
kv ro.boot.flash.locked
kv ro.boot.bootreason
kv ro.leica.camera

# ------------------------------------------------------------ 2 config lists
sec LIST_VENDOR_CAMERA
ls -lR /vendor/etc/camera 2>&1

sec LIST_ODM_CAMERA
ls -lR /odm/etc/camera 2>&1

sec LIST_DATA_VENDOR_CAMERA
ls -la /data/vendor/camera 2>&1

# --------------------------------------------------------- 3 config contents
sec CONTENT_VENDOR_CAMERA
dumpdir /vendor/etc/camera

sec CONTENT_ODM_CAMERA
dumpdir /odm/etc/camera

# --------------------------------------------------------------- 4 HAL libs
sec LIBS_VENDOR_CAMERA
ls -l /vendor/lib64/camera 2>&1

sec LIBS_ODM_CAMERA
ls -l /odm/lib64/camera 2>&1

sec LIBS_VENDOR_CAMERA_HAL
find /vendor/lib64 -maxdepth 1 -name 'com.qti.*' 2>/dev/null | sort
find /vendor/lib64 -maxdepth 1 -name 'camera.*' 2>/dev/null | sort

# ------------------------------------------------------------ 5 usage baselines
sec USAGE
du1 /data/vendor/camera
du1 /data/vendor/camera/dump
du1 /data/vendor/camera/log
du1 /sdcard/DCIM/Camera

sec USAGE_CHILDREN
if [ -d /data/vendor/camera ]; then
  for _d in /data/vendor/camera/*; do
    [ -d "$_d" ] || continue
    du1 "$_d"
  done
fi

# ----------------------------------------------------------- 6 module state
sec MODULE
if [ -d /data/adb/modules/xcam_no_slack ]; then
  echo "INSTALLED"
  ls -la /data/adb/modules/xcam_no_slack 2>&1
  echo "--- module.prop ---"
  cat /data/adb/modules/xcam_no_slack/module.prop 2>&1
  echo "--- xcamctl status ---"
  if command -v xcamctl >/dev/null 2>&1; then
    xcamctl status 2>&1
  else
    echo "xcamctl: NOT_IN_PATH"
  fi
else
  echo "NOT_INSTALLED"
fi

# ------------------------------------------------- 6.5 two override files
sec CAMX_OVERRIDE_COMPARE
_V=/vendor/etc/camera/camxoverridesettings.txt
_M=/odm/etc/camera/camxoverridesettings.txt
if [ -f "$_V" ] && [ -f "$_M" ]; then
  echo "BOTH_PRESENT"
  echo "vendor: $(wc -c < "$_V" | tr -d ' ') bytes   odm: $(wc -c < "$_M" | tr -d ' ') bytes"
  echo "--- diff odm(factory) vs vendor(what module wrote) ---"
  diff "$_M" "$_V" 2>&1
elif [ -f "$_V" ]; then
  echo "ONLY_VENDOR (module wrote vendor, factory odm copy absent)"
elif [ -f "$_M" ]; then
  echo "ONLY_ODM (factory only, module did NOT write vendor)"
else
  echo "NEITHER"
fi

# ------------------------------------ 6.6 which override CamX actually reads
# CamX prints the settings file it loaded when the camera starts up. The ring
# buffer has to be cleared right before, otherwise the lines from boot are gone.
sec CAMX_LOAD_TRACE
echo "Waits 25s while the camera starts, then greps logcat for the loaded file."
echo ""
echo ">>> NOW OPEN THE CAMERA APP AND TAKE ONE PHOTO (25s) <<<" >&3
logcat -c 2>/dev/null
sleep 25
echo ">>> resuming collection <<<" >&3
_L=/data/local/tmp/xcam-probe-log.txt
logcat -d -v brief > "$_L" 2>/dev/null
if [ -s "$_L" ]; then
  echo "logcat lines: $(wc -l < "$_L" | tr -d ' ')"
  echo "--- override / settings-file hits ---"
  grep -i -E 'camxoverride|override.?setting|/etc/camera/.*\.(txt|xml|json)|LoadOverride|OverrideXml' "$_L" 2>/dev/null | head -n 400
  echo "--- camx config / tuning hits ---"
  grep -i -E 'camx.*(config|override|setting|tuning)' "$_L" 2>/dev/null | head -n 200
  rm -f "$_L"
else
  echo "LOGCAT_EMPTY_OR_UNREADABLE"
fi

# ------------------------------------------------------------ 7 props (full)
sec PROPS
getprop 2>&1

# ------------------------------------------------------- 8 dumpsys (largest)
sec DUMPSYS_MEDIA_CAMERA
_now=$(wc -c < "$O" 2>/dev/null | tr -d ' ')
if [ -n "$_now" ] && [ "$_now" -lt "$MAX" ]; then
  dumpsys media.camera 2>&1 | head -n 200000
else
  echo "SKIPPED: report already at $_now bytes (cap $MAX)"
fi

sec END
echo "report bytes: $(wc -c < "$O" 2>/dev/null | tr -d ' ')"

# ------------------------------------------------------------------ packaging
exec 1>&3 2>&1

D=$(getprop ro.product.device 2>/dev/null)
[ -z "$D" ] && D=unknown
if [ -d /data/adb/modules/xcam_no_slack ]; then ST=withMod; else ST=noMod; fi
Z="/sdcard/xcam-probe-$D-$ST.zip"

ZIPBIN=""
if command -v zip >/dev/null 2>&1; then
  ZIPBIN=zip
else
  for _bb in /data/adb/magisk/busybox /data/adb/ksu/bin/busybox \
             /data/adb/ap/bin/busybox /system/xbin/busybox /system/bin/busybox; do
    if [ -x "$_bb" ] && "$_bb" zip --help >/dev/null 2>&1; then
      ZIPBIN="$_bb zip"
      break
    fi
  done
fi

cd /sdcard 2>/dev/null
rm -f "$Z"
if [ -n "$ZIPBIN" ]; then
  $ZIPBIN "$Z" xcam-probe.txt >/dev/null 2>&1
fi

if [ -f "$Z" ]; then
  echo "ZIP: $Z ($(wc -c < "$Z" | tr -d ' ') bytes)"
else
  T="/sdcard/xcam-probe-$D-$ST.tar.gz"
  rm -f "$T"
  tar -czf "$T" xcam-probe.txt 2>/dev/null
  if [ -f "$T" ]; then
    echo "ZIP tool missing, fallback: $T ($(wc -c < "$T" | tr -d ' ') bytes)"
  else
    echo "PACK FAILED. Send /sdcard/xcam-probe.txt directly."
  fi
fi

echo "report: $O ($(wc -c < "$O" | tr -d ' ') bytes)"
echo "ALL DONE"
