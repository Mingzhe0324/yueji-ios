"""Add Swift files to the app target: python addfiles.py Name.swift=REFID,BUILDID ..."""
import sys
from pathlib import Path
import subprocess
p = Path(subprocess.check_output(['git', 'rev-parse', '--show-toplevel'], text=True).strip()) / 'YueJi.xcodeproj/project.pbxproj'
raw = p.read_bytes(); crlf = b'\r\n' in raw
t = raw.decode('utf-8').replace('\r\n', '\n')
lines = t.split('\n')
def find(sub):
    hits = [i for i, l in enumerate(lines) if sub in l]
    return hits
for arg in sys.argv[1:]:
    name, ids = arg.split('='); ref, build = ids.split(',')
    assert ref not in t and build not in t and f'"{name}"' not in t, name
    # Copy each of LedgerSafety.swift's four lines.
    ref_line = [i for i, l in enumerate(lines) if '"path" = "LedgerSafety.swift"' in l]
    assert len(ref_line) == 1, ref_line
    import re
    old_ref = re.search(r'"(D8C0[0-9A-F]+)"', lines[ref_line[0]]).group(1)
    build_line = [i for i, l in enumerate(lines) if '"PBXBuildFile"' in l and f'"fileRef" = "{old_ref}"' in l]
    assert len(build_line) == 1, build_line
    old_build = re.search(r'"(D8C0[0-9A-F]+)"', lines[build_line[0]]).group(1)
    out = []
    for l in lines:
        out.append(l)
        if old_ref in l or old_build in l:
            out.append(l.replace(old_ref, ref).replace(old_build, build).replace('LedgerSafety.swift', name))
    lines = out
    t = '\n'.join(lines)
    print(name, t.count(ref), t.count(build))
p.write_bytes((t.replace('\n', '\r\n') if crlf else t).encode('utf-8'))
