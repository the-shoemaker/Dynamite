"""Every text people can read has a German version, and none is left over. Called by verify-words.sh."""
import json, plistlib, re, subprocess, sys
from pathlib import Path

def strings(path): return plistlib.loads(subprocess.run(["plutil", "-convert", "xml1", "-o", "-", path], check=True, capture_output=True).stdout)

used = {}
for file in Path(sys.argv[1]).glob("*/*.stringsdata"):
    data = json.loads(file.read_text())
    if "/Parts/" in data["source"]: continue  # The library brings its own words.
    for entries in data["tables"].values():
        for e in entries: used.setdefault(e["key"], f'{Path(data["source"]).name}:{e.get("location", {}).get("startingLine", "?")}')

# What monitors say about themselves stays English in the code and is translated when it is shown: shown(_:) in SettingsPages.swift.
literal = r'"((?:[^"\\]|\\\([^()]*(?:\([^()]*\))?[^()]*\)|\\.)*)"'
for name in ("MicrophoneMonitor", "WirelessMonitor", "InternetMonitor", "FocusMonitor", "ClockMonitor", "PerformanceDiagnostic"):
    for number, line in enumerate(Path(f"Sources/Dynamite/{name}.swift").read_text().splitlines(), 1):
        if not re.search(r'status\b.*[=:?]|publish\(|finish\(|saveState\(|let (value|description|nextStatus) =', line): continue
        for text in re.findall(literal, line):
            for part in text.split(" · "):
                if re.match(r"[A-Za-z]", part) and " " in part or part in ("Off", "Online", "Offline", "Stopped", "Connecting…"): used.setdefault(part, f"{name}.swift:{number}")
used |= {"Recording": "PerformanceDiagnostic.swift", "No active timer": "IntegrationsPage.swift"}

for key in ("Focus on", "Focus off"): used.pop(key, None)  # Shown as On and Off.

german = strings("Resources/de.lproj/Localizable.strings")
wordless = lambda key: not re.search(r"[A-Za-z]", re.sub(r"%(\d+\$)?(@|lld|%)", "", key))
# A text with a value in it is a format, where a percent sign is written twice.
holders = lambda text: sorted(re.findall(r"%(?:\d+\$)?(@|lld|%|.?)", text))
problems = [f"no German: {place}  {key}" for key, place in used.items() if key not in german and not wordless(key)]
problems += [f"no longer used: {key}" for key in german if key not in used]
problems += [f"other placeholders: {key}" for key, text in german.items() if holders(key) != holders(text)]
problems += [f"dash or ß: {text}" for text in german.values() if re.search(r"[–—ß]", text)]
info = [strings(f"Resources/{l}.lproj/InfoPlist.strings") for l in ("en", "de")]
plist = plistlib.loads(Path("Resources/Info.plist").read_bytes())
problems += [f"Info.plist: {key}" for key in plist if key.endswith("UsageDescription") and (info[0].get(key) != plist[key] or key not in info[1])]
if problems: sys.exit("FAIL: translations\n  " + "\n  ".join(sorted(problems)))
print(f"PASS: {len(german)} texts in English and German")
