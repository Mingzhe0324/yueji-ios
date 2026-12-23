"""Flags added lines that use a type or function declared private/fileprivate in another Swift file.

Usage: python private_scan.py <base-ref>   (run from the repo root; new untracked files need `git add -N`)
"""
import re, subprocess, sys
from pathlib import Path

base = sys.argv[1] if len(sys.argv) > 1 else 'HEAD'
decl = re.compile(r'\b(?:private|fileprivate)\s+(?:static\s+|final\s+|@MainActor\s+)*(?:struct|enum|class|actor|func|var|let|typealias|protocol)\s+([A-Za-z_][A-Za-z0-9_]*)')
private_names = {}
for folder in ('YueJi', 'YueJiWidgets', 'YueJiTests', 'YueJiUITests'):
    for path in Path(folder).glob('*.swift'):
        for name in decl.findall(path.read_text(encoding='utf-8')):
            # Lower-case members (vars, funcs) are often reused names; only types matter across files.
            if name[0].isupper():
                private_names.setdefault(name, set()).add(path.as_posix())
diff = subprocess.run(['git', 'diff', '-U0', base, '--', '*.swift', ':!handover'], capture_output=True, text=True, encoding='utf-8').stdout
current, problems = None, []
for line in diff.splitlines():
    if line.startswith('+++ '):
        current = line[6:] if line.startswith('+++ b/') else None
        continue
    if not current or not line.startswith('+') or line.startswith('+++'):
        continue
    for name, owners in private_names.items():
        if current not in owners and re.search(r'\b' + re.escape(name) + r'\b', line):
            problems.append(f'{current}: uses {name} (private in {", ".join(sorted(owners))}): {line[1:].strip()[:120]}')
print('\n'.join(problems) if problems else 'private scan: no cross-file uses of private types')
