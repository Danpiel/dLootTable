"""Build the offline preview snapshot from dLootTable data and its cached DB2 export."""
from pathlib import Path
import csv
import json
import re

root = Path(__file__).resolve().parents[1]
def read(name):
    return (root / "Data" / (name + ".lua")).read_text(encoding="utf8")

def field(s, k, default=0):
    m = re.search(r'\b' + k + r' = (?:\{ )?(\d+)', s)
    return int(m[1]) if m else default

def name(s):
    m = re.search(r'name = ("(?:[^"\\]|\\.)*")', s)
    return json.loads(m[1]) if m else ""

def table(s, key):
    part = s.split(key+" = {",1)[1].split("\n\t}",1)[0].split("\n}",1)[0]
    return {int(i): json.loads(v) for i,v in re.findall(r'\[(\d+)\]\s*=\s*("(?:[^"\\]|\\.)*"|\d+)', part)}

ru = read("Names/ruRU")
boss, inst = table(ru,"boss"), table(ru,"inst")
raw = read("Items")
names, quality, levels = [table(raw,k) for k in ("ItemNames","ItemQuality","ItemLevel")]
zones, ids = [], set()
for part in read("Instances").split("\n\t{ -- ")[1:]:
    head, body = part.split("bosses = {",1)
    en = name(head)
    title = inst.get(field(head,"gfa"),en)
    z = dict(title=title,en=en,lo=field(head,"min"),hi=field(head,"max"),size=field(head,"sizes"),raid="raid = true" in head,b=[])
    for line in body.splitlines():
        if "loot = {" not in line: continue
        vals = json.loads("["+line.split("loot = {")[1].split("}")[0]+"]")
        ids.update(vals[::2])
        n = name(line)
        title = {"Shared":"Общая добыча","Trash":"Рядовые противники"}.get(n,boss.get(field(line,"enc"),n))
        z["b"].append(dict(title=title,en=n,seen=field(line,"seen"),loot=list(zip(vals[::2],vals[1::2]))))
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
