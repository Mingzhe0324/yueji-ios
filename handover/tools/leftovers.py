"""Names whose declaration was removed since a base commit but that are still used somewhere. leftovers.py TREE BASE"""
import re, subprocess, sys
from pathlib import Path
tree, base = Path(sys.argv[1]), sys.argv[2]
decl = re.compile(r'^\s*(?:@\w+(?:\([^)]*\))?\s+)*(?:(?:private|fileprivate|public|internal|static|mutating|nonisolated|override|final|lazy|weak)(?:\(set\))?\s+)*(?:var|let|func|case|struct|class|enum|typealias)\s+`?(\w+)', re.M)
def names(text): return set(decl.findall(text))
files = [p for d in ('YueJi', 'YueJiTests', 'YueJiUITests', 'YueJiWidgets') for p in (tree / d).glob('*.swift')]
now = {p.relative_to(tree).as_posix(): p.read_text(encoding='utf-8') for p in files}
every = set().union(*(names(t) for t in now.values()))
# All the old files in one go: one git for each file took a third of a minute.
asked = sorted(now)
raw = subprocess.run(['git', 'cat-file', '--batch'], cwd=tree, capture_output=True, input=''.join(f'{base}:{p}\n' for p in asked).encode()).stdout
before, at = {}, 0
for p in asked:
    end = raw.index(b'\n', at); head = raw[at:end].split(b' '); at = end + 1
    if head[-1] == b'missing': continue
    size = int(head[-1]); before[p] = raw[at:at + size]; at += size + 1
found = 0
for path, text in sorted(now.items()):
    if path not in before: continue
    old = before[path].decode('utf-8').replace('\r\n', '\n')
    for name in sorted(names(old) - names(text)):
        # Gone from this file: is it still used here without being declared here?
        uses = [i + 1 for i, line in enumerate(text.split('\n')) if re.search(r'(?<![\w"])' + re.escape(name) + r'(?!\w)', re.sub(r'"(?:[^"\\]|\\.)*"', '""', line.split('//')[0]))]
        if uses: print(path, name, 'declared elsewhere' if name in every else 'NOWHERE', uses[:6]); found += 1
print('checked', len(now), 'files,', found, 'to look at')
