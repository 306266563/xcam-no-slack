MTK 3A 库属性键清单
===================

来源
  camdump.zip（2026-10-26），内容是 MTK 相机 3A 库的二进制：
    lib3a.ae.so / lib3a.ae.core.so
    lib3a.af.core.so
    lib3a.awb.core.so
    lib3a.stat.so
    libaaa_ltm.so / libaaa_ltmx.so / libaaa_toneutil.so
  提取方式：tr -c '[:print:]' '\n' < <so文件> | grep -oE '(persist|vendor|debug|ro)\.[a-z0-9_.]{6,}'

  注意：本机 Git Bash 自带的 strings 命令对这个文件返回空（输出全是二进制），
  必须用 tr 提取，否则会误判成"库里没有键名"。

总量
  183 个键，其中 176 个是 vendor.debug.*。
  按模块分布：af 67 / ae 31 / awb 20 / pl 10 / ltm 10 / faceawb 4 /
  stat 3 / hlr 3 / toneutil 2 / 其余零散。

确认过归属的键（每个键逐库 grep 验证）
  vendor.debug.ae.log.enable     -> lib3a.ae.so
  vendor.debug.ltm.log.enable    -> libaaa_ltm.so
  vendor.debug.awb.sa.log.level  -> lib3a.awb.core.so

这些键能做什么
  它们都是 property_get 读取的运行时开关，控制的是日志级别、调试转储、
  锁定/冻结、单次触发这类行为。不控制成像算法本身的参数
  （曝光曲线、色彩矩阵、降噪强度都在 tuning bin 里，没有公开 schema）。

  所以模块的用法只有一个方向：关掉日志与转储，减少字符串拼接和写盘开销。
  不改它们不会提升画质，改了也不会变差（关日志不影响成像结果）。

已接入 fast-camera 档位的键
  日志类 13 个：
    vendor.debug.ae.log.enable / ae.log.level / ae_alg.log.level
    vendor.debug.af.log.enable / af_alg.log.level
    vendor.debug.awb.cs.log.enable / awb.sa.log.enable / awb_alg.log.level
    vendor.debug.stat.log.enable
    vendor.debug.ltm.log.enable / ltm.smth.log.enable
    vendor.debug.toneutil.log.enable
    vendor.debug.hlr.log.level
  转储类 5 个：
    vendor.debug.ae.dump.enable / ae.if.dump.enable
    vendor.debug.af.dumpdata
    vendor.debug.ltm.dump.enable
    vendor.awb.debug.dump.enable

  全部用 prop-if-exists 语义：键不存在自动跳过，高通机型上不会误写。

未接入的键及原因
  vendor.debug.ae.lock / af.lock / ae.freeze —— 锁定 3A 会直接锁死曝光与对焦，
    拍出来可能全黑或全虚焦。这是排查工具，不能进日常档位。
  vendor.debug.ae.ev.* —— 曝光补偿相关的调试参数，动了直接改成像结果，
    属于调色范畴，模块不碰。
  vendor.debug.af.fullscan.step 等 —— 影响对焦扫描策略，可能让对焦变慢或跑飞。
  vendor.debug.pl.* —— 这是 MTK 平台层（非 3A），含义未确认，不猜。

完整清单见同目录 MTK-3A-KEYS.txt（183 行，一行一个键）。
