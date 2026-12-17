#!/bin/sh
# 在 PC 上模拟不同机型跑 action.sh，用来看操作按钮的输出
# 用法: sh tools/demo-action.sh <品牌> <型号> <代号> <平台串>
set -e
cd "$(dirname "$0")/.."

_BRAND="$1"; _MODEL="$2"; _CODE="$3"; _PLAT="$4"

T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT

mkdir -p "$T/mod/config" "$T/mod/run" "$T/mod/system/bin" "$T/fb"
cp config/*.list "$T/mod/config/"
cp config/xcam.conf "$T/mod/config/"
cp system/bin/xcam_common.sh system/bin/xcam_apply.sh "$T/mod/system/bin/"
cp action.sh "$T/mod/"
printf 'id=xcam_no_slack\nname=相机不摆烂\nversion=v1.1.0\n' > "$T/mod/module.prop"
printf 'ENABLE=true\nRISK_LEVEL=safe\n' > "$T/mod/run/applied.conf"
printf 'safe-runtime' > "$T/mod/run/state"
# 假 dumpsys：给 xc_camera_list 一点数据（否则相机那行是"未检测到"）
printf '#!/bin/sh\nexit 0\n' > "$T/fb/dumpsys"
chmod +x "$T/fb/dumpsys"
printf '#!/bin/sh\nexit 0\n' > "$T/fb/sleep"
chmod +x "$T/fb/sleep"

# ⚠ heredoc 不加引号时 $1 会展开成本脚本的位置参数，
#   所以 getprop 自己的 $1 必须写成 \$1，而机型值用上面定义好的具名变量。
cat > "$T/fb/getprop" <<EOF
#!/bin/sh
case "\$1" in
  ro.product.brand)  printf '%s\n' "$_BRAND" ;;
  ro.product.model)  printf '%s\n' "$_MODEL" ;;
  ro.product.marketname) printf '%s\n' "$_MODEL" ;;
  ro.product.device) printf '%s\n' "$_CODE" ;;
  ro.board.platform) printf '%s\n' "$_PLAT" ;;
  *) printf '\n' ;;
esac
EOF
chmod +x "$T/fb/getprop"

PATH="$T/fb:$PATH" MODDIR="$T/mod" sh "$T/mod/action.sh" 2>&1
