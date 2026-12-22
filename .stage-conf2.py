# -*- coding: utf-8 -*-
import io
p='config/xcam.conf'
s=io.open(p,'r',encoding='utf-8',newline='').read()
pairs=[
("# 相机 App 用 ro.theme_customize 与 ro.boot.product.theme_customize 决定水印环境\n# （initCloudWatermarkEnv），用 ro.theme_customize=LCC 决定传奇一瞬入口门控。",
 "# 相机 App 用 ro.theme_customize 与 ro.boot.product.theme_customize 决定水印环境，\n# 用 ro.theme_customize=LCC 决定传奇一瞬入口门控。"),
("# /vendor 只读时写进模块叠加层（magic mount），重启生效。本机 HAL 没有 legend LUT\n# 通道时只有主题属性生效，颜色由 App 的传奇一瞬模式决定。",
 "# /vendor 只读时写进模块叠加层（magic mount），重启生效。HAL 没有成片 LUT\n# 调色通道的机型只有主题属性生效，颜色由 App 的传奇一瞬模式决定。"),
]
for o,n in pairs:
    print(('OK  ' if s.count(o)==1 else 'BAD%d '%s.count(o))+o[:40].replace('\n','|'))
    s=s.replace(o,n)
io.open(p,'w',encoding='utf-8',newline='').write(s)
