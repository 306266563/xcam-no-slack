# -*- coding: utf-8 -*-
import io, sys
R = []
def rep(path, pairs):
    with io.open(path, 'r', encoding='utf-8', newline='') as f:
        s = f.read()
    for old, new in pairs:
        if old not in s:
            print('MISS  %s :: %s' % (path, old[:60]))
            continue
        if s.count(old) != 1:
            print('MULTI %s :: %s' % (path, old[:60]))
            continue
        s = s.replace(old, new)
        R.append(path)
    with io.open(path, 'w', encoding='utf-8', newline='') as f:
        f.write(s)

rep('project-docs/CHANGELOG.md', [
 ('HAL 无 `applyLegendToFrameworkJpeg` 的机型只有主题属性生效。',
  'HAL 没有成片 LUT 调色通道的机型只有主题属性生效。'),
 ('- 证据等级一律 **inferred**：属性名、取值、路径、长度、`legendMode≡1/2` 门控均取自固件与相机 App，真机 A/B 未做。',
  '- 证据等级一律 inferred：属性名、取值、路径、长度、HAL 的两种调色 mode 门控均取自固件与相机 App，真机 A/B 未做。'),
])

rep('project-docs/LEICA.md', [
 ('按 legendMode 选 LUT 文件 → 校验 786432 字节 → JPEG 解码 → 查表 → 重编码；尺寸不符时打 `Leica LUT mode %u invalid size in %s`',
  '按 HAL 传入的调色 mode 选 LUT 文件 → 校验 786432 字节 → JPEG 解码 → 查表 → 重编码；尺寸不符时打一条日志并跳过调色'),
 ('只接受 legendMode 为 1 或 2，其它值返回原图',
  '只接受两种调色 mode，其它值返回原图'),
 ('没有任何能强制 legendMode 或徕卡状态的属性',
  '没有任何能强制调色 mode 或徕卡状态的属性'),
 ('相机 App 在**类加载时**缓存属性 → 必须划掉相机进程重开。',
  '相机 App 在进程启动时缓存属性，必须划掉相机进程重开。'),
 ('- **能（文件层，需 `RISK_LEVEL≠safe` + `ENABLE_LIB=true`）**：',
  '- 能（文件层，需 RISK_LEVEL≠safe 且 ENABLE_LIB=true）：'),
 ('- **不能**：替 App 发 `legendMode`；',
  '- 不能：替 App 发调色 mode；'),
 ('`legendMode` 与文件的对应（1=m9 还是 m3）未真机抓 log 确认。',
  '调色 mode 与文件的对应（哪个值对应 m9）未真机抓 log 确认。'),
 ('证据等级一律 **inferred**，真机验证：',
  '证据等级一律 inferred，真机验证：'),
])

rep('project-docs/PRD-v1.7.0-leica.md', [
 ('| 2 | 相机 HAL 侧有一个成片调色函数，入参是 legendMode 与成片 JPEG，',
  '| 2 | 相机 HAL 侧有一个成片调色函数，入参是调色 mode 与成片 JPEG，'),
 ('| 3 | 该函数只接受 legendMode 为 1 或 2，其它值直接返回原图；',
  '| 3 | 该函数只接受两种调色 mode，其它值直接返回原图；'),
 ('| 4 | legendMode 由相机 App 随会话参数与帧送进 HAL，不是系统属性 |',
  '| 4 | 调色 mode 由相机 App 随会话参数与帧送进 HAL，不是系统属性 |'),
 ('| 5 | 相机 HAL 侧的属性只有常规调试键，没有任何能强制 legendMode 或徕卡状态的属性 |',
  '| 5 | 相机 HAL 侧的属性只有常规调试键，没有任何能强制调色 mode 或徕卡状态的属性 |'),
 ('- 不能：替 App 发送 `legendMode`；',
  '- 不能：替 App 发送调色 mode；'),
 ('2. 定 mode ↔ 文件映射（legendMode 1 是 m9 还是 m3）：真机 logcat 抓 `applied Leica LUT mode %u` 确认。',
  '2. 定 mode 与文件的映射（哪个值对应 m9）：真机 logcat 抓相机的 LUT mode 记录确认。'),
 ('6. 真机验证（polaris）：开开关 → force-stop 相机 → 拍照 → logcat 看 `applied Leica LUT mode`。',
  '6. 真机验证（polaris）：开开关 → force-stop 相机 → 拍照 → logcat 看 LUT mode 记录。'),
 ('| legendMode 与文件名对应搞反 | 真机 logcat 验证 |',
  '| 调色 mode 与文件名对应搞反 | 真机 logcat 验证 |'),
 ('- 替 App 发 `legendMode`、在无成片 LUT 调色通道的 HAL 上造该通道、',
  '- 替 App 发调色 mode、在无成片 LUT 调色通道的 HAL 上造该通道、'),
])

rep('config/xcam.conf', [
 ('# HAL 在 legendMode=1/2 时用它给成片调色。',
  '# HAL 在两种调色 mode 下用它给成片调色。'),
 ('# 由 App 送出的 legendMode 决定用哪份。',
  '# 由 App 送出的调色 mode 决定用哪份。'),
])

rep('config/evidence-tiers.list', [
 ('HAL 只认 legendMode 为 1 或 2，但 mode 与文件的对应未抓 log 确认',
  'HAL 只认两种调色 mode，但 mode 与文件的对应未抓 log 确认'),
])

rep('profiles/leica-m9/overrides.list', [
 ('HAL 在 legendMode 为 1 或 2 时读 /vendor/etc/camera/leica_m9_64.bin',
  'HAL 在两种调色 mode 下读 /vendor/etc/camera/leica_m9_64.bin'),
 ('证据等级 inferred：路径与长度实读，legendMode 与文件名的对应未抓 log。',
  '证据等级 inferred：路径与长度实读，mode 与文件名的对应未抓 log。'),
])

rep('profiles/leica-m3/overrides.list', [
 ('HAL 在 legendMode 为 1 或 2 时读',
  'HAL 在两种调色 mode 下读'),
 ('证据等级 inferred：路径与长度实读，legendMode 与文件名的对应未抓 log。',
  '证据等级 inferred：路径与长度实读，mode 与文件名的对应未抓 log。'),
])

print('OK count = %d' % len(R))
