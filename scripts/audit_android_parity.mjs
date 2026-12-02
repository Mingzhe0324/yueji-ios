import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const output = path.join(root, 'android/ios-view-parity.json');
const old = fs.existsSync(output) ? JSON.parse(fs.readFileSync(output, 'utf8')) : { views: [] };
const known = new Map(old.views.map(row => [row.id, row]));
const views = [];
for (const file of fs.readdirSync(path.join(root, 'YueJi')).filter(name => name.endsWith('.swift')).sort()) {
  const source = fs.readFileSync(path.join(root, 'YueJi', file), 'utf8');
  // View helpers are deliberately included: they also contain interactions and visual states.
  for (const match of source.matchAll(/^\s*(?:(?:private|fileprivate|public|internal)\s+)?struct\s+(\w+)(?:<[^\n]+>)?\s*:\s*View\s*\{/gm)) {
    const id = `${file}:${match[1]}`;
    views.push(known.get(id) ?? { id, android: [], behavior: 'unreviewed', design: 'unreviewed', evidence: [] });
  }
}
const stale = old.views.filter(row => !views.some(view => view.id === row.id));
if (stale.length) throw new Error(`Review removed/renamed iOS views before proceeding: ${stale.map(row => row.id).join(', ')}`);
const allowed = new Set(['unreviewed', 'missing', 'partial', 'verified', 'platform-specific']);
for (const row of views) {
  if (!allowed.has(row.behavior) || !allowed.has(row.design)) throw new Error(`Invalid status: ${row.id}`);
  for (const target of row.android) if (!target.startsWith('android/') || !fs.existsSync(path.join(root, target))) throw new Error(`Missing Android mapping: ${target}`);
  if ([row.behavior, row.design].includes('verified') && (!row.android.length || !row.evidence.length)) throw new Error(`Verification needs implementation and evidence: ${row.id}`);
  if ([row.behavior, row.design].includes('platform-specific') && !row.evidence.length) throw new Error(`Platform difference needs explanation: ${row.id}`);
}
const result = { schema: 1, scope: 'All detected SwiftUI View structs, including reusable components; this is not a functional-completion percentage.', views };
if (process.argv.includes('--write')) fs.writeFileSync(output, JSON.stringify(result, null, 2) + '\n');
else if (JSON.stringify(old) !== JSON.stringify(result)) throw new Error('iOS view inventory changed. Run with --write and review new entries.');
const unresolved = views.filter(row => !['verified','platform-specific'].includes(row.behavior) || !['verified','platform-specific'].includes(row.design));
console.log(`${views.length} iOS views/components inventoried; ${unresolved.length} still need complete behavior/design verification.`);
if (process.argv.includes('--require-complete') && unresolved.length) process.exitCode = 1;
