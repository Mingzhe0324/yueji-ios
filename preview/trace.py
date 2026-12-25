"""The main thread's call tree from an xctrace Time Profiler export, cut down to what takes time: python3 trace.py FILE.xml"""
import sys, xml.etree.ElementTree as ET
from collections import defaultdict
root = ET.parse(sys.argv[1]).getroot()
seen = {}
def real(e):
    if e is None: return None
    if 'ref' in e.attrib: return seen.get((e.tag, e.attrib['ref']), e)
    return e
for e in root.iter():
    if 'id' in e.attrib: seen[(e.tag, e.attrib['id'])] = e
tree, rows, main = {}, 0, 0
def node(): return [0, {}]
top = node()
for row in root.iter('row'):
    rows += 1
    thread = real(row.find('thread'))
    if thread is None or 'Main Thread' not in thread.attrib.get('fmt', ''): continue
    stack = real(row.find('backtrace')) if row.find('backtrace') is not None else real(row.find('tagged-backtrace'))
    if stack is None: continue
    if stack.tag == 'tagged-backtrace': stack = real(stack.find('backtrace'))
    if stack is None: continue
    main += 1; at = top; at[0] += 1
    for frame in reversed([real(f) for f in stack.findall('frame')]):
        at = at[1].setdefault(frame.attrib.get('name', '?'), node()); at[0] += 1
print(rows, 'samples,', main, 'on the main thread')
def show(at, depth):
    for name, child in sorted(at[1].items(), key=lambda kv: -kv[1][0]):
        if child[0] < 12: continue
        print(f"{depth:3d} {child[0]:6d} {name[:170]}"); show(child, depth + 1)
sys.setrecursionlimit(10000); show(top, 0)
