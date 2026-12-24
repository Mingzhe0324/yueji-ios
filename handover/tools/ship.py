"""Ships the finished batch: one commit on top of ios-money-parking holding this branch's files without handover/.
Usage (everything committed, checks and the lane's tests passed): python3 handover/tools/ship.py "Message (1.84.0)" """
import subprocess, sys, os, tempfile
def git(*a, env=None, ok=False):
    r = subprocess.run(['git', *a], capture_output=True, text=True, encoding='utf-8', errors='replace', env=env)
    if r.returncode and not ok: sys.exit('git ' + ' '.join(a) + '\n' + r.stderr)
    return r.stdout.strip() if not ok else r
os.chdir(git('rev-parse', '--show-toplevel'))
if git('status', '--porcelain'): sys.exit('Commit everything first.')
git('fetch', 'origin', 'ios-money-parking'); base = git('rev-parse', 'FETCH_HEAD')
if git('merge-base', '--is-ancestor', base, 'HEAD', ok=True).returncode: sys.exit('ios-money-parking has newer commits: merge FETCH_HEAD into this branch, check again, then ship.')
index = tempfile.mktemp(); env = dict(os.environ, GIT_INDEX_FILE=index)
git('read-tree', 'HEAD', env=env); git('rm', '-r', '-q', '--cached', 'handover', env=env)
tree = git('write-tree', env=env); os.remove(index)
message = sys.argv[1] + '\n\nCo-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>\n'
commit = git('commit-tree', tree, '-p', base, '-m', message); print('commit', commit)
r = git('push', 'origin', commit + ':refs/heads/ios-money-parking', ok=True); print(r.stderr[-600:])
if r.returncode:
    print('Refused. Leaving the batch on claude/design-ready instead, where the full build also runs. Say so in the report.')
    r = git('push', 'origin', commit + ':refs/heads/claude/design-ready', ok=True); print(r.stderr[-600:])
    if r.returncode: sys.exit('Both pushes were refused.')
git('merge', '--no-ff', '-m', 'Merge the shipped batch [skip ci]', '-m', 'Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>', commit); print('merged back; push this branch now')
