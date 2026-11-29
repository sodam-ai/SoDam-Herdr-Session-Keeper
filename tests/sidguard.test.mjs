// 기록 파일의 대화 ID 가 UUID 가 아니면 실행 명령에 넣지 않는다. 실제 실행은 없다: Herdr 앱 경로를 없는 파일로 바꾼다.
process.env.KEEPER_APP_EXE = 'Z:/no-such-folder/herdr-app.exe';
delete process.env.SESS_RESUME_TEMPLATE;
import { mkdtempSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
const { keeperIndex, missingStubs } = await import('../lib/keeper.mjs');
const { restoreRow } = await import('../lib/restore.mjs');

let pass = 0, fail = 0;
const ok = (name, cond, detail = '') => { cond ? pass++ : fail++; console.log(`${cond ? 'PASS' : 'FAIL'}  ${name}${cond ? '' : '  <-- ' + detail}`); };
const GOOD = '00000000-0000-4000-8000-000000000001';
const BAD = [
  'abcdef00; Write-Output INJECTED',
  'abcdef01 | Write-Output INJECTED',
  `${GOOD}; Write-Output INJECTED`,
  `${GOOD}\nWrite-Output INJECTED`,
  'abcdef02$(Write-Output INJECTED)',
  '--dangerously-bypass-approvals-and-sandbox',
];
const dir = mkdtempSync(join(tmpdir(), 'sidguard-'));
const mapFile = join(dir, 'session-map.json');
writeFileSync(mapFile, JSON.stringify(Object.fromEntries(BAD.map((sid, i) => [`t${i}`, { addr: `t${i}`, sid, tool: 'codex', orphan: true, cwd: dir, seen: '2000-01-01T00:00:00' }]))));
const rows = missingStubs([], keeperIndex(mapFile));
ok('준비: 오염된 기록이 목록 행까지 들어온다', rows.length === BAD.length, `rows=${rows.length}`);
for (const [i, r] of rows.entries()) {
  const res = restoreRow(r);
  ok(`오염 ID #${i + 1} (Codex): 열기 거부`, res.ok === false && res.code === 'BAD_SID', `code=${res.code}`);
}
const claude = restoreRow({ ai: 'Claude Code', sid: BAD[0], live: false, cwd: dir, mtimeMs: 0, folder: '' });
ok('오염 ID (Claude): 열기 거부', claude.ok === false && claude.code === 'BAD_SID', `code=${claude.code}`);
for (const sid of [GOOD, GOOD.toUpperCase()]) {
  const res = restoreRow({ ai: 'Codex', sid, live: false, cwd: dir, mtimeMs: 0, folder: '' });
  ok('정상 UUID(대·소문자)는 전과 같이 열기 단계까지 간다(없는 앱 경로라 NO_APP)', res.code === 'NO_APP', `code=${res.code}`);
}
console.log(`\n합계: PASS ${pass} / FAIL ${fail}`);
process.exit(fail ? 1 : 0);
