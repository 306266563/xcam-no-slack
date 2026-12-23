#  test/camera-parse.ps1 —— 直接跑 xcam_common.sh 里真正的 awk 解析器
#
#  为什么需要这个测试：
#    历史上 `xc_camera_list` 的解析器从来没有被测试过，结果它一直静默返回空：
#      · 认的分节标题（`Camera N information:`）在实测设备上根本不是那个格式
#      · 认的字段名（`Available apertures:`）在实测设备上是
#        `android.lens.info.availableApertures`，且值在下一行
#    两次都是「语法合法 + 不报错 + 结果全空」，`bash -n` 和功能门都抓不到。
#    所以必须拿真实结构的样本数据跑一遍，断言真的解析出值。
#
#  设计要点：
#    ① 从源文件里抽取 awk 程序来跑，而不是抄一份到测试里 ——
#       抄一份就只能测到那份拷贝，源码改坏了测试照样绿。
#    ② 抽取前断言取到的东西像不像那个 awk 程序（行数下限 + 关键锚点）。
#       本项目真实事故：用「搜首行+搜末行」定位、搜不到时索引退化成 0，
#       结果一次删掉 1092 行。这里宁可响亮失败，绝不静默测了个空。
#    ③ 期望值写成数据（期望文件），这样加样本不用改脚本。
#
#  用法: pwsh -File test/camera-parse.ps1
#  退出码: 0 = 通过, 1 = 失败
$ErrorActionPreference = 'Stop'

$Root = Split-Path -Parent $PSScriptRoot
$SrcRel = 'system/bin/xcam_common.sh'

# ---- 找 bash（Git for Windows 自带）---------------------------------------
$bash = $null
foreach ($p in @(
    'D:\Git\bin\bash.exe',
    'D:\Git\usr\bin\bash.exe',
    'C:\Program Files\Git\bin\bash.exe',
    'C:\Program Files (x86)\Git\bin\bash.exe',
    "$env:LOCALAPPDATA\Programs\Git\bin\bash.exe"
)) {
    if (Test-Path $p) { $bash = $p; break }
}
if (-not $bash) {
    $c = Get-Command bash -ErrorAction SilentlyContinue
    if ($c) { $bash = $c.Source }
}
if (-not $bash) {
    Write-Host "  [跳过] 未找到 bash —— 无法跑解析器回归测试"
    Write-Host "  通过: 0   失败: 0   警告: 1"
    exit 0
}

function Fail($msg) {
    Write-Host "  [FAIL] $msg" -ForegroundColor Red
    Write-Host ""
    Write-Host "  通过: 0   失败: 1"
    exit 1
}

# ---- 抽取 xc_camera_list 里的 awk 程序 -------------------------------------
$srcPath = Join-Path $Root $SrcRel
if (-not (Test-Path $srcPath)) { Fail "找不到源文件 $SrcRel" }

$lines = Get-Content $srcPath
$fnStart = -1; $awkStart = -1; $awkEnd = -1
for ($i = 0; $i -lt $lines.Count; $i++) {
    if ($lines[$i] -match '^\s*xc_camera_list\(\)\s*\{') { $fnStart = $i; break }
}
if ($fnStart -lt 0) { Fail "在 $SrcRel 里找不到 xc_camera_list() 定义" }

# ⚠ 用独立变量记 awk 起始行 —— 不要复用 $fnStart：
#   本项目真实事故就是「搜不到时索引退化成 0」而代码照常往下跑。
# ⚠ 用 -like 通配符而不是正则：正则里的单引号在 PowerShell 里嵌套引号
#   极易出错（本项目已有一次「PowerShell 引号拆坏」的事故）。
# ⚠ 起始行是 `... | awk -v cam_fields="$XC_CAMERA_FIELDS" '` ——
#   awk 不在行首，判据是「含 `| awk -v cam_fields=` 且以引号收尾」，不是 StartsWith('awk')。
# ⚠ 结束行会被改造成 `')"` 或 `'`（当整个 awk 被 $( ) 包起来时）。
#   所以判据是「以单引号开头」，不要写死等于 `'` ——
#   第一版就是写死了，结果 xc_camera_list 被改成 $( ... ) 之后本门立刻误报。
$camFields = $null
foreach ($t in $lines) {
    if ($t -match '^XC_CAMERA_FIELDS=''([a-z ]+)''$') { $camFields = $Matches[1]; break }
}
if (-not $camFields) { Fail "在 $SrcRel 里找不到 XC_CAMERA_FIELDS 字段表 —— 抽取到的解析器将没有列协议" }

$needle = '| awk -v cam_fields='
for ($i = $fnStart; $i -lt $lines.Count; $i++) {
    $t = $lines[$i]
    if ($t.Contains($needle) -and $t.TrimEnd().EndsWith("'")) { $awkStart = $i; break }
}
if ($awkStart -lt 0) {
    Fail "在 $SrcRel 第 $($fnStart + 1) 行起的 xc_camera_list 里找不到 awk 程序开头"
}

for ($i = $awkStart + 1; $i -lt $lines.Count; $i++) {
    $tt = $lines[$i].Trim()
    # 结束行：以单引号开头（可能是 `'`、`')"`、`' > file` 等）
    if ($tt.StartsWith("'")) { $awkEnd = $i; break }
}
if ($awkEnd -lt 0) { Fail "找不到 awk 程序的结束引号行（从第 $($awkStart + 2) 行起）" }
if ($awkEnd -le $awkStart) { Fail "awk 结束行($awkEnd)不在起始行($awkStart)之后" }

Write-Host "  awk 程序位于 $SrcRel 第 $($awkStart + 2)..$awkEnd 行"

$awkProg = ($lines[($awkStart + 1)..($awkEnd - 1)]) -join "`n"

# ---- ★ 断言：取到的确实是个解析器，不是空串 / 不是别的东西 ---------------
# （本项目真实事故：定位失败时索引退化成 0，静默删掉 1092 行）
$probe = $awkProg -split "`n"
if ($probe.Count -lt 30) {
    Fail "抽到的 awk 程序只有 $($probe.Count) 行（<30）—— 抽取边界错了，测试不可信"
}
foreach ($anchor in @('function flush', 'Facing', 'availableApertures',
                      'availableFocalLengths', 'want', 'END { flush() }')) {
    if ($awkProg -notlike "*$anchor*") {
        Fail "抽到的 awk 程序里缺少锚点 `"$anchor`" —— 抽取范围错了，测试不可信"
    }
}
# 反向锚点：不该把整个文件都吃进来
if ($awkProg -like '*xc_aperture_note*') {
    Fail "抽到的 awk 程序越界了（含 xc_aperture_note）—— 抽取范围错了"
}

Write-Host "  从 $SrcRel 抽到 awk 程序 $($probe.Count) 行"
Write-Host ""

# ---- 把 awk 程序与样本喂给真 bash 里的 awk --------------------------------
$work = Join-Path $env:TEMP ("xcam-parse-" + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $work -Force | Out-Null

try {
    $awkFile = Join-Path $work 'prog.awk'
    # 用 UTF-8 无 BOM 写出：BOM 会让 awk 把第一行当成乱码
    [System.IO.File]::WriteAllText($awkFile, $awkProg, (New-Object System.Text.UTF8Encoding($false)))

    $pass = 0; $fail = 0

    $fixtures = Get-ChildItem (Join-Path $PSScriptRoot 'fixtures') -Filter '*.txt' | Sort-Object Name
    if ($fixtures.Count -eq 0) { Fail "test/fixtures 里没有样本文件" }

    foreach ($fx in $fixtures) {
        $expPath = [System.IO.Path]::ChangeExtension($fx.FullName, '.expected')
        if (-not (Test-Path $expPath)) { Fail "样本 $($fx.Name) 缺少同名 .expected 期望文件" }
        $expected = (Get-Content $expPath -Raw).TrimEnd("`r", "`n")

        $u = ($fx.FullName -replace '\\', '/')
        $a = ($awkFile -replace '\\', '/')
        $b = ($bash -replace '\\', '/')
        # -v BASH 规避：直接让 bash 读 awk 程序文件，再用样本作输入
        $actual = (& $bash -c "awk -v cam_fields='$camFields' -f '$a' '$u'" 2>&1) -join "`n"
        $actual = $actual.TrimEnd("`r", "`n")

        if ($actual -eq $expected) {
            Write-Host "  [ok]   $($fx.Name)" -ForegroundColor Green
            $pass++
        } else {
            Write-Host "  [FAIL] $($fx.Name)" -ForegroundColor Red
            Write-Host "         --- 期望 ---"
            $expected -split "`n" | ForEach-Object { Write-Host "         $_" }
            Write-Host "         --- 实际 ---"
            if ($actual) { $actual -split "`n" | ForEach-Object { Write-Host "         $_" } }
            else { Write-Host "         (空)" }
            $fail++
        }
    }
} finally {
    Remove-Item $work -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host ""
Write-Host "  通过: $pass   失败: $fail"
if ($fail -gt 0) { exit 1 }
exit 0
