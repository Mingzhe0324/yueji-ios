"""The call trees from `sample`, cut down to what takes time: the main thread, then every other thread that runs the app's own code.
python3 tree.py FILE"""
import re, sys
lines = open(sys.argv[1], encoding='utf-8', errors='replace').read().split('\n')
threads, now = [], None
for l in lines:
    if re.match(r'\s*\d+ Thread_', l): now = [l]; threads.append(now)
    elif l.startswith('Total number in stack'): break
    elif now is not None: now.append(l)
def main(t): return bool(re.search(r'main-thread|Main Thread|DispatchQueue_1\b', t[0]))
print(len(lines), 'lines,', len(threads), 'threads')
for t in threads: print('  thread:', t[0].strip()[:150])
def show(t, least, limit):
    shown = 0
    for l in t:
        m = re.match(r'^([ +!:|]*)(\d+) (.*)$', l)
        if not m or int(m.group(2)) < least: continue
        name = re.sub(r'\s+\[0x[0-9a-f,.\s x]+\]', '', m.group(3))
        name = re.sub(r'\s+\(in ([^)]*)\)', r' (\1)', name); name = re.sub(r' \+ [\d,.]+', '', name)
        print(f"{len(m.group(1)) // 2:3d} {int(m.group(2)):6d} {name[:170]}"); shown += 1
        if shown >= limit: print('  ...'); return
for t in threads:
    if main(t): print('== main thread'); show(t, 12, 6000)
for t in threads:
    if not main(t) and any('(in YueJi' in l for l in t): print('== ' + t[0].strip()[:120]); show(t, 6, 700)
