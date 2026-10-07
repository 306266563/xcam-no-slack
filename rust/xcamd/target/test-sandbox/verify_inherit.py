import os, re
root = r"C:\Users\1\Documents\deepseek-harness\default-workspace\xcam-isp\profiles"

def load(name, seen=None):
    seen = seen or set()
    if name in seen: return []
    seen.add(name)
    d = os.path.join(root, name)
    if not os.path.isdir(d): return []
    entries = []
    bf = os.path.join(d, "base")
    if os.path.isfile(bf):
        b = open(bf, encoding="utf-8").read().strip().splitlines()
        b = [x.strip() for x in b if x.strip() and not x.strip().startswith("#")]
        if b: entries += load(b[0], seen)
    of = os.path.join(d, "overrides.list")
    if os.path.isfile(of):
        for line in open(of, encoding="utf-8"):
            line = line.strip()
            if not line or line.startswith("#"): continue
            entries.append(line)
    return entries

for p in ["soc-qcom-870", "soc-qcom-8gen1", "soc-qcom-845", "soc-mtk-d8xxx"]:
    e = load(p)
    props = [x for x in e if x.startswith("prop")]
    files = [x for x in e if x.startswith("file")]
    print(f"{p}: 共 {len(e)} 条  属性 {len(props)}  文件 {len(files)}")
    tech1 = [x for x in props if "log" in x or "FPS" in x]
    tech2 = [x for x in props if "MFNR" in x]
    tech3 = [x for x in props if "perf" in x or "highperf" in x]
    print(f"   技术① 降HAL开销: {len(tech1)} 条")
    print(f"   技术② 多帧降噪  : {len(tech2)} 条")
    print(f"   技术③ 管线性能  : {len(tech3)} 条")
    print()
