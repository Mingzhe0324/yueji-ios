# What is heard and felt, and when, written down by the app itself (for testHear).
def notes(path, pairs):
    text = subprocess.run(['git', 'show', ':' + path], cwd=REPO, env=env, capture_output=True).stdout.decode('utf-8')
    for old, new in pairs:
        assert text.count(old) == 1, (path, old, text.count(old))
        text = text.replace(old, new)
    put(path, text.encode('utf-8'))
notes('YueJi/Feedback.swift', [
    ('    static let longest: Double = 2.6\n', '    static let longest: Double = 2.6 * PreviewMarks.slow\n'),
    ('        Task { await voice.play(cue, data: data, asked: asked, volume: volume) }\n', '        PreviewMarks.card("asked", cue.rawValue)\n        Task { await voice.play(cue, data: data, asked: asked, volume: volume) }\n'),
    ('            restLater(after: 0)\n            return\n', '            PreviewMarks.card("left out", cue.rawValue); restLater(after: 0)\n            return\n'),
    ('        guard fits(cue, asked: asked) else { restLater(after: 0); return }\n', '        guard fits(cue, asked: asked) else { PreviewMarks.card("left out, late", cue.rawValue); restLater(after: 0); return }\n'),
    ('        restLater(after: player.duration)\n', '        PreviewMarks.card(player.isPlaying ? "rings" : "SILENT", cue.rawValue)\n        restLater(after: player.duration)\n'),
    ('    static func play(_ feel: Feel) {\n        guard enabled else { return }\n', '    static func play(_ feel: Feel) {\n        guard enabled else { return }\n        PreviewMarks.card("touch", String(describing: feel))\n'),
])
notes('YueJi/MoonMotion.swift', [
    ('            landed = frame(of: .total(tab)) ?? goal\n', '            landed = frame(of: .total(tab)) ?? goal; PreviewMarks.card("SEEN star lands", "tab " + String(tab))\n'),
    ('                FeedbackSounds.shared.play(.landed); FeedbackHaptics.play(.landed)\n', '                PreviewMarks.card("SEEN moon lands", ""); FeedbackSounds.shared.play(.landed); FeedbackHaptics.play(.landed)\n'),
])
notes('YueJi/OpeningAnimation.swift', [
    ('                stage = .moonrise\n', '                stage = .moonrise; PreviewMarks.card("SEEN moon rises", "")\n'),
    ('                stage = .named\n', '                stage = .named; PreviewMarks.card("SEEN name stands", "")\n'),
])
