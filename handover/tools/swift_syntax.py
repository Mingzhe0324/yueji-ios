import sys, tree_sitter, tree_sitter_swift
lang = tree_sitter.Language(tree_sitter_swift.language())
parser = tree_sitter.Parser(lang)
bad = 0
for path in sys.argv[1:]:
    src = open(path, 'rb').read()
    tree = parser.parse(src)
    errs = []
    def walk(n):
        if n.type == 'ERROR' or n.is_missing:
            errs.append(n)
        for c in n.children:
            walk(c)
    walk(tree.root_node)
    for e in errs[:5]:
        line = e.start_point[0] + 1
        print(f"{path}:{line}: {'MISSING' if e.is_missing else 'ERROR'} {src.splitlines()[e.start_point[0]][:140].decode('utf-8','replace')}")
    bad += len(errs)
    # odd straight-quote lines (a real newline inside a string literal)
    for i, l in enumerate(src.decode('utf-8').splitlines(), 1):
        stripped = l.replace('\\"', '')
        if '#"' in l or '"""' in l: continue
        if stripped.count('"') % 2: print(f"{path}:{i}: odd quotes: {l.strip()[:120]}")
print("errors:", bad)
