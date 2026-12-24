"""The main thread's call tree from `sample`, cut down to what takes time: python3 tree.py FILE"""
import re, sys
lines = open(sys.argv[1], encoding='utf-8', errors='replace').read().split('\n')
out, on = [], False
for l in lines:
    if not on and re.search(r'Thread_\w+.*(main-thread|Main Thread|DispatchQueue_1\b)', l): on = True
    elif on and re.match(r'\s*\d+ Thread_', l): break
    elif l.startswith('Total number in stack'): break
    if on: out.append(l)
print(len(lines), 'lines,', len(out), 'on the main thread')
for l in lines:
    if re.match(r'\s*\d+ Thread_', l): print('  thread:', l.strip()[:150])
idle = 0
for l in out:
    m = re.match(r'^([ +!:|]*)(\d+) (.*)$', l)
    if not m: continue
    n = int(m.group(2))
    if n < 12: continue
    name = re.sub(r'\s+\[0x[0-9a-f,.\s x]+\]', '', m.group(3))
    name = re.sub(r'\s+\(in ([^)]*)\)', r' (\1)', name); name = re.sub(r' \+ [\d,.]+', '', name)
    print(f"{len(m.group(1)) // 2:3d} {n:6d} {name[:170]}")
