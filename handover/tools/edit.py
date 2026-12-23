"""Exact-text edits that keep each file's line endings. Run from the repository.
    PYTHONPATH=handover/tools python3 my_edits.py
    from edit import change; change('YueJi/X.swift', (old, new), ...)   # each old text must occur exactly once"""
import subprocess
from pathlib import Path
ROOT = Path(subprocess.check_output(['git', 'rev-parse', '--show-toplevel'], text=True).strip())
def change(path, *pairs):
    p = ROOT / path
    raw = p.read_bytes(); crlf = b'\r\n' in raw
    t = raw.decode('utf-8').replace('\r\n', '\n')
    for i, (old, new) in enumerate(pairs):
        n = t.count(old)
        assert n == 1, f'{path} edit {i}: found {n} times: {old[:90]!r}'
        t = t.replace(old, new)
    p.write_bytes((t.replace('\n', '\r\n') if crlf else t).encode('utf-8'))
    print(path, len(pairs), 'edits')
