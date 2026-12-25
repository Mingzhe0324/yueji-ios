"""Buttons that sit inside another button's or link's label, where the outer one may take the tap.
Usage: python nested.py DIR"""
import re, sys, glob, os
root = sys.argv[1]
files = {f: open(f, encoding='utf-8').read() for f in glob.glob(os.path.join(root, 'YueJi', '*.swift'))}
def closing(s, i):
    d = 0; j = i; quote = False
    while j < len(s):
        c = s[j]
        if quote:
            if c == '\\': j += 1
            elif c == '"': quote = False
        elif c == '"': quote = True
        elif s.startswith('//', j):
            j = s.find('\n', j)
            if j < 0: return len(s)
        elif c == '{': d += 1
        elif c == '}':
            d -= 1
            if d == 0: return j
        j += 1
    return len(s)
# which views hold something to tap
bodies = {}
for f, s in files.items():
    for m in re.finditer(r'\bstruct (\w+)[^{\n]*: [^{\n]*View[^{\n]*\{', s):
        bodies[m.group(1)] = s[m.end() - 1: closing(s, m.end() - 1)]
tap = re.compile(r'\b(Button|Menu|Toggle|Picker|DatePicker|TextField|Stepper|NavigationLink|PhotosPicker|ShareLink|Link)\b\s*[({]')
holds = {n for n, b in bodies.items() if tap.search(b)}
# Every word that is called or opened in a body, read once: asking for each view by itself took over a minute.
called = {n: set(re.findall(r'\b(\w+)\s*[({]', b)) for n, b in bodies.items()}
for _ in range(4):
    holds |= {n for n in bodies if called[n] & holds}
found = 0
for f, s in files.items():
    for m in re.finditer(r'\b(NavigationLink|Button)\b\s*(\([^\n]*?\))?\s*\{', s):
        end = closing(s, m.end() - 1)
        rest = s[end + 1: end + 12]
        lab = re.match(r'\s*label:\s*\{', s[end + 1: end + 60])
        if not lab: continue
        a = end + 1 + lab.end() - 1; b = closing(s, a); label = s[a:b]
        hit = set(x.group(1) for x in tap.finditer(label)) | (holds & set(re.findall(r'\b(\w+)\s*\(', label)))
        if hit:
            found += 1
            print(os.path.basename(f), s.count('\n', 0, m.start()) + 1, m.group(1), sorted(hit))
print(len(holds), 'views hold something to tap;', found, 'nested')
