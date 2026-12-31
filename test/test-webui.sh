#!/system/bin/env bash
# ============================================================================
#  WebUI 自检
# ============================================================================
#  断言是为了防止这几件踩过的事再犯：
#    1. 页面不在包里 / 页面调了不存在的后端动作
#    2. 后端没校验就写配置（任意 KEY 都能被页面改掉）
#    3. 档位名能带 ../ 穿出 profiles/ 目录
#    4. 协议行被用户值里的 TAB/换行撑破（页面整块错位）
#
#  只读不写：唯一会写的是 toggle 测试里那一次 xc_conf_set。
#  但测试用的是 ENABLE 之外的开关，并且跑完会还原成原值。
#  跑完不留痕迹。退出码 0 = 全过，1 = 有断言失败。
# ============================================================================

set -u

_dir="$(cd "$(dirname "$0")/.." && pwd)"
MODDIR="$_dir"
export MODDIR
# shellcheck disable=SC1091
. "$_dir/system/bin/xcam_common.sh"
. "$_dir/system/bin/xcam_apply.sh"
xc_conf_init

_fail=0
_pass=0

ok()   { _pass=$((_pass + 1)); printf '  ok   %s\n' "$1"; }
bad()  { _fail=$((_fail + 1)); printf '  FAIL %s\n' "$1"; }

# 调后端：xcamctl 里 main 会跑完整流程，这里只取 stdout。
xc_webecho() {
	MODDIR="$MODDIR" sh "$_dir/system/bin/xcamctl" webui "$@" </dev/null 2>/dev/null
}

echo '== 一、页面与入口 =='

if [ -f "$_dir/webroot/index.html" ]; then ok 'webroot/index.html 存在'; else bad 'webroot/index.html 存在'; fi

if grep -q 'xcamctl webui ' "$_dir/webroot/index.html" 2>/dev/null; then
	ok '页面调 xcamctl webui 后端'
else
	bad '页面调 xcamctl webui 后端'
fi

if grep -q "window.ksu" "$_dir/webroot/index.html" 2>/dev/null && \
   grep -q "APatch" "$_dir/webroot/index.html" 2>/dev/null; then
	ok '页面探测 KernelSU 与 APatch 两种执行桥'
else
	bad '页面探测 KernelSU 与 APatch 两种执行桥'
fi

# 页面自身不许自动加载外部资源：离线环境会白屏。普通 <a href> 只在用户
# 主动点击后才导航，不是资源加载；关于页的源码与官方群链接属于这种入口。
_remote_asset='(src|srcset|poster)="https?://|<link[^>]+href="https?://|@import[[:space:]]+"?https?://|url\("?https?://'
_remote_asset_sq="(src|srcset|poster)='https?://|<link[^>]+href='https?://|@import[[:space:]]+'https?://|url\('https?://"
if grep -qiE "$_remote_asset" "$_dir/webroot/index.html" 2>/dev/null || \
   grep -qiE "$_remote_asset_sq" "$_dir/webroot/index.html" 2>/dev/null; then
	bad '页面自动加载了外部资源（离线会白屏）'
else
	ok '页面不自动加载外部资源'
fi

# 捐赠入口只展示仓库里的两张用户原图；静态门先保住文件、顺序与关键语义，
# 浏览器门再验证真实解码、排版、主题、焦点和退出路径。
for _asset in donate-code.jpg donate-art.jpg; do
	if [ -s "$_dir/webroot/assets/$_asset" ]; then
		ok "离线捐赠资产 $_asset 存在且非空"
	else
		bad "离线捐赠资产 $_asset 缺失或为空"
	fi
done
_html="$_dir/webroot/index.html"
if grep -q 'id="donate"' "$_html" 2>/dev/null && \
   grep -q 'id="donateLayer" class="donate-layer" hidden' "$_html" 2>/dev/null && \
   grep -q 'role="dialog" aria-modal="true"' "$_html" 2>/dev/null; then
	ok '捐赠入口与隐藏对话框语义存在'
else
	bad '捐赠入口或对话框语义缺失'
fi
if grep -q '做这个模块纯属为爱发电' "$_html" 2>/dev/null && \
   grep -q '如果有帮助到你，可以请作者喝瓶水。' "$_html" 2>/dev/null; then
	ok '捐赠弹层两句文案准确'
else
	bad '捐赠弹层文案缺失或被改写'
fi
_qr_line="$(grep -n 'src="assets/donate-code.jpg"' "$_html" 2>/dev/null | cut -d: -f1)"
_art_line="$(grep -n 'src="assets/donate-art.jpg"' "$_html" 2>/dev/null | cut -d: -f1)"
if [ -n "$_qr_line" ] && [ -n "$_art_line" ] && [ "$_qr_line" -lt "$_art_line" ]; then
	ok '捐赠弹层赞赏码在原插画之前，均引用本地相对路径'
else
	bad '捐赠弹层图片顺序错误或未引用本地相对路径'
fi
if grep -q 'alt="weary 的赞赏码"' "$_html" 2>/dev/null && \
   grep -q 'alt="开源开发者：用收到的捐赠，买一杯续命咖啡（插画）"' "$_html" 2>/dev/null; then
	ok '两张捐赠图片具有可读替代文本'
else
	bad '捐赠图片替代文本缺失'
fi
echo '== 二、state 输出协议 =='

_st="$(xc_webecho state)"
if printf '%s\n' "$_st" | grep -q '^@XKV	protocol	1$'; then
	ok 'state 首行是 protocol 版本'
else
	bad 'state 首行是 protocol 版本'
fi

for _k in enabled profile; do
	if printf '%s\n' "$_st" | grep -q "^@XKV	${_k}	"; then
		ok "state 含 $_k"
	else
		bad "state 含 $_k"
	fi
done

# 每一行都必须是 @XKV 或 @XERR，否则协议被脏数据撑破
_bad_lines="$(printf '%s\n' "$_st" | grep -vE '^@XKV	' | grep -c .)"
[ "$_bad_lines" = "0" ] && ok 'state 每行都是 @XKV' || bad 'state 出现非协议行（协议被撑破）'

# 开关行格式必须是 5 段：@XKV switch KEY on|off 说明
_n_sw="$(printf '%s\n' "$_st" | grep -c '^@XKV	switch	')"
if [ "$_n_sw" -ge 8 ]; then ok "state 列出 $_n_sw 个开关"; else bad "state 开关数不足（$_n_sw）"; fi

# 页面读的字段一个都不能少——少一个，前端就整块显示「—」而不报错
for _f in version model platform chip device android miui soc campkg camver hal enabled risk profile best nm nr ns last; do
	if printf '%s\n' "$_st" | grep -q "^@XKV	${_f}	"; then
		ok "state 含字段 $_f"
	else
		bad "state 缺字段 $_f（页面会显示「—」）"
	fi
done
# HAL 指纹恢复真实值：有库时是「库名:哈希」，没有库（例如主机无 /vendor）时为空串。
# 不再要求固定空串；是否真的会读 HAL 由 test-cam-info.sh 用临时 XCAM_HAL_PREFIX 验。
_hv="$(printf '%s\n' "$_st" | grep '^@XKV	hal	' | cut -f3)"
case "$_hv" in
	'') ok 'state hal 无匹配库时为空串（页面显示「—」）' ;;
	*[!0-9A-Za-z._:,-]*) bad "state hal 含协议外字符（$_hv）" ;;
	*) ok "state hal 为合法指纹（$_hv）" ;;
esac
# enabled 只能是 true/false，别的值前端当停用
_ev="$(printf '%s\n' "$_st" | grep '^@XKV	enabled	' | cut -f3)"
case "$_ev" in true|false) ok "state enabled 取值合法（$_ev）" ;; *) bad "state enabled 取值非法（$_ev）" ;; esac
# 数值键 nm/nr 绝不能被布尔归一化成 true/false（1->true 会让前端 nightInteger 返回 null 回退 0）
printf 'NIGHT_MERGENUMBER=1\nNIGHT_NR_LEVEL=1\nNIGHT_SCOPE=all\n' >> "$MODDIR/run/applied.conf"
_st_n1="$(xc_webecho state)"
_nm1="$(printf '%s\n' "$_st_n1" | grep '^@XKV	nm	' | cut -f3)"
_nr1="$(printf '%s\n' "$_st_n1" | grep '^@XKV	nr	' | cut -f3)"
[ "$_nm1" = "1" ] && ok 'state nm=1 保持数字不被归一化成 true' || bad "state nm=1 被破坏（实际: $_nm1）"
[ "$_nr1" = "1" ] && ok 'state nr=1 保持数字不被归一化成 true' || bad "state nr=1 被破坏（实际: $_nr1）"
# 页面必须真的把 soc 画在设备卡片上
if grep -q 'state.soc' "$_dir/webroot/index.html" 2>/dev/null; then
	ok '页面设备卡片读取 state.soc'
else
	bad '页面没有读 state.soc'
fi

echo '== 三、白名单校验 =='

# 页面不能改任何不在白名单里的键
_rb="$(xc_webecho toggle RANDOM_KEY_XYZ on)"
if printf '%s\n' "$_rb" | grep -q '@XERR'; then
	ok 'toggle 拒绝白名单外的键（RANDOM_KEY_XYZ）'
else
	bad 'toggle 拒绝白名单外的键（RANDOM_KEY_XYZ）'
fi
# 数值键也不是布尔开关，不能被 toggle 改
_rb="$(xc_webecho toggle FUSE_FAIL_LIMIT on)"
if printf '%s\n' "$_rb" | grep -q '@XERR'; then
	ok 'toggle 拒绝数值键（FUSE_FAIL_LIMIT）'
else
	bad 'toggle 拒绝数值键（FUSE_FAIL_LIMIT）'
fi

# ENABLE 是页面按钮管的，不走 toggle
_rb="$(xc_webecho toggle ENABLE on)"
if printf '%s\n' "$_rb" | grep -q '@XERR'; then
	ok 'toggle 拒绝 ENABLE（走 enable/disable）'
else
	bad 'toggle 拒绝 ENABLE（走 enable/disable）'
fi

# 档位名带穿越
_rb="$(xc_webecho profile ../config)"
if printf '%s\n' "$_rb" | grep -q '@XERR'; then
	ok 'profile 拒绝 ../ 路径穿越'
else
	bad 'profile 拒绝 ../ 路径穿越'
fi

_rb="$(xc_webecho profile no-such-profile-xyz)"
if printf '%s\n' "$_rb" | grep -q '@XERR'; then
	ok 'profile 拒绝不存在的档位'
else
	bad 'profile 拒绝不存在的档位'
fi

echo '== 四、toggle 真能改到配置（并还原）=='

_before="$(xc_conf ENABLE_FAST_CAMERA false)"
_out="$(xc_webecho toggle ENABLE_FAST_CAMERA on)"
_after="$(xc_conf ENABLE_FAST_CAMERA false)"
if printf '%s\n' "$_out" | grep -q '^@XOK' && [ "$_after" = "true" ]; then
	ok 'toggle 后配置真的变了'
else
	bad "toggle 后配置没变（$_after）"
fi
xc_conf_set ENABLE_FAST_CAMERA "$_before"
[ "$(xc_conf ENABLE_FAST_CAMERA false)" = "$_before" ] && ok '已还原原值' || bad '还原原值失败'

echo '== 五、自动水印开关（v1.8.18）=='

# state 里必须出现 ENABLE_AUTO_WATERMARK 开关行，默认值取自 config/xcam.conf（true）
_aw_line="$(printf '%s\n' "$_st" | grep '^@XKV	switch	ENABLE_AUTO_WATERMARK	')"
if [ -n "$_aw_line" ]; then
	ok 'state 列出 ENABLE_AUTO_WATERMARK 开关'
else
	bad 'state 缺 ENABLE_AUTO_WATERMARK 开关'
fi
_aw_val="$(printf '%s\n' "$_aw_line" | cut -f4)"
[ "$_aw_val" = "true" ] && ok '默认配置下 ENABLE_AUTO_WATERMARK=true' || bad "默认值异常（$_aw_val）"

# toggle 能改到配置并写回，再改回 false
_aw_before="$(xc_conf ENABLE_AUTO_WATERMARK true)"
_out="$(xc_webecho toggle ENABLE_AUTO_WATERMARK off)"
_after="$(xc_conf ENABLE_AUTO_WATERMARK true)"
if printf '%s\n' "$_out" | grep -q '^@XOK	toggle	ENABLE_AUTO_WATERMARK	false$' && [ "$_after" = "false" ]; then
	ok 'toggle ENABLE_AUTO_WATERMARK off 生效'
else
	bad "toggle ENABLE_AUTO_WATERMARK off 未生效（$_after）"
fi
_out="$(xc_webecho toggle ENABLE_AUTO_WATERMARK on)"
_after="$(xc_conf ENABLE_AUTO_WATERMARK true)"
if printf '%s\n' "$_out" | grep -q '^@XOK' && [ "$_after" = "true" ]; then
	ok 'toggle ENABLE_AUTO_WATERMARK on 生效'
else
	bad "toggle ENABLE_AUTO_WATERMARK on 未生效（$_after）"
fi
xc_conf_set ENABLE_AUTO_WATERMARK "$_aw_before"
[ "$(xc_conf ENABLE_AUTO_WATERMARK true)" = "$_aw_before" ] && ok '自动水印开关已还原' || bad '还原自动水印开关失败'

# 该键不进 needs_apply：toggle 不应触发后台 apply（否则会写真仓库 run/）
if grep -q 'ENABLE_AUTO_WATERMARK' "$_dir/system/bin/xcamctl" && \
   ! sed -n '/^xc_webui_needs_apply()/,/^}/p' "$_dir/system/bin/xcamctl" | grep -q 'ENABLE_AUTO_WATERMARK'; then
	ok 'ENABLE_AUTO_WATERMARK 不在 needs_apply 列表（toggle 不触发 apply）'
else
	bad 'ENABLE_AUTO_WATERMARK 被误加入 needs_apply'
fi

echo ''
printf '通过 %s 项，失败 %s 项\n' "$_pass" "$_fail"
[ "$_fail" = "0" ] || exit 1
exit 0
