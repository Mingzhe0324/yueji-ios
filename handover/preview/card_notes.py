# Adds the notes to the file as the lane already has it (after the patches above).
text = subprocess.run(['git', 'show', ':YueJi/MoonMotion.swift'], cwd=REPO, env=env, capture_output=True).stdout.decode('utf-8')
def note(old, new):
    global text
    assert text.count(old) == 1, (old, text.count(old))
    text = text.replace(old, new)
if 'over || Self.seen.contains(id)' in text:
    note('        _drawn = State(initialValue: over || Self.seen.contains(id) || ElegantMotion.allowed(YueJiMotion.tone) == nil)\n',
         '        _drawn = State(initialValue: over || Self.seen.contains(id) || ElegantMotion.allowed(YueJiMotion.tone) == nil)\n        PreviewMarks.card(over || Self.seen.contains(id) ? "made, already up" : "made, waiting", id)\n')
    note('                Self.seen.insert(id)\n', '                Self.seen.insert(id); PreviewMarks.card("in view", id)\n')
    note('{ drawn = true }\n                try? await Task.sleep(for: .milliseconds(320))', '{ drawn = true }; PreviewMarks.card("comes up", id)\n                try? await Task.sleep(for: .milliseconds(320))')
if 'Entrance.cards.missed(after)' in text:
    note('            .onAppear { if !drawn && Entrance.cards.missed(after) { drawn = true } }\n',
         '            .onAppear { if !drawn && Entrance.cards.missed(after) { drawn = true; PreviewMarks.card("simply there", String(Int(((after - 0.05) / 0.04).rounded()))) } }\n')
    note('                guard let wait = Entrance.cards.wait(after) else { drawn = true; return }\n',
         '                guard let wait = Entrance.cards.wait(after) else { drawn = true; return }\n                PreviewMarks.card("in view, comes up in " + String(Int(wait * 1000)) + " ms", String(Int(((after - 0.05) / 0.04).rounded())))\n')
put('YueJi/MoonMotion.swift', text.encode('utf-8'))
