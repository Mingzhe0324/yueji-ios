"""Builds the app on GitHub's Mac from the files as they are now and takes the pictures or runs the tests in plan.sh.
Your branch, index and files stay untouched.
Usage: python3 handover/preview/push_preview.py plan.sh "message" [driver.swift] [--b] [--dry]
Pictures arrive on claude/design-preview-shots (or -shots-b with --b): see wait_shots.sh."""
import os, subprocess, sys, tempfile
from pathlib import Path
HERE = Path(__file__).resolve().parent
REPO = HERE.parent / os.environ.get('YUEJI_TREE', 'tree' if (HERE.parent / 'tree').exists() else '..')
REPO = REPO.resolve()
args = [a for a in sys.argv[1:] if not a.startswith('--')]
plan, message = Path(args[0]), args[1]
# Four lanes: a (none), --b, and the two of the cloud, --c and --d, for when the cloud isn't using them.
LANE = next((x for x in 'bcd' if '--' + x in sys.argv), 'a')
if REPO == HERE.parent.parent: LANE = {'a': 'c', 'b': 'd'}.get(LANE, LANE)  # run from the repository itself (the cloud): its own two lanes
BRANCH = {'a': 'design-preview', 'b': 'design-preview-b', 'c': 'claude/design-preview', 'd': 'claude/design-preview-b'}[LANE]
INDEX = Path(tempfile.gettempdir()) / ('yueji-' + LANE + '.index')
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
tree = git('write-tree')
# On top of the lane's last commit, so no push has to be forced.
last = git('ls-remote', 'origin', 'refs/heads/' + BRANCH).split('\t')[0]
if last: git('fetch', '-q', 'origin', BRANCH)
commit = git('commit-tree', tree, '-p', last or 'HEAD', data=(message + '\n\nTemporary helper for screenshots; never merged.\n\nCo-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>\n').encode())
print(commit, tree)
if '--dry' not in sys.argv:
    r = subprocess.run(['git', 'push', 'origin', f'{commit}:refs/heads/{BRANCH}'], cwd=REPO, capture_output=True)
    print(r.stderr.decode(errors='replace')[-400:]); sys.exit(r.returncode)
