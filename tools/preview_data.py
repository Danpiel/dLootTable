"""Build the offline preview snapshot from dLootTable data and its cached DB2 export."""
from pathlib import Path
import csv
import json
import re
import sys

root = Path(__file__).resolve().parents[1]
def read(name):
    return (root / "Data" / (name + ".lua")).read_text(encoding="utf8")

def table(s, key):
    part = s.split(key+" = {",1)[1].split("\n\t}",1)[0].split("\n}",1)[0]
    return {int(i): json.loads(v) for i,v in re.findall(r'\[(\d+)\]\s*=\s*("(?:[^"\\]|\\.)*"|\d+)', part)}

ru = read("Names/ruRU")
boss, inst = table(ru,"boss"), table(ru,"inst")
raw = read("Items")
names, quality, levels = [table(raw,k) for k in ("ItemNames","ItemQuality","ItemLevel")]
zones, ids = [], set()
# (the instances as the addon shows them: LibForeverLoot's in Libs/ with Data/Instances.lua's extras)
sys.path.insert(0, str(root / "tools"))
import instances
for w in instances.load(str(root)):
    en = w["name"]
    title = inst.get((w["gfa"] or [0])[0],en)
    z = dict(title=title,en=en,lo=w.get("min") or 0,hi=w.get("max") or 0,size=(w["sizes"] or [0])[0],raid=bool(w.get("raid")),b=[])
    for b in w["bosses"]:
        vals = b["loot"]
        ids.update(vals[::2])
        n = b["name"]
        title = {"Shared":"Общая добыча","Trash":"Рядовые противники"}.get(n,boss.get(b.get("enc") or 0,n))
        z["b"].append(dict(title=title,en=n,seen=b.get("seen") or 0,loot=list(zip(vals[::2],vals[1::2]))))
    zones.append(z)
items = {i:[names.get(i,str(i)),quality.get(i,1),levels.get(i,0),-1,0,0] for i in sorted(ids)}
with (root/"cache/db2/Item-1.60.1.71427.csv").open(encoding="utf-8-sig") as f:
    for row in csv.DictReader(f):
        i=int(row["ID"])
        if i in items: items[i][3:]=[int(row[k]) for k in ("ClassID","SubclassID","InventoryType")]
assert len(zones)>=38 and sum(len(b["loot"]) for z in zones for b in z["b"])>=2859
assert all(b["title"] for z in zones for b in z["b"])
result = json.dumps([zones,items],ensure_ascii=False,separators=(",",":"))
(root/"tools/loot-data.js").write_text("const [zones,items]="+result+"\n",encoding="utf8",newline="\n")
print(len(zones), "instances,", len(items), "items")

tools = root / "tools"
page = (tools / "loot-preview.html").read_text(encoding="utf8")
for script in ("loot-data.js", "loot-ui.js"):
    code = (tools / script).read_text(encoding="utf8").replace("</script", r"<\/script")
    page = page.replace(f'<script src="{script}"></script>', "<script>" + code + "</script>")
(tools / "dLootTable.html").write_text(page, encoding="utf8", newline="\n")
