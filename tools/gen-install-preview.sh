#!/bin/sh
# =============================================================================
# gen-install-preview.sh —— 在 PC 上跑 customize.sh，生成"刷入输出预览"文档
#
# 为什么需要：docs/INSTALL-OUTPUT-PREVIEW.txt 是手工维护的，容易和真实输出
#   脱节（实测已脱节：还在显示旧格式）。改为从真实脚本生成，保证一致。
#
# 做法：造一个最小 Android 环境（假 getprop、假 dumpsys、假模块目录），
#   喂给真实的 customize.sh，把它打印的每一行抓下来，拼成预览文档。
#
# 用法：tools/gen-install-preview.sh > docs/INSTALL-OUTPUT-PREVIEW.txt
# =============================================================================
set -e
cd "$(dirname "$0")/.."
ROOT="$(pwd)"

T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT

# ---- 1. 造模块目录（复制真实文件，保持结构）----
MOD="$T/mod"
mkdir -p "$MOD"
for f in module.prop customize.sh action.sh service.sh uninstall.sh diagnose.sh \
         config profiles system docs; do
    [ -e "$f" ] && cp -a "$f" "$MOD/" 2>/dev/null || true
done

# ---- 2. 假系统命令（只实现 customize.sh 用到的那几个）----
mkdir -p "$T/bin"

# getprop：模拟一台 Xiaomi MIX 2S (polaris / sdm845 / Android 13)
cat > "$T/bin/getprop" <<'EOF'
#!/bin/sh
case "$1" in
  ro.product.brand)          echo "Xiaomi" ;;
  ro.product.model)          echo "MIX 2S" ;;
  ro.product.device)         echo "polaris" ;;
  ro.product.cpu.abi)        echo "arm64-v8a" ;;
  ro.build.version.sdk)      echo "33" ;;
  ro.board.platform)         echo "sdm845" ;;
  ro.miui.ui.version.name)   echo "V14.0" ;;
  # 相机相关属性：模拟"部分键存在"
  persist.vendor.camera.logVerboseMask) echo "0x0" ;;
  persist.vendor.camera.highperf)       echo "0" ;;
  persist.vendor.camera.overrideEnableMFNR) echo "0" ;;
  *) exit 0 ;;
esac
EOF
chmod +x "$T/bin/getprop"

# dumpsys：模拟 4 颗摄像头（主摄/超广角/长焦/前置）
cat > "$T/bin/dumpsys" <<'EOF'
#!/bin/sh
[ "$1" = "media.camera" ] || exit 0
cat <<'CAM'
Number of camera devices: 4
== Camera device 0 information ==
  Camera ID: 0
  Facing: Back
  Hardware level: LIMITED
  android.lens.info.availableApertures (90000): float[1]
    [1.8]
  android.lens.info.availableFocalLengths (90002): float[1]
    [4.216]
  android.sensor.info.physicalSize (90003): float[2]
    [5.6448 4.2336]
  android.sensor.info.pixelArraySize (90004): int[2]
    [4032 3024]
== Camera device 1 information ==
  Camera ID: 1
  Facing: Back
  android.lens.info.availableApertures (90000): float[1]
    [2.2]
  android.lens.info.availableFocalLengths (90002): float[1]
    [1.85]
  android.sensor.info.physicalSize (90003): float[2]
    [3.6 2.7]
  android.sensor.info.pixelArraySize (90004): int[2]
    [3264 2448]
== Camera device 2 information ==
  Camera ID: 2
  Facing: Back
  android.lens.info.availableApertures (90000): float[1]
    [2.4]
  android.lens.info.availableFocalLengths (90002): float[1]
    [7.0]
  android.sensor.info.physicalSize (90003): float[2]
    [4.032 3.024]
  android.sensor.info.pixelArraySize (90004): int[2]
    [4032 3024]
== Camera device 3 information ==
  Camera ID: 3
  Facing: Front
  android.lens.info.availableApertures (90000): float[1]
    [2.0]
  android.lens.info.availableFocalLengths (90002): float[1]
    [3.86]
  android.sensor.info.physicalSize (90003): float[2]
    [2.903 2.177]
  android.sensor.info.pixelArraySize (90004): int[2]
    [2592 1944]
CAM
EOF
chmod +x "$T/bin/dumpsys"

# 厂商 tuning 表（模拟 polaris：三颗 sensor + default 兜底）
mkdir -p "$T/vendor/lib/camera"
for n in semco_imx363 semco_s5k3m3 primax_ov5675 default; do
    : > "$T/vendor/lib/camera/com.qti.tuned.$n.bin"
done

# pm：模拟相机 App 存在
cat > "$T/bin/pm" <<'EOF'
#!/bin/sh
case "$*" in
  *com.android.camera*) echo "package:com.android.camera" ;;
esac
EOF
chmod +x "$T/bin/pm"

# ---- 3. 给 customize.sh 造一个"能读可写"的假相机配置目录 ----
#     （否则配置检测那节会打"未找到"）
FAKEV="$T/vendor_etc_camera"
mkdir -p "$FAKEV"
: > "$FAKEV/camxoverridesettings.txt"

# ---- 4. 跑真实的 customize.sh，抓输出 ----
#     customize.sh 用 command -v ui_print 判兜底，所以不提供 ui_print 即可。
cat > "$T/run.sh" <<EOF
#!/bin/sh
export PATH="$T/bin:\$PATH"
export MODPATH="$MOD"
export MODDIR="$MOD"
export XC_FAKE_CAMERA_DIR="$FAKEV"
sh "$MOD/customize.sh"
EOF
chmod +x "$T/run.sh"

OUT="$T/out.txt"
sh "$T/run.sh" > "$OUT" 2>&1 || true

# ---- 5. 拼装文档 ----
cat <<'HEAD'
刷入输出预览（版本随 module.prop）
================================================================================

下面是刷入时你会看到的完整输出。
以 Xiaomi MIX 2S（代号 polaris / 骁龙 845 / 高通平台）为例。

本文件由 tools/gen-install-preview.sh 从真实的 customize.sh 生成，
不是手写的 —— 手写的版本会和实际输出脱节。


================================================================================
完整输出
================================================================================

HEAD

cat "$OUT"

cat <<'TAIL'

================================================================================
几点说明
================================================================================

· 设备信息那几行随机型变化。未收录的机型会显示"未收录机型，按 <世代> 档运行"，
  功能不受影响。

· sensor 一行的两个数字含义不同：
    sensor 数   识别出的 sensor 型号数量，依赖厂商是否在可读位置留下型号
    摄像头数    Camera2 报的摄像头数量，所有平台都能拿到
  两者不相等时会有明确提示，那不是摄像头不存在。

· 应用档位在安装时定下来，重启后由 service.sh 自动应用。
  换档位：xcamctl apply <档位名>，或 xcamctl auto 让模块自己选。

· 上例是高通机型（有厂商 tuning 表）。联发科机型的差异：
  画质参数改不了（dwp 参数表闭源），模块只提供诊断与属性类优化。

--------------------------------------------------------------------------------
本预览在 PC 上生成，因此下列几节会显示"未找到"，这是模拟环境的限制，
不是真机行为 —— 真机上这些路径都存在：

    「配置检测」       读的是 /vendor/etc/camera 等绝对路径
    「sensor」颗数     读的是 /vendor/lib/camera/com.qti.tuned.*.bin
    「管理器」         Magisk/KernelSU/APatch 在刷入时注入的环境变量

其余部分（设备信息、平台判定、档位选择、权限设置、自检）与真机一致。
--------------------------------------------------------------------------------
TAIL
