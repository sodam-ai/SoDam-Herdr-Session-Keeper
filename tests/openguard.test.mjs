// 실행 여부 조회가 실패하면 Codex 대화를 열지 않는다(중복 열림 방지). 실제 Herdr 탭은 열지 않는다: 앱 경로를 없는 파일로 바꾼다.
process.env.KEEPER_APP_EXE = 'Z:/no-such-folder/herdr-app.exe';
delete process.env.SESSIONS_NO_HERDR;
delete process.env.SESS_RESUME_TEMPLATE;
import { readFileSync } from 'node:fs';
const procs = await import('../lib/procs.mjs');
const join_ = await import('../lib/join.mjs');
const { restoreRow } = await import('../lib/restore.mjs');

let pass = 0, fail = 0;
const ok = (name, cond, detail = '') => { cond ? pass++ : fail++; console.log(`${cond ? 'PASS' : 'FAIL'}  ${name}${cond ? '' : '  <-- ' + detail}`); };
const SID = '00000000-0000-4000-8000-000000000001';
const codex = (extra = {}) => ({ ai: 'Codex', sid: SID, short: '00000000', live: false, mtimeMs: 0, cwd: process.cwd(), folder: 'x', where: '', addr: '', ...extra });

const timedOut = await procs.codexResumeSnapshot(1);
ok('명령줄 조회가 시간 초과면 실패 표시가 남는다', timedOut.failed === true, `failed=${timedOut.failed}`);
const fine = await procs.codexResumeSnapshot(60000);
ok('명령줄 조회가 성공하면 실패 표시가 없다', !fine.failed, `failed=${fine.failed}`);
const noProcs = await procs.processSnapshot(1);
ok('프로그램 목록 조회가 모두 실패하면 실패 표시가 남는다', noProcs.failed === true, `failed=${noProcs.failed} size=${noProcs.size}`);

const mark = join_.markCodexUnknown;
ok('실패 표시를 붙이는 함수가 있다', typeof mark === 'function');
if (typeof mark === 'function') {
  const rows = [codex(), codex({ live: true }), { ai: 'Claude Code', live: false }];
  const bad = Object.assign(new Map(), { failed: true });
  const good = new Map([[1, 'a']]);
  for (const [label, r, p] of [['명령줄 조회 실패', bad, good], ['프로그램 목록 실패', new Map(), bad]]) {
    const out = mark(rows, r, p);
    ok(`${label}: 꺼진 것으로 보이는 Codex 행에만 "확인 못 함"`, out[0].liveUnknown === true && !out[1].liveUnknown && !out[2].liveUnknown, JSON.stringify(out.map((x) => !!x.liveUnknown)));
  }
  ok('조회가 정상(결과 0개 포함)이면 아무 표시도 없다', mark(rows, new Map(), good).every((x) => !x.liveUnknown));
  ok('원래 행을 바꾸지 않는다', rows.every((x) => !('liveUnknown' in x)));
}

const r1 = restoreRow(codex({ liveUnknown: true }));
ok('확인 못 한 Codex 대화는 열지 않는다', r1.ok === false && r1.code === 'LIVE_UNKNOWN', `code=${r1.code}`);
const r2 = restoreRow(codex());
ok('조회가 정상이면 전과 같이 열기 단계까지 간다(없는 앱 경로라 NO_APP)', r2.code === 'NO_APP', `code=${r2.code}`);
const r3 = restoreRow(codex({ live: true }));
ok('실행 중으로 확인되면 전과 같이 거부', r3.code === 'ALREADY_RUNNING', `code=${r3.code}`);
const src = readFileSync(new URL('../sessions.mjs', import.meta.url), 'utf8');
ok('목록 도구가 조회 결과에 표시 함수를 적용한다', /markCodexUnknown\(/.test(src));

console.log(`\n합계: PASS ${pass} / FAIL ${fail}`);
process.exit(fail ? 1 : 0);
