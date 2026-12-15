#!/bin/sh
set -eu

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
mkdir -p "$TMP/bin"

cat > "$TMP/bin/getprop" <<'EOF'
#!/bin/sh
case "$1" in
	ro.board.platform) printf '%s\n' "${XCAM_TEST_PLATFORM:-}" ;;
	ro.hardware) printf '%s\n' "${XCAM_TEST_HARDWARE:-}" ;;
	ro.soc.manufacturer) printf '%s\n' "${XCAM_TEST_MANUFACTURER:-}" ;;
	ro.vendor.mediatek.platform|ro.mediatek.platform) printf '%s\n' "${XCAM_TEST_MTK_PLATFORM:-}" ;;
	ro.soc.model) printf '%s\n' "${XCAM_TEST_SOC_MODEL:-}" ;;
	*) printf '\n' ;;
esac
EOF
chmod 0755 "$TMP/bin/getprop"
PATH="$TMP/bin:$PATH"
export PATH
MODDIR="$TMP/module"
XC_STAGE=test
XC_LOG="$TMP/xcam.log"
export MODDIR XC_STAGE XC_LOG

. "$ROOT/system/bin/xcam_common.sh"
xc_conf_init

fail() { printf 'FAIL: %s\n' "$1" >&2; exit 1; }
pass() { printf 'PASS: %s\n' "$1"; }

check() {
	platform="$1"
	expected="$2"
	tier="$3"
	XCAM_TEST_PLATFORM="$platform"
	XCAM_TEST_HARDWARE=""
	XCAM_TEST_MANUFACTURER=""
	XCAM_TEST_MTK_PLATFORM=""
	XCAM_TEST_SOC_MODEL=""
	export XCAM_TEST_PLATFORM XCAM_TEST_HARDWARE XCAM_TEST_MANUFACTURER XCAM_TEST_MTK_PLATFORM XCAM_TEST_SOC_MODEL
	[ "$(xc_soc_series)" = "$expected" ] || fail "$platform -> $(xc_soc_series), expected $expected"
	[ "$(xc_device_tier)" = "$tier" ] || fail "$platform tier $(xc_device_tier), expected $tier"
}

check sdm845 qcom-845 flagship
check msm8998 qcom-835 flagship
check sm8150 qcom-855 flagship
check sm8250 qcom-870 flagship
check sm8350 qcom-888 flagship
check sm8550 qcom-8gen2 flagship
check sm8650 qcom-8gen3 flagship
check sm8750 qcom-8elite flagship
check sm8850 qcom-8elite-gen5 flagship
check SM8850 qcom-8elite-gen5 flagship
check sm8950 qcom-8elite-gen6 flagship
check mt6989 mtk-d9300 flagship
check mt6985 mtk-d9200 flagship
check mt6983 mtk-d9000 flagship
check mt6895 mtk-d8xxx flagship
check mt6789 mtk-d6xxx midrange
check msm8996 qcom-820 midrange

XCAM_TEST_PLATFORM=""
XCAM_TEST_MANUFACTURER="MediaTek"
XCAM_TEST_SOC_MODEL="MT6985"
export XCAM_TEST_PLATFORM XCAM_TEST_MANUFACTURER XCAM_TEST_SOC_MODEL
[ "$(xc_platform)" = "mtk" ] || fail "mixed-case MediaTek manufacturer fallback"
[ "$(xc_soc_series)" = "mtk-d9200" ] || fail "SoC model fallback when board platform is empty"

XCAM_TEST_MANUFACTURER=""
XCAM_TEST_PLATFORM="unknown-chip"
export XCAM_TEST_MANUFACTURER XCAM_TEST_PLATFORM
[ "$(xc_soc_series)" = "unknown-chip" ] || fail "unknown platform must not be guessed"
[ "$(xc_device_tier)" = "unknown" ] || fail "unknown tier must stay unknown"

pass "Qualcomm/MediaTek generation and unknown-platform safety mapping"
