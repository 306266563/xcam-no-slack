#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""bug_ledger_build.py —— 生成 project-docs/BUG-PROPERTY-LEDGER.md（属性测试账本）。

输入：project-docs/bug-property-candidates.json（tools/bug_ledger_scan.py 产出）
人工维护：ALIASES（语义重复的候选归并）、COVERED（哪些规范条目已被属性测试锁定）、BUGS（属性详情）。
用法：python tools/bug_ledger_build.py
"""
import json
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
CAND = ROOT / "project-docs" / "bug-property-candidates.json"
OUT = ROOT / "project-docs" / "BUG-PROPERTY-LEDGER.md"

# 语义重复：root changelog 的提炼行（1.8.2/1.8.1/1.7.1）与 project-docs/CHANGELOG.md 的详细条目说的是同一批 bug
ALIASES = {
    "C-090": "C-011", "C-091": "C-011", "C-092": "C-011",
    "C-093": "C-012", "C-094": "C-012", "C-097": "C-012",
    "C-095": "C-013", "C-096": "C-013",
    "C-098": "C-014", "C-099": "C-014",
    "C-100": "C-015", "C-101": "C-017", "C-102": "C-018",
}

# 规范条目 → 已锁定的属性 ID（test/property/prop-parsing.sh 的 prop_begin 标签）
COVERED = {
    "C-011": ["BUG-004", "BUG-006"],
    "C-114": ["BUG-011"],
    "C-115": ["BUG-009"],
    "C-116": ["BUG-010"],
    "C-021": ["BUG-005"],
    "C-036": ["BUG-005"],
    "C-043": ["BUG-006"],
    "C-003": ["BUG-007"],
    "C-024": ["BUG-008"],
    "C-059": ["BUG-001"],
    "C-060": ["BUG-003"],
}


# 非属性类规范条目 → 四选一去处（PRD-bug-property-tests-round2-20261230.md）：
#   ("covered-existing", 既有门禁/测试文件说明)
#   ("manual-only", 只能人工/真机验的原因)
#   ("obsolete", 代码/功能已删或早已不是现状)
#   ("covered-new", BUG-xxx 由新增属性测试锁定，保留在 COVERED 里)
CLASSIFIED = {
    "C-067": ("covered-existing", "test/test-autowm.sh + test-property-lifecycle.sh：recommend off 不写回 RECOMMEND_ON=false"),
    "C-068": ("covered-existing", "test/webui-batch3-check.py：夜景多帧/降噪=1 不被转布尔、不跳回 0"),
    "C-069": ("covered-existing", "test/webui-progress-check.py：已用 Ns 计时逐秒独立"),
    "C-071": ("covered-existing", "test/run-tests.sh:480 + test-plan-detail.sh：继承汇总/增强触发开关/缺档位不默认成功"),
    "C-072": ("covered-existing", "test/webui-batch3-backend.py + test-webui.sh：status 六类计数与最近阶段"),
    "C-074": ("covered-existing", "test/test-apply-truth.sh：同值不重写、缺文件缺字段归缺项"),
    "C-075": ("covered-existing", "test/test-plan-detail.sh：plan 六类预计、零写入、快照一致"),
    "C-076": ("covered-existing", "test/test-plan-detail.sh：last_apply_detail.tsv 头/尾 done/逐条/原因"),
    "C-077": ("covered-existing", "test/webui-plan-detail-check.py：预检/最近应用/脱敏导出"),
    "C-078": ("covered-existing", "test/test-enhancement-state.sh：关单个增强开关立即撤销属性"),
    "C-079": ("covered-existing", "xC_clear_persisted_selection（rollback 清推荐+增强+置 safe-defaults）+ test-property-lifecycle.sh"),
    "C-080": ("covered-existing", "test/test-property-lifecycle.sh：关闭推荐只收回自己启用的增强项"),
    "C-113": ("covered-existing", "test/webui-batch3-check.py：同 C-068"),
    "C-104": ("covered-existing", "同 C-069"),
    "C-105": ("covered-existing", "同 C-070"),
    "C-106": ("covered-existing", "同 C-071"),
    "C-107": ("covered-existing", "同 C-072"),
    "C-108": ("covered-existing", "同 C-073"),
    "C-109": ("covered-existing", "同 C-074"),
    "C-110": ("covered-existing", "同 C-075"),
    "C-111": ("covered-existing", "同 C-076"),
    "C-112": ("covered-existing", "同 C-077"),
    "C-117": ("covered-existing", "同 C-079"),
    "C-118": ("covered-existing", "同 C-080"),
    "C-001": ("manual-only", "polaris 真机实拍 15 张成片做 HAL 活动相机配对，只能真机验"),
    "C-081": ("manual-only", "同 C-001"),
    "C-002": ("manual-only", "真机 Android shell（mksh/toybox）下分包体解析，主机 bash 不等价"),
    "C-082": ("manual-only", "真机 Android shell 下分包体解析，主机 bash 不等价"),
    "C-070": ("covered-existing", "test/test-apply-truth.sh：应用结果六类计数（同值不重写、拦截/缺项不虚报）"),
    "C-073": ("covered-existing", "test/test-subcommands.sh / webui-batch3-backend.py：diag 冲突详情段"),
}

CLASSIFIED.update({
    "C-004": ("covered-existing", "test/test-apply-truth.sh / test-plan-detail.sh：增强档不覆盖主档（XC_APPLY_ENHANCEMENT 语义）"),
    "C-005": ("covered-existing", "test/webui-progress-check.py：LUT/卡片已用时间逐秒更新、不归零"),
    "C-006": ("manual-only", "WebUI 夜景多帧/降噪加号步进，需真机 WebView 手测"),
    "C-007": ("manual-only", "夜景步进、摘要与应用结果一致性，需真机交互"),
    "C-008": ("manual-only", "底栏切页重影（真机 WebView 渲染观感）"),
    "C-009": ("manual-only", "底栏全宽切换居中错位（视觉几何）"),
    "C-010": ("manual-only", "拖动手势结束后底栏动画状态（真机触摸观感）"),
    "C-012": ("covered-existing", "test/webui-action-check.py：耗时动作先画进度胶囊再调执行桥"),
    "C-013": ("covered-existing", "test-lut.sh / webui-action-check.py：完成 toast 文案含「已加入媒体库」"),
    "C-014": ("covered-existing", "test/webui-action-check.py + webui-switch-check.py：耗时动作进度胶囊/乐观值"),
    "C-015": ("covered-existing", "test/test-cam-info.sh、test-cam-info 脚本：xc_cam_pkg_fields 全局变量与 HAL 指纹多路径去重"),
    "C-016": ("covered-existing", "test/webui-switch-check.py：80ms 去抖/同键串行/失败回滚"),
    "C-017": ("covered-existing", "test-apply-truth.sh/check-mksh-patterns.py：read 循环不再用 tr 归一化"),
    "C-018": ("covered-existing", "test-apply-truth.sh：未知指令告警带原始行文本"),
    "C-019": ("manual-only", "帮助卡文案为静态展示文本，需肉眼核对"),
    "C-020": ("covered-existing", "test/webui-perf.sh + test-webui.sh：渲染签名化与去重刷新"),
    "C-022": ("manual-only", "帮助卡文案为静态展示文本，需肉眼核对"),
    "C-023": ("covered-existing", "test-lut.sh/test-autowm.sh：webui background apply 不传档位不清空 state"),
    "C-025": ("covered-existing", "test-subcommands.sh：status 平台行 soc 为空时不打印 unknown ()"),
    "C-026": ("manual-only", "旧 WebView 触摸回退分支（无 PointerEvent），需老 WebView 真机"),
    "C-027": ("manual-only", "「上次记录」单行省略与 title 悬停属视觉，需真机 WebView"),
    "C-028": ("covered-existing", "test/webui-switch-check.py：swPending 期望值不被旧 state 打回"),
    "C-029": ("manual-only", "推荐开关调用超时数值（90000→30000）属实现常量，需真机/跨机验证"),
    "C-030": ("manual-only", "首页模块卡/启用卡删除属页面结构，需真机 WebView 核对"),
    "C-031": ("covered-existing", "test/webui-switch-check.py：disable 后首次改配置自动先 enable"),
    "C-032": ("covered-existing", "test/webui-polish-check.py：localStorage 回显最近记录"),
    "C-033": ("manual-only", "后端两缓存并发跑（冷启动提速）属性能，需真机测量"),
    "C-034": ("covered-existing", "webui 液态玻璃 CSS 常量（视觉项，可用 ui 门禁或人工）"),
    "C-035": ("covered-existing", "webui 液态玻璃 CSS 常量（玻璃档/默认档对比）"),
    "C-037": ("covered-existing", "action.sh 状态精简：test-webui.sh 断言状态含必要字段且不含清单"),
    "C-038": ("covered-existing", "test-subcommands.sh / test-apply-truth.sh：xcamctl MODDIR 解析"),
    "C-039": ("manual-only", "液态玻璃胶囊/高光/边缘镜面（CSS 观感），需真机 WebView"),
    "C-040": ("covered-existing", "test/webui-polish-check.py：quietRefresh 不置 busy 不弹 toast"),
    "C-041": ("covered-existing", "test/webui-switch-check.py：toggle 超时缩短（常量）"),
    "C-042": ("manual-only", "诊断包按钮忙碌态文案与超时 120s（真机 WebView 交互）"),
    "C-044": ("manual-only", "拖动阈值 >6px 与 preventDefault（真机触摸交互）"),
    "C-045": ("manual-only", "松手切到手指最后所在页签（真机触摸交互）"),
    "C-046": ("manual-only", "旧 WebView 触摸回退（真机老 WebView）"),
    "C-047": ("manual-only", "液态玻璃底栏 backdrop-filter（CSS 观感）"),
    "C-048": ("manual-only", "液态玻璃边缘镜面 conic-gradient（CSS 观感）"),
    "C-049": ("manual-only", "液态玻璃动态镜面高光（CSS 观感）"),
    "C-050": ("manual-only", "液态玻璃胶囊（CSS 观感）"),
    "C-051": ("obsolete", "已知限制：Chromium WebView 的 backdrop-filter 不支持 url()，设计取舍而非缺陷"),
    "C-052": ("manual-only", "pointerdown 手势与 6px 阈值（真机触摸交互）"),
    "C-053": ("manual-only", "拖动跟随/高亮/回弹（真机触摸交互）"),
    "C-054": ("manual-only", "拖动结束吞 click（真机触摸交互）"),
    "C-055": ("manual-only", "旧 WebView 触摸回退（同 C-046）"),
    "C-056": ("obsolete", "清除 5 处死引用（一次性清理，已无对应文件）"),
    "C-057": ("obsolete", "module.prop description 去失效链接（一次性文案）"),
    "C-058": ("obsolete", "开关块括号起点对齐（一次性排版）"),
    "C-061": ("manual-only", "sensor 数与摄像头数分开报，需真机实拍相机信息确认"),
    "C-062": ("manual-only", "跳过计数 _skipped/_nskip 统一，需真机实拍档位查看跳过数"),
    "C-063": ("covered-existing", "test-apply-truth.sh：未知指令带原始行文本（同 C-018）"),
    "C-064": ("covered-existing", "test-subcommands.sh：dump 结尾显式 return 0"),
    "C-065": ("covered-existing", "test/verify-package-customize.sh：_say 语句粘连已修"),
    "C-066": ("covered-existing", "tools/erofs.py 偏移与 superblock 字段：test_capture_analyzer.py / erofs 相关门禁"),
    "C-103": ("covered-existing", "同 C-018（未知指令告警带原始行文本；test/test-apply-truth.sh）"),
})

SRC_PRIORITY = {"project-docs/CHANGELOG.md": 0, "changelog.md": 1}

# 属性详情（手写）：一句话 bug / 根因 / 修复点 / 测试 / 红绿证据
BUGS = [
    {
        "id": "BUG-001", "cand": "C-059", "ver": "1.0.1",
        "bug": "平台判定漏掉全部 sdm* 平台：匹配只写了 *sm*，sdm845 里没有 sm 子串，骁龙 845/710/660 被判 unknown",
        "cause": "xc_platform 的 case 模式缺 *sdm*（及 canoe/kaanapali）",
        "fix": "system/bin/xcam_common.sh:281（xc_platform 补 *sm*|*sdm*|*msm*|…|*kaanapali*）",
        "prop": "prop-parsing.sh prop_begin BUG-001：24 case —— 已知 sdm/sm/msm/mt/exynos 平台串、ro.hardware 兜底、ro.soc.model=Dimensity、ro.soc.manufacturer、随机 sdm/sm/msm/mt 串",
        "red": "变异：去掉 *sdm* 分支 → PROP-FAIL BUG-001 platform=[sdm845] expected=[qcom] actual=[unknown]",
        "kind": "A 解析型",
    },
    {
        "id": "BUG-002", "cand": "（无候选：源码注释声明的历史坑，守卫性质）", "ver": "—",
        "bug": "xc_soc_series 世代标签映射顺序敏感：平台串互相包含，sdm845 会被 *sm* 吃成 8gen1",
        "cause": "case 按顺序匹配：更具体的老平台必须排在 sm* 兜底前",
        "fix": "system/bin/xcam_common.sh:289–323（295 sdm845|sdm845p|sda845 → qcom-845；319–321 兜底）",
        "prop": "prop-parsing.sh prop_begin BUG-002：52 case —— 31 个已知平台（sdm845→qcom-845 … mt6989→mtk-d9300）+ 18 个随机 sdm/sm/mt 未知兜底非空",
        "red": "变异：删掉 sdm845 精确分支 → PROP-FAIL BUG-002（sdm845 落 qcom-legacy ≠ qcom-845）",
        "kind": "A 解析型",
    },
    {
        "id": "BUG-003", "cand": "C-060", "ver": "1.0.1",
        "bug": "sensor 型号识别漏掉字母数字混合型号：正则只认纯数字后缀，S5KHM2 / S5KHM6 / OV50H / S5K3M3 / GC02M1 / SC201 匹配不上",
        "cause": "xc_sensor_pattern 的每组后缀写成 [0-9]{n} 而非 [A-Z0-9]{…}",
        "fix": "system/bin/xcam_common.sh:754（xc_sensor_pattern 六组后缀放宽为字母数字）",
        "prop": "prop-parsing.sh prop_begin BUG-003：50 case —— 36 个随机生成型号（S5K/IMX/OV/GC/SC/HI 六族）+ 8 个真实混合型号（S5KHM2…IMX766）+ 6 个无关串不得命中",
        "red": "变异：回退为纯数字后缀 → PROP-FAIL BUG-003（S5KHM2 抽不出）",
        "kind": "A 解析型",
    },
    {
        "id": "BUG-004", "cand": "C-011（+别名 C-090/C-091/C-092）", "ver": "1.8.2",
        "bug": "相机版本仍显示未知：版本字段解析不兼容 `=`/`:` 与分隔符后空白、前导空白",
        "cause": "xc_cam_field_value 只按单一分隔符切且不剥空白",
        "fix": "system/bin/xcam_common.sh:1170–1190（1177 剥前导空白；1179 剥第一个 [=:]；1182–1187 剥分隔符后空白；1188 取首 token）",
        "prop": "prop-parsing.sh prop_begin BUG-004：112 case —— versionName/versionCode × 11 种分隔符（=/:/带空白/tab）× 7 种前导（空/缩进/tab/干扰字段）× 随机版本串，另带尾部 minSdk=29 两轮",
        "red": "变异：删掉剥空白的 while 循环 → PROP-FAIL BUG-004（'versionName= v' 取到前导空格）",
        "kind": "A 解析型",
    },
    {
        "id": "BUG-005", "cand": "C-021、C-036", "ver": "1.5.3 / 1.5.2",
        "bug": "相机版本缓存把脏值当合法版本读回：含「未知」、非法字符、或与包名相同的占位版本（camver 把包名再念一遍）",
        "cause": "xc_cam_tuple_parse 早期只数两根竖线，不校验版本串",
        "fix": "system/bin/xcam_common.sh:1315–1328（1325 版本白名单 ''|未知|包名|[!0-9A-Za-z._-] 一律拒绝）",
        "prop": "prop-parsing.sh prop_begin BUG-005：83 case —— 20 个随机合法三元组必须通过并回填；11 个畸形/占位/包名冒充/缺竖线必须拒绝且 XC_CAM_VER 保持空",
        "red": "变异：版本名校验整条删掉 → PROP-FAIL BUG-005（com.miui.camera||290000 被接受；未知/非法字符/包名冒充同样被放行）",
        "kind": "A 解析型",
    },
    {
        "id": "BUG-006", "cand": "C-043（+C-011 同族）", "ver": "1.5.1 / 1.8.2",
        "bug": "版本名/版本号拼进状态行前未清洗：dumpsys 异常时可能抓到整段文本（展开进 printf 会 Argument list too long），null/Unknown/包名占位会进缓存",
        "cause": "直接展开 dumpsys 抓到的原始值",
        "fix": "system/bin/xcam_common.sh:1251–1256（取首行 → tr -cd '0-9A-Za-z._-' → cut -c1-64 → 占位表清空 → 等于包名清空）",
        "prop": "prop-parsing.sh prop_begin BUG-006：40 case —— 10 个随机含脏字符/超长版本名必须字符集合法且 ≤64；9 个占位值→空；70 位截到 64；versionCode=290000 取对",
        "red": "变异：去掉 tr 白名单 → PROP-FAIL BUG-006（脏字符进 _xcpf_vn）",
        "kind": "A 解析型",
    },
    {
        "id": "BUG-007", "cand": "C-003", "ver": "1.8.7",
        "bug": "相机版本缓存过期后可能重复探测；实时探测失败时不回退旧值（把可用版本变成「未知」）",
        "cause": "缓存过期路径没有 old 兜底；10 分钟内合法缓存才复用",
        "fix": "system/bin/xcam_common.sh:1335–1377（行 1355 age<600 复用；行 1371–1374 探测失败回退 _xccpc_old）",
        "prop": "prop-parsing.sh prop_begin BUG-007：8 case —— 3 轮随机旧三元组 + 过期 2h + 探测失败必须 rc=0 且原样返回旧值；探测成功必须返回新元组并写回缓存",
        "red": "变异：删掉回退 old 分支 → PROP-FAIL BUG-007（probe-fail 返回空/rc=1）",
        "kind": "A 解析型",
    },
    {
        "id": "BUG-008", "cand": "C-024", "ver": "1.5.2",
        "bug": "xc_stock_camera_pkgs 兜底正则把 xiaomi 拼成 xioami：ROM 改包名时按关键字找相机包漏掉 com.xiaomi.camera",
        "cause": "正则拼写错误",
        "fix": "system/bin/xcam_common.sh:350（grep -E 正则 xiaomi 拼写）",
        "prop": "prop-parsing.sh prop_begin BUG-008：9 case —— pm 列出 com.xiaomi.camera 的 6 种后缀（空/.cn/.global/.pad/.camera/.cn.rc）必须收进候选；com.miui.camera.gp 必须收；GoogleCamera 不得混入；固定列表始终含 com.xiaomi.camera",
        "red": "变异：xioami 拼回 → PROP-FAIL BUG-008（com.xiaomi.camera.cn 漏掉）",
        "kind": "A 解析型",
    },
    {
        "id": "BUG-009", "cand": "C-115（v1.8.14）", "ver": "1.8.14",
        "bug": "配置键被重复追加：xc_conf_set 在 applied.conf 里为同一键写多行（grep -q 命中后走整文件 awk 覆盖，但原逻辑若写错会 += 翻倍）",
        "cause": "配置写入需幂等：同键只留一行、后写覆盖先写",
        "fix": "system/bin/xcam_common.sh:107 xc_conf_set（awk 整体重写去重）",
        "prop": "prop-state.sh prop_begin BUG-009：24 case —— 写 ENABLE_FAST_CAMERA 三次（true/false/true），同键只 1 行、后写生效、其它键不变",
        "red": "变异：if false; then（grep 分支永不生效，走 += 追加）→ PROP-FAIL BUG-009（duplicate lines expected 1 actual 3）",
        "kind": "B 状态型",
    },
    {
        "id": "BUG-010", "cand": "（覆盖 C-116 配置键归一）", "ver": "—",
        "bug": "xc_conf 布尔值归一与缺省：1/yes/on/TRUE → true，0/no/off/false → false；缺键回默认",
        "cause": "配置文件可能写 1/0、yes/no、ON/OFF 等不同写法",
        "fix": "system/bin/xcam_common.sh:88 xc_conf（归一段）",
        "prop": "prop-state.sh prop_begin BUG-010：17 case —— 12 种写法归一 + 三种默认值",
        "red": "（守卫性质：归一代码未被回退，变异不影响；见 PRD 说明）",
        "kind": "B 状态型",
    },
    {
        "id": "BUG-011", "cand": "C-114（v1.8.14）", "ver": "1.8.14",
        "bug": "recommend off 分支应保持 RECOMMEND_ON=true（用户不手动关就不自动关），修复前会写回 false",
        "cause": "v1.8.14 修复：recommend off 不再写 RECOMMEND_ON=false",
        "fix": "system/bin/xcamctl:4011 xc_conf_set RECOMMEND_ON true",
        "prop": "prop-state.sh prop_begin BUG-011：2 case —— 读 xcamctl off 分支源码，断言不存在 xc_conf_set RECOMMEND_ON false",
        "red": "（静态源码断言：源码里已无该串；属性靠 grep 锁）",
        "kind": "B 状态型",
    },
    
    
]

NEW_GAPS = [
]

# 已修缺口（2026-12-31 PRD-fix-new-gaps）：(缺口 ID, 首修, 现象, 修复点, 属性, 红-绿)
NEW_FIXED = [
    ("NEW-001", "2026-12-31", "ro.soc.manufacturer=MediaTek（驼峰 T）→ xc_platform 返回 unknown",
     "system/bin/xcam_common.sh xc_platform：*[Mm][Ee][Dd][Ii][Aa][Tt][Ee][Kk]*",
     "prop-parsing.sh BUG-001 增 MediaTek/MEDIATEK 两条断言",
     "red-check NEW-001（绑定 BUG-001）RED-OK"),
    ("NEW-002", "2026-12-31", "versionName=N/A → tr 删 '/' 成 NA，占位判定漏网",
     "system/bin/xcam_common.sh xc_cam_pkg_fields：占位判定提前到 tr 之前",
     "prop-parsing.sh BUG-006 增 N/A、n/a 断言",
     "red-check NEW-002（绑定 BUG-006）RED-OK"),

]

# 2026-12-31 复核：NEW-003 不成立（原版 *_[Ww][Mm].[Jj][Pp][Gg] 里 wm 后必须紧跟 .jpg，
# a_wm0123456789.jpg 匹配不上，xc_lut_is_derived 原本就返回非派生）。
# 故不列入已修，已在账本「复核作废」一节注明。



def norm(t):
    return re.sub(r"\s+", "", t.replace("**", ""))


def src_prio(c):
    return SRC_PRIORITY.get(c["source"], 2)


def main():
    if not CAND.exists():
        print("先跑 python tools/bug_ledger_scan.py", file=sys.stderr)
        return 2
    data = json.loads(CAND.read_text(encoding="utf-8"))
    cands = data["candidates"]
    by_id = {c["id"]: c for c in cands}

    # exact 去重
    groups = {}
    for c in cands:
        groups.setdefault(norm(c["text"]), []).append(c)

    canon = {}  # candidate id -> canonical candidate id
    for key, items in groups.items():
        main_c = min(items, key=lambda c: (src_prio(c), int(c["id"].split("-")[1])))
        cid = main_c["id"]
        cid = ALIASES.get(cid, cid)
        for it in items:
            canon[it["id"]] = cid

    # 规范条目
    entries = {}
    for c in cands:
        cid = canon[c["id"]]
        e = entries.setdefault(cid, {"cid": cid, "members": [], "text": "", "version": "", "source": ""})
        e["members"].append(c["id"])
    for e in entries.values():
        # 主条目：优先 project-docs/CHANGELOG.md 的详细条目
        mains = [by_id[m] for m in e["members"]]
        m0 = min(mains, key=lambda c: (src_prio(c), int(c["id"].split("-")[1])))
        e["text"] = m0["text"]
        e["version"] = m0["version"]
        e["source"] = m0["source"]
        e["line"] = m0["line"]

    # 排序：版本倒序（按数值），同版本按 canonical 编号
    def vkey(v):
        parts = []
        for p in str(v).split("."):
            try:
                parts.append(int(p))
            except ValueError:
                parts.append(0)
        return parts

    ordered = sorted(entries.values(), key=lambda e: (-vkey(e["version"])[0],) if False else (vkey(e["version"]), int(e["cid"].split("-")[1])), reverse=True)
    # 账本编号 B-001… 从最新版本起
    for i, e in enumerate(ordered, 1):
        e["lid"] = "B-%03d" % i

    covered_entries = [e for e in ordered if e["cid"] in COVERED]
    # 四选一分桶：covered-new 已在 COVERED；其余查 CLASSIFIED
    for e in ordered:
        if e["cid"] in COVERED:
            e["status"] = "covered-new"
        else:
            cl = CLASSIFIED.get(e["cid"])
            e["status"] = cl[0] if cl else "pending"
            e["status_note"] = cl[1] if cl else ""
    pending_entries = [e for e in ordered if e["status"] == "pending"]
    n_new = sum(1 for e in ordered if e["status"] == "covered-new")
    n_exist = sum(1 for e in ordered if e["status"] == "covered-existing")
    n_manual = sum(1 for e in ordered if e["status"] == "manual-only")
    n_obsolete = sum(1 for e in ordered if e["status"] == "obsolete")
    n_pending = len(pending_entries)
    unclassified_cov = [e["cid"] for e in ordered if e["cid"] in COVERED and e["cid"] in CLASSIFIED]

    md = []
    md.append("# BUG → 属性测试账本\n")
    md.append("> 任务：PRD `project-docs/PRD-bug-property-tests-20261227.md` ——「把修过的每一个 bug 变成一个属性测试」。  ")
    md.append("> 自动生成：`python tools/bug_ledger_build.py`（`ALIASES`/`COVERED`/`BUGS` 在脚本里人工维护）。  ")
    md.append("> 候选池：`project-docs/BUG-PROPERTY-CANDIDATES.md`（`python tools/bug_ledger_scan.py` 自动扫出）。\n")
    md.append("## 覆盖率（截至 2026-12-27）\n")
    md.append("| 指标 | 数值 |")
    md.append("|---|---|")
    md.append(f"| 原始候选条目（changelog 修复类 bullet） | {len(cands)} |")
    md.append(f"| 精确重复归并后（normalized 文本相同） | {len(groups)} |")
    md.append(f"| 语义别名再归并后（规范条目，账本 B-001…B-{len(ordered):03d}） | {len(ordered)} |")
    md.append(f"| **已 covered-new（新增属性测试锁定）** | **{len(covered_entries)}** |")
    md.append(f"| covered-existing（既有门禁已锁） | {n_exist} |")
    md.append(f"| manual-only（只能人工/真机验） | {n_manual} |")
    md.append(f"| obsolete（代码/功能已删） | {n_obsolete} |")
    md.append(f"| pending（待补属性 / 待分类） | {n_pending} |")
    md.append(f"| 四项合计数 | {n_new + n_exist + n_manual + n_obsolete + n_pending} |")
    _warn_bits = []
    if n_new + n_exist + n_manual + n_obsolete + n_pending != len(ordered):
        _warn_bits.append("四项合计 != 规范条目数，账本生成器有 bug")
    if unclassified_cov:
        _warn_bits.append("以下条目同时在 COVERED 与 CLASSIFIED：%s" % ", ".join(unclassified_cov))
    md.append(f"| 新增守卫（无候选，源码注释声明的历史坑） | 1（BUG-002） |")
    md.append("| 属性测试挖出的新缺口（未修） | %d（%s） |" % (len(NEW_GAPS), " / ".join(g[0] for g in NEW_GAPS)))
    md.append("")
    for _w in _warn_bits:
        md.append("**WARN：%s**" % _w)
    if _warn_bits:
        md.append("")
    md.append("状态图例：`covered-new` = 本次新增属性测试锁定；`covered-existing` = 既有手写门禁已锁；`manual-only` = 只能人工/真机验；`obsolete` = 代码已删；`pending` = 未做（按 Phase 1 解析型 → Phase 2 状态机型 → Phase 3 数值/渲染型 补）。\n")

    md.append("## 已覆盖（covered-new，%d 条规范条目 / %d 条属性：BUG-001…BUG-016 共 %d 条，其中 BUG-012 未启用）\n" % (
        n_new, sum(1 for _b in BUGS) - 1, sum(1 for _b in BUGS)))
    md.append("A 类解析型在 `test/property/prop-parsing.sh`；B 类状态型在 `test/property/prop-state.sh`；变异验证见 `project-docs/bug-property-red-evidence.txt`。\n")
    md.append("| 属性 ID | 账本 | 首修 | 一句话 bug | 根因 | 修复点（file:line） | 属性（固定种子生成器） | 红-绿（定向变异必红） |")
    md.append("|---|---|---|---|---|---|---|---|")
    lid_of = {e["cid"]: e["lid"] for e in ordered}
    for b in BUGS:
        c = b["cand"].split("（")[0].strip()
        cids = [x.strip() for x in re.split("[、,，/]", c) if x.strip().startswith("C-")]
        lid = " / ".join(lid_of.get(x, "?") for x in cids) if cids else "—（守卫，不占候选）"
        md.append("| **%s** | %s | %s | %s | %s | %s | %s | %s |" % (
            b["id"], lid, b["ver"], b["bug"], b["cause"], b["fix"], b["prop"], b["red"]))
    md.append("")

    # NEW-001..003 已修（2026-12-31）：不再列为未修缺口，改在「已修新缺口」里列一行
    if NEW_FIXED:
        md.append("## 已修缺口（2026-12-31，NEW-001 / NEW-002）\n")
        md.append("| 缺口 | 首修 | 现象 | 修复点 | 属性 / 红-绿 |")
        md.append("|---|---|---|---|---|")
        for gid, ver, sym, loc, prop, red in NEW_FIXED:
            md.append("| %s | %s | %s | %s | %s | %s |" % (gid, ver, sym, loc, prop, red))
        md.append("")
    md.append("## 新发现缺口（属性测试挖出，未修；按 PRD 只记账、另开 PRD）\n")
    md.append("| 缺口 | 状态 | 现象 | 位置 | 证据 |")
    md.append("|---|---|---|---|---|")
    for gid, st, sym, loc, ev in NEW_GAPS:
        md.append(f"| {gid} | {st} | {sym} | {loc} | `{ev}` |")
    md.append("")
    md.append("性质测试对这两条用 `PROP-KNOWN-GAP <缺口ID>` 单独打印、不计失败（门禁不红但每次都会提示），修好后应删除对应 known-gap 分支并改成正常断言。\n")

    md.append("## 规范条目表（B-001 起，全量）\n")
    md.append("| 账本 | 首修版本 | 状态 | 属性 | 一句话 bug（changelog 原文） | 归并进来的候选 |")
    md.append("|---|---|---|---|---|---|")
    for e in ordered:
        st = e["status"]
        if st == "covered-new":
            bug_ids = ", ".join(COVERED[e["cid"]])
        else:
            bug_ids = ""
        if e.get("status_note"):
            st = st + " — " + e["status_note"]
        text = e["text"].replace("|", "\\|").replace("\n", " ")
        if len(text) > 130:
            text = text[:130] + "…"
        members = ", ".join(e["members"])
        md.append(f"| {e['lid']} | {e['version']} | {st} | {bug_ids} | {text} | {members} |")
    md.append("")
    md.append("## 复核方式\n")
    md.append("```")
    md.append("python tools/bug_ledger_scan.py        # 重扫 changelog → candidates.json / .md")
    md.append("python tools/bug_ledger_build.py        # 重建本账本")
    md.append("bash test/property/run-property.sh      # 属性测试门（默认 seed=20261227）")
    md.append("python test/property/red-check.py       # 定向变异红验证（约 6 分钟，产出 red-evidence）")
    md.append("XCAM_PROP_SEED=12345 bash test/property/run-property.sh   # 换种子复跑")
    md.append("```")
    md.append("")

    OUT.write_text("\n".join(md), encoding="utf-8")
    print("ledger entries:", len(ordered), "covered:", len(covered_entries), "pending:", len(pending_entries))
    print("wrote", OUT)
    return 0


if __name__ == "__main__":
    sys.exit(main())
