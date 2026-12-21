import json, os, shutil

out = "/tmp/xcresult-attachments"
dest = os.environ.get("SCREENSHOT_DIR", "/tmp/cng-screenshots")
names = ["01-portfolio", "02-search", "03-item-detail", "04-scan", "05-movers"]
manifest = os.path.join(out, "manifest.json")
if os.path.exists(manifest):
    data = json.load(open(manifest))
    entries = []

    def walk(o):
        if isinstance(o, dict):
            if "exportedFileName" in o:
                entries.append(o)
            for v in o.values():
                walk(v)
        elif isinstance(o, list):
            for v in o:
                walk(v)

    walk(data)
    for e in entries:
        label = e.get("suggestedHumanReadableName") or ""
        print("attachment:", label, e.get("exportedFileName"))
        for n in names:
            if label.startswith(n):
                target = os.path.join(dest, n + ".png")
                if not (os.path.exists(target) and os.path.getsize(target) > 0):
                    shutil.copy(os.path.join(out, e["exportedFileName"]), target)
                    print("exported", n)
else:
    print("no manifest.json in", out)
