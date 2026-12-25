"""Builds the app on GitHub's Mac from the files as they are now and takes the pictures or runs the tests in plan.sh.
Your branch, index and files stay untouched.
Usage: python3 handover/preview/push_preview.py plan.sh "message" [driver.swift] [--b] [--dry]
Pictures arrive on claude/design-preview-shots (or -shots-b with --b): see wait_shots.sh."""
import os, subprocess, sys, tempfile
from pathlib import Path
HERE = Path(__file__).resolve().parent
REPO = HERE.parent / os.environ.get('YUEJI_TREE', 'tree')
args = [a for a in sys.argv[1:] if not a.startswith('--')]
plan, message = Path(args[0]), args[1]
# Four lanes: a (none), --b, and the two of the cloud, --c and --d, for when the cloud isn't using them.
LANE = next((x for x in 'bcd' if '--' + x in sys.argv), 'a')
BRANCH = {'a': 'design-preview', 'b': 'design-preview-b', 'c': 'claude/design-preview', 'd': 'claude/design-preview-b'}[LANE]
INDEX = HERE / (LANE + '.index')
env = dict(os.environ, GIT_INDEX_FILE=str(INDEX))
def git(*args, data=None):
    r = subprocess.run(['git', *args], cwd=REPO, env=env, input=data, capture_output=True)
    if r.returncode: sys.exit('git ' + ' '.join(args) + '\n' + r.stderr.decode(errors='replace'))
    return r.stdout.decode(errors='replace').strip()
INDEX.unlink(missing_ok=True)
git('read-tree', 'HEAD')
git('add', '-A')
for name in git('ls-files', '.github/workflows', 'handover').splitlines(): git('update-index', '--force-remove', name)
def put(path, data, mode='100644'):
    blob = git('hash-object', '-w', '--no-filters', '--stdin', data=data)
    git('update-index', '--add', '--cacheinfo', f'{mode},{blob},{path}')
def lf(path): return path.read_bytes().replace(b'\r\n', b'\n')
put('.github/workflows/design-preview.yml', lf(HERE / 'design-preview.yml'))
for name in ('run.sh', 'publish.sh', 'sheet.swift', 'tree.py', 'trace.py'): put('preview/' + name, lf(HERE / name), '100755' if name.endswith('.sh') else '100644')
put('preview/plan.sh', lf(plan))
if (HERE / 'lab.swift').exists(): put('preview/lab.swift', lf(HERE / 'lab.swift'))
def patch(path, pairs, tail=b''):
    text = lf(REPO / path)
    for old, new in pairs:
        old, new = old.encode(), new.encode()
        assert text.count(old) == 1, (path, old, text.count(old))
        text = text.replace(old, new)
    put(path, text + tail)
driver = lf(Path(args[2]) if len(args) > 2 else HERE / 'driver.swift')
patch('YueJi/YueJiApp.swift', [('WindowGroup { CloudEntryView()', 'WindowGroup { PreviewDriverRoot { CloudEntryView() }')], driver)
patch('YueJi/Views.swift', [
    # The stopwatch changes the tab from inside the app.
    ('}.tint(ink).modifier(YueJiTabBarMotion())\n', '}.tint(ink).modifier(YueJiTabBarMotion())\n            .onReceive(NotificationCenter.default.publisher(for: Notification.Name("speedTab"))) { note in if let tab = note.object as? Int { selectedTab = tab } }\n'),
    ('@State private var selectedTab = 0', '@State private var selectedTab = UserDefaults.standard.integer(forKey: "previewTab")'),
    ('animateChanges && !reduceMotion && active && phase == .active && !ProcessInfo.processInfo.isLowPowerModeEnabled\n', 'animateChanges && !reduceMotion && active && phase == .active && !ProcessInfo.processInfo.isLowPowerModeEnabled && !UserDefaults.standard.bool(forKey: "previewStill")\n')])
# The helper's own switch for continuous motion, which would keep the UI test waiting for the app to settle.
STILL = ' && !UserDefaults.standard.bool(forKey: "previewStill")'
patch('YueJi/VisualDetails.swift', [('visible && scenePhase == .active && playful && !reduceMotion }', 'visible && scenePhase == .active && playful && !reduceMotion' + STILL + ' }')])
# A fuller month with real times of day.
patch('YueJi/GuideViews.swift', [
    ('func day(_ back: Int) -> Date { calendar.date(byAdding: .day, value: -back, to: today) ?? today }',
     'func day(_ back: Int) -> Date { calendar.date(byAdding: .minute, value: PreviewExtras.minutes(back), to: calendar.date(byAdding: .day, value: -back, to: today) ?? today) ?? today }'),
    ('category: "lifestyle", cents: 8990, date: day(18), title: "Shopee", expenseID: "tour-e6")]\n        return ledger', 'category: "lifestyle", cents: 8990, date: day(18), title: "Shopee", expenseID: "tour-e6")]\n        PreviewExtras.accounts(&ledger, day)\n        return ledger'),
    ('        var ledger = Ledger(expenses: expenses)\n        ledger.budgets[monthKey(today)] = 150_000', '        expenses += PreviewExtras.expenses(day)\n        var ledger = Ledger(expenses: expenses)\n        ledger.budgets[monthKey(today)] = 150_000')])
# The sample always shows this month; the motion walk needs the month to change.
patch('YueJi/DashboardViews.swift', [('private var month: Date { model.isPreview ? Date() : ShownMonth', 'private var month: Date { ShownMonth')])
patch('YueJi/LedgerViews.swift', [('get { model.isPreview ? Date() : ShownMonth', 'get { ShownMonth')])
patch('YueJiUITests/UserWalkthroughTests.swift', [], lf(HERE / 'motion.swift'))
# From 1.95.0: the app tells the recorder when a motion begins, plays it slowly with -previewSlow N, and can be held
# at an angle with -previewTiltX and -previewTiltY.
if (REPO / 'YueJi/MoonMotion.swift').exists():
    S = ' * PreviewMarks.slow'
    patch('YueJi/MoonMotion.swift', [
        ('static let flight: Double = 0.86', 'static let flight: Double = 0.86' + S),
        ('static let starFlight: Double = 0.66', 'static let starFlight: Double = 0.66' + S),
        ('                withAnimation(.smooth(duration: Self.flight, extraBounce: 0.06)) { moonAlong = 1 }\n', '                PreviewMarks.mark("appMoon"); withAnimation(.smooth(duration: Self.flight, extraBounce: 0.06)) { moonAlong = 1 }\n'),
        ('        starGoal = goal\n', '        starGoal = goal; PreviewMarks.mark("appStar")\n'),
        ('        guard starGoal == nil, !moonFlying, let goal', '        PreviewMarks.note("save on tab \\(tab), total at \\(String(describing: frame(of: .total(tab)))), moon flying \\(moonFlying)")\n        guard starGoal == nil, !moonFlying, let goal'),
        ('withAnimation(.linear(duration: 0.75)) { spread = 0.9995 }', 'withAnimation(.linear(duration: 0.75' + S + ')) { spread = 0.9995 }'),
        ('try? await Task.sleep(for: .milliseconds(800))', 'try? await Task.sleep(for: .milliseconds(Int(800' + S + ')))'),
        ('withAnimation(.easeInOut(duration: 0.95)) { light = 1.39 }', 'withAnimation(.easeInOut(duration: 0.95' + S + ')) { light = 1.39 }'),
        ('try? await Task.sleep(for: .milliseconds(1000))', 'try? await Task.sleep(for: .milliseconds(Int(1000' + S + ')))'),
        ('withAnimation(.spring(duration: 0.62, bounce: 0.2).delay(wait)) { drawn = true }', 'if after < 0.06 { PreviewMarks.mark("appCards") }; withAnimation(.spring(duration: 0.62' + S + ', bounce: 0.2).delay(wait' + S + ')) { drawn = true }'),
        ('CardGleam(beat: 1, wait: wait + 0.32)', 'CardGleam(beat: 1, wait: (wait + 0.32)' + S + ')'),
        ('nonisolated static let length: Double = 1.05', 'nonisolated static let length: Double = 1.05' + S),
        ('@Published private(set) var lean: CGPoint = .zero', '@Published private(set) var lean = CGPoint(x: UserDefaults.standard.double(forKey: "previewTiltX"), y: UserDefaults.standard.double(forKey: "previewTiltY"))'),
        ('    func follow(_ wanted: Bool) {\n', '    func follow(_ wanted: Bool) {\n        if UserDefaults.standard.object(forKey: "previewTiltX") != nil { return }\n'),
    ], lf(HERE / 'marks.swift'))
    patch('YueJi/ElegantStyle.swift', [
        ('.spring(duration: 0.5, bounce: 0.22).delay(0.08 + 0.42 *', '.spring(duration: 0.5' + S + ', bounce: 0.22).delay(0.08 + 0.42' + S + ' *'),
        ('withAnimation(.smooth(duration: 0.95).delay(0.1)) { turn = 1 }', 'PreviewMarks.mark("appRing"); withAnimation(.smooth(duration: 0.95' + S + ').delay(0.1)) { turn = 1 }')])
    patch('YueJi/LedgerViews.swift', [('get { model.isPreview ? Date() : ShownMonth', 'get { ShownMonth'),
        ('            grown = true\n', '            grown = true; PreviewMarks.mark("appDays")\n')])
    if (REPO / 'YueJi/MoonFriend.swift').exists():
        patch('YueJi/MonthMoon.swift', [('        Feedback.play(.moon)\n        let fact: MoonFact', '        PreviewMarks.mark("appTap"); Feedback.play(.moon)\n        let fact: MoonFact')])
        # From 1.99.0: the living moon, the stars that wait and today on the path also stand still for a UI test.
        patch('YueJi/MoonFriend.swift', [('!reduceMotion && !ProcessInfo.processInfo.isLowPowerModeEnabled\n', '!reduceMotion && !ProcessInfo.processInfo.isLowPowerModeEnabled' + STILL + '\n')])
        patch('YueJi/DailyStars.swift', [('let calling: Bool = waiting && state == .open && active && !reduceMotion\n', 'let calling: Bool = waiting && state == .open && active && !reduceMotion' + STILL + '\n'),
            # The card can be shown on its own.
            ('@Published private(set) var card: DayDone?', '@Published var card: DayDone?')])
        patch('YueJi/StarPath.swift', [('let moves: Bool = calling && active && !reduceMotion\n', 'let moves: Bool = calling && active && !reduceMotion' + STILL + '\n'),
            ('            // The page itself is still sliding in.\n', '            PreviewMarks.mark("appPath")\n'),
            ('            beats[filled, default: 0] += 1\n', '            PreviewMarks.mark("appJoin"); beats[filled, default: 0] += 1\n')])
        if b'@State private var progress: Double = 0' in lf(REPO / 'YueJi/InsightViews.swift'):
            patch('YueJi/InsightViews.swift', [('    @State private var index = 0\n    @State private var progress: Double = 0\n', '    @State private var index = UserDefaults.standard.integer(forKey: "previewStep")\n    @State private var progress: Double = 0\n')])
        # The first page a new person sees, as a page of its own.
        patch('YueJi/SavingsViews.swift', [('private struct SavingsGoalDetail: View {', 'struct SavingsGoalDetail: View {')])
        patch('YueJi/CloudAccount.swift', [('private struct CloudWelcomeView: View {', 'struct CloudWelcomeView: View {'),
            ('    @State private var mode: Bool? // true: create account; false: returning account\n', '    @State private var mode: Bool? = UserDefaults.standard.object(forKey: "previewMode") as? Bool\n')])
        patch('YueJi/MoonCelebration.swift', [('            // The card comes to rest first.\n', '            PreviewMarks.mark("appCard")\n'),
            ('            // One note for each star of the Dipper as it takes its place; a scale for the many of a longer run.\n', '            PreviewMarks.mark("appMilestone")\n')])
    else:
        patch('YueJi/MonthMoon.swift', [('        withAnimation(reduceMotion ? nil : YueJiMotion.content) { telling = true }\n',
            '        PreviewMarks.mark("appTap"); withAnimation(reduceMotion ? nil : YueJiMotion.content) { telling = true }\n')])
    patch('YueJi/OpeningAnimation.swift', [('                stage = .dusk\n', '                stage = .dusk; PreviewMarks.mark("appOpening")\n'),
        ('.animation(.easeInOut(duration: 0.62))', '.animation(.easeInOut(duration: 0.62' + S + '))')])
# What each bank card does and when, for testCards.
EXTRA = HERE / 'card_notes.py'
if EXTRA.exists() and (REPO / 'YueJi/MoonMotion.swift').exists(): exec(EXTRA.read_text(encoding='utf-8'))
EXTRA = HERE / 'feedback_notes.py'
if EXTRA.exists() and (REPO / 'YueJi/Feedback.swift').exists(): exec(EXTRA.read_text(encoding='utf-8'))
# Each time the story's player is made anew.
if (REPO / 'YueJi/YearStoryViews.swift').exists():
    patch('YueJi/YearStoryViews.swift', [('    private func begin() {\n', '    private func begin() {\n        PreviewMarks.note("story begins " + String(format: "%.2f", Date().timeIntervalSince1970))\n')])
tree = git('write-tree')
# On top of the lane's last commit, so no push has to be forced.
last = git('ls-remote', 'origin', 'refs/heads/' + BRANCH).split('\t')[0]
if last: git('fetch', '-q', 'origin', BRANCH)
commit = git('commit-tree', tree, '-p', last or 'HEAD', data=(message + '\n\nTemporary helper for screenshots; never merged.\n\nCo-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>\n').encode())
print(commit, tree)
if '--dry' not in sys.argv:
    r = subprocess.run(['git', 'push', 'origin', f'{commit}:refs/heads/{BRANCH}'], cwd=REPO, capture_output=True)
    print(r.stderr.decode(errors='replace')[-400:]); sys.exit(r.returncode)
