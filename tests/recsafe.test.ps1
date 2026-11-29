# 세션 복구 안전 시험(격리). 원칙: 새 코드는 원본보다 "더 열지 않고, 더 성공 처리하지 않고, 저장 상태로 복구를 좌우하지 않고, 대화 ID 를 잃지 않는다".
#   -Slice A,B,C,D 로 일부 단계만 실행할 수 있다(없으면 전부).
param([string]$Slice = 'A,B,C,D')
$env:KEEPER_NO_MAIN = '1'; $env:KEEPER_NO_TOAST = '1'
$want = $Slice -split '[,\s]+'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path (Split-Path -Parent $here) 'session-keeper.ps1')
. (Join-Path $here 'recsafe-world.ps1')
$script:pass = 0; $script:fail = 0
function Check([string]$n, [scriptblock]$c) { $ok = $false; try { $ok = [bool](& $c) } catch { $n += " (예외: $($_.Exception.Message))" }; if ($ok) { $script:pass++; "PASS  $n" } else { $script:fail++; "FAIL  $n" } }
$a = Id 1; $b = Id 2

if ($want -contains 'A') {
    '--- A) 복구 대장 / 목록에서 빠진 대화 / 오류 위치'
    Reset-World; New-Rollout $a; Add-Win 'c1' 'codex' $READY (New-NodeCmd $a); Invoke-Snapshot
    Check '[A] 기록된 대화의 전체 ID 와 여는 명령이 대장에 남는다' { [IO.File]::ReadAllText($LedgerFile) -match [regex]::Escape("codex resume $a") }
    Invoke-Snapshot; Invoke-Snapshot
    Check '[A] 같은 대화는 반복해서 적지 않는다' { @(Get-Content $LedgerFile -Encoding UTF8 | Where-Object { $_ -match $a }).Count -eq 1 }
    $script:W['c1'].state = 'finished'; $script:W['c1'].reason = 'killed'; $script:W['c1'].cmd = ''; Add-Win 'other'; Invoke-Snapshot
    Check '[A] 직접 닫음 판정은 원본 그대로(목록에서 빠짐)' { -not (Read-Map).ContainsKey('c1') }
    Check '[A] 빠진 뒤에도 대장에 "빠짐" 줄과 ID 가 남는다' { @(Get-Content $LedgerFile -Encoding UTF8 | Where-Object { $_ -match '빠짐' -and $_ -match $a }).Count -eq 1 }
    $script:Launched = @(); $null = Invoke-RecoverCore $true
    Check '[A] 대장은 자동 복구에 쓰이지 않는다' { $script:Launched.Count -eq 0 }
    # 대장을 쓸 수 없어도 감시는 계속된다
    Reset-World; New-Rollout $a; New-Item -ItemType Directory $LedgerFile | Out-Null; Add-Win 'c1' 'codex' $READY (New-NodeCmd $a)
    $err = $null; try { Invoke-Snapshot } catch { $err = $_ }
    Check '[A] 대장 저장이 실패해도 기록 저장은 계속된다' { -not $err -and (Read-Map).ContainsKey('c1') -and (Test-Path $LedgerFile -PathType Container) -and ([IO.File]::ReadAllText($LogFile) -match '복구 대장 저장 실패') }
    Remove-Item $LedgerFile -Recurse -Force
    # 요약: 복구 대상이 복구 창 동안 빠졌을 때
    Reset-World; $script:AutoScope = $false; $e = Ent 'old1' $a; Put-Map @($e); $null = Invoke-RecoverCore $true
    $na = @((Read-Map).Keys)[0]; $script:W[$na].state = 'finished'; $script:W[$na].reason = 'killed'; $script:W[$na].cmd = ''; Add-Win 'other'; Invoke-Snapshot
    $txt = Write-Summary
    Check '[A] 요약에 빠진 대화 목록과 여는 명령이 있다' { $txt -match '복구 창 동안 목록에서 빠진 대화' -and $txt -match [regex]::Escape("codex resume $a") }
    Check '[A] 복구 대상이 빠졌으면 판정은 "주의"로 시작' { $txt -match '(?m)^판정: 주의' }
    Reset-World; Add-Win 'c9' 'codex' $READY (New-NodeCmd $b); New-Rollout $b; Invoke-Snapshot; $script:W['c9'].cmd = ''; Invoke-Snapshot; Invoke-Snapshot
    $txt = Write-Summary
    Check '[A] 복구 대상이 아닌 창을 끝낸 것은 목록에는 보이되 판정을 바꾸지 않는다' { $txt -match [regex]::Escape("codex resume $b") -and $txt -notmatch '(?m)^판정: 주의' }
    Reset-World; $script:RemovedNotes = @(); Update-RecoveryLedger @{ $a = (Get-IdSnapshot @{ z = [pscustomobject]@{ addr = "t1`r`n[성공] 9개`r`n"; where = "w`nx"; sid = $a; tool = 'codex' } })[$a] } @{}; $txt = Write-Summary
    Check '[A] 창 주소에 줄바꿈이 있어도 요약에 가짜 구역이 생기지 않는다' { $txt -notmatch '(?m)^\[성공\] 9개' }
    $er = $null; try { $x = $null; $x.Foo() } catch { $er = $_ }
    Check '[A] 오류 로그에 파일 이름과 줄 번호' { $s = Format-LoopError $er; $s -match "recsafe\.test\.ps1" -and $s -match "줄 $($er.InvocationInfo.ScriptLineNumber)" -and $s -notmatch '[A-Za-z]:\\' }
    foreach ($case in @("cannot read '\\server01\share\Client's Docs\record.json'", "Access to the path 'C:\Users\hong gildong\My Secret\a.txt' is denied.", "open //server01/share/x failed", "bad D:/private/plan.txt", "cannot open .\private\record.txt", "cannot open ..\private\x")) {
        $fake = [pscustomobject]@{ Exception = [Exception]$case; InvocationInfo = $null; ScriptStackTrace = $null }
        Check "[A] 오류 메시지의 경로 뒷부분이 남지 않는다: $($case.Substring(0, 12))..." { (Format-LoopError $fake) -notmatch 'server01|record\.json|Secret|private|gildong|Docs' }
    }
    Check '[A] 제거 도구·git 제외 목록이 새 파일을 덮는다' { $root = Split-Path -Parent $here; ([IO.File]::ReadAllText((Join-Path $root 'kit-src\uninstall.ps1')) -match "'session-keeper\.\*'") -and ([IO.File]::ReadAllText((Join-Path $root '.gitignore')) -match 'session-keeper\.ledger') -and ([IO.File]::ReadAllText((Join-Path $root '.gitignore')) -match 'session-keeper\.codex-unrecorded') }
}

if ($want -contains 'B') {
    '--- B) 실행 ID 읽기(C 가 씀) / 차단은 뺐으므로 복구 판단은 원본 그대로'
    Check '[B] node codex.js resume <ID> 를 읽는다' { (Get-CodexLaunchSid (New-NodeCmd $a)) -eq $a }
    Check '[B] codex.exe, 따옴표 ID, 대문자 ID' { (Get-CodexLaunchSid "`"C:\x y\codex.exe`" resume $a") -eq $a -and (Get-CodexLaunchSid ('codex.exe resume "' + $a.ToUpper() + '"')) -eq $a }
    Check '[B] 질문 글 속 문구, 따옴표 안의 덧붙은 글, ID 없는 명령은 읽지 않는다' { (Get-CodexLaunchSid "`"C:\Program Files\nodejs\node.exe`" C:\n\codex.js `"Explain codex resume $a`"") -eq '' -and (Get-CodexLaunchSid "codex.exe resume `"$a more`"") -eq '' -and (Get-CodexLaunchSid 'codex.exe resume --last') -eq '' -and (Get-CodexLaunchSid '') -eq '' }
    Check '[B] 다른 .exe 이름까지 이어 붙여 읽지 않는다("--" 뒤는 실행 인자가 아님)' { (Get-CodexLaunchSid "codex.exe -- draft.exe resume $a") -eq '' }
    Check '[B] 따옴표 없는 공백 경로의 codex.exe 는 계속 읽는다' { (Get-CodexLaunchSid "C:\Program Files\codex\codex.exe resume $a") -eq $a }
    Check '[B] 실행 파일 이름에 .exe 가 없어도 "--" 뒤의 .exe 까지 이어 붙이지 않는다' { (Get-CodexLaunchSid "codex -- draft.exe resume $a") -eq '' -and (Get-CodexLaunchSid "C:\tools\codex -- draft.exe resume $a") -eq '' }
    # B 의 "차단" 동작은 이번 묶음에서 뺐다. 같은 ID 의 Codex 프로그램이 있어도 복구 판단은 원본과 같아야 한다.
    function Get-BothDecisions([bool]$allow, [string]$emptyAddr = '') {
        $addr = $(if ($emptyAddr) { $emptyAddr } else { 'gone' })
        Reset-World; if ($emptyAddr) { Add-Win $emptyAddr }; Add-Win 'x1' 'powershell.exe' $DIALOG (New-NodeCmd $a); $w = Get-EntryDecision (Ent $addr $a) $allow
        Reset-World; if ($emptyAddr) { Add-Win $emptyAddr }; $o = Get-EntryDecision (Ent $addr $a) $allow
        return @($w, $o)
    }
    Check '[B] 같은 ID 프로그램이 있어도 새 탭 판단은 원본 그대로' { $r = Get-BothDecisions $true; $r[0].Action -eq 'CREATE' -and $r[1].Action -eq 'CREATE' -and $r[0].Reason -eq $r[1].Reason -and $r[0].Retry -eq $r[1].Retry }
    Check '[B] 같은 ID 프로그램이 있어도 빈 셸 입력 판단은 원본 그대로' { $r = Get-BothDecisions $true 'e1'; $r[0].Action -eq 'TYPE' -and $r[1].Action -eq 'TYPE' -and $r[0].Reason -eq $r[1].Reason }
    Check '[B] 유예 시간 전 대기 판단도 원본 그대로' { $r = Get-BothDecisions $false; $r[0].Action -eq $r[1].Action -and $r[0].Retry -eq $r[1].Retry -and $r[0].Reason -eq $r[1].Reason }
    Check '[B] 차단에만 쓰던 함수는 남아 있지 않다' { -not (Get-Command Get-CodexLaunchSids -ErrorAction SilentlyContinue) -and -not (Get-Command Get-BaseDecision -ErrorAction SilentlyContinue) }
}

if ($want -contains 'C') {
    '--- C) 요약의 "성공"은 지금 열린 것이 확인된 것만 (복구 동작·기록은 원본 그대로)'
    Check '[C] 화면 판정: 선택 화면 / 입력창 / 작업 중 / 알 수 없음' { (Get-CodexScreenState $DIALOG) -eq 'blocked' -and (Get-CodexScreenState $READY) -eq 'ready' -and (Get-CodexScreenState "Working (3s - esc to interrupt)") -eq 'ready' -and (Get-CodexScreenState $BLANK) -eq 'unknown' -and (Get-CodexScreenState '') -eq 'unknown' }
    Check '[C] 위에 입력창 글자가 남아도 아래가 선택 화면이면 blocked' { (Get-CodexScreenState "  <- for agents - ? for shortcuts`n$DIALOG") -eq 'blocked' }
    Check '[C] 지난 대화에 선택 화면 문구가 있어도 아래가 입력창이면 ready' { (Get-CodexScreenState "user: Hooks need review 가 뭐야`n$READY") -eq 'ready' }
    Check '[C] 셸 프롬프트가 아래에 있으면 남은 입력창 글자를 믿지 않는다' { (Get-CodexScreenState "> Ask Codex to do anything`n$PSLINE`n  GPT - ~`n  ctrl+c quit") -ne 'ready' }

    Check '[C] 실제로 본 죽은 창(PS 프롬프트 아래에 남은 "? for shortcuts" 줄)은 ready 가 아니다' { (Get-CodexScreenState "> Ask Codex to do anything`nPS C:\Users\tester>`n  GPT - ~`n  <- for agents - ? for shortcuts") -ne 'ready' }
    Check '[C] 선택 화면 아래에 옛 "? for shortcuts" 줄이 남아도 blocked' { (Get-CodexScreenState "  Hooks need review`n  2. Trust all and continue`n  <- for agents - ? for shortcuts") -eq 'blocked' -and (Get-CodexScreenState "  enter confirm - esc skip`n> Ask Codex to do anything") -eq 'blocked' }
    Check '[C] 로그인·폴더 신뢰 선택 화면 아래에 옛 안내 줄이 남아도 blocked' { (Get-CodexScreenState "  Sign in with ChatGPT`n  Use an API key`n  <- for agents - ? for shortcuts") -eq 'blocked' -and (Get-CodexScreenState "  Do you trust the contents of this directory?`n  ? for shortcuts") -eq 'blocked' }
    function Run-One([string]$kind, [string]$sid = $a, [scriptblock]$After = $null) {   # 인자 이름을 $plan 으로 두면 키퍼의 -Plan(미리보기)을 덮어쓴다
        Reset-World; $script:AutoScope = $false; $script:TabPlan[$sid] = $kind; Put-Map @((Ent 'old1' $sid)); $null = Invoke-RecoverCore $true
        if ($After) { & $After }
        $script:h0 = (Get-FileHash $MapFile).Hash
        return (Write-Summary)
    }
    $txt = Run-One 'ready'
    Check '[C] 입력창 + 같은 ID 면 성공 유지' { $txt -match '성공 1 / 실패 0' -and $txt -match '(?m)^판정: 정상' }
    $txt = Run-One 'dialog'
    Check '[C] 선택 화면이면 성공에서 빼고 "확인 필요"' { $txt -match '성공 0 / 실패 1' -and $txt -match '확인 필요.*선택 화면' -and $txt -match '(?m)^판정: 주의' }
    Check '[C] "다른 창에서 다시 열지 마세요" 안내' { $txt -match '다른 창에서 다시 열지 마세요' }
    Check '[C] 요약 확인은 기록 파일을 바꾸지 않는다' { (Get-FileHash $MapFile).Hash -eq $script:h0 }
    $txt = Run-One 'blank'
    Check '[C] 화면으로 확인 못 하면 성공이 아니다' { $txt -match '성공 0 / 실패 1' -and $txt -match '확인 필요' }
    $txt = Run-One 'ready' $a { foreach ($k in @($script:W.Keys)) { $script:W[$k].cmd = New-NodeCmd $b } }
    Check '[C] 다른 ID 로 실행 중이면 성공이 아니다' { $txt -match '성공 0 / 실패 1' }
    $txt = Run-One 'ready' $a { foreach ($k in @($script:W.Keys)) { $script:W[$k].cmd = '' } }
    Check '[C] 입력창 글자가 남았어도 프로그램이 없으면 성공이 아니다' { $txt -match '성공 0 / 실패 1' -and $txt -match '실행 중이 아님' }
    $script:flip = 0
    $txt = Run-One 'blank' $a { $script:OnSleep = { foreach ($k in @($script:W.Keys)) { $script:W[$k].screen = $READY } } }
    Check '[C] 늦게 뜨는 화면은 잠시 기다려 성공으로 확인' { $txt -match '성공 1 / 실패 0' }
    # 빈 셸 입력 경로도 확인한다
    Reset-World; $script:AutoScope = $false; Add-Win 't1'; $script:TabPlan[$a] = 'dialog'; Put-Map @((Ent 't1' $a)); $null = Invoke-RecoverCore $true; $txt = Write-Summary
    Check '[C] 빈 셸 입력 경로도 선택 화면이면 성공이 아니다' { $script:Sent.Count -eq 1 -and $txt -match '성공 0 / 실패 1' }
    # 원본이 실패로 본 것은 그대로 실패
    Reset-World; Add-Win 'r1' 'powershell.exe' "error: No saved session found with ID`n  ? for shortcuts" (New-NodeCmd $a)
    Check '[C] 원본의 "대화 없음" 실패는 입력창 글자가 있어도 그대로' { (Test-ResumeUp 'r1' (Ent 'r1' $a)) -eq 'NOT-FOUND' }
    # 긴 확인에도 자동 감시의 심박은 갱신된다
    Remove-Item $AliveFile -Force -ErrorAction SilentlyContinue
    $null = Run-One 'blank'; Remove-Item $AliveFile -Force -ErrorAction SilentlyContinue; $script:AutoScope = $true; Set-Outcome 'old1' 'S / old1' '성공' 'x'; Set-OutcomeProof 'old1' 'n1' $a; $null = Write-Summary
    Check '[C] 자동 감시 중 확인은 심박을 갱신한다' { Test-Path $AliveFile }
    $script:AutoScope = $false
}

if ($want -contains 'D') {
    '--- D) ID 를 알 수 없는 Codex 창 경고 (지금 상태로만 판단, 추측 연결 없음)'
    Reset-World; Add-Win 'u1' 'codex' $READY $PLAINCODEX; Add-Win 'u2' 'codex' $READY $PLAINCODEX; Invoke-Snapshot
    Check '[D] 기록 안 된 창 2개가 파일에 적힌다' { $s = [IO.File]::ReadAllText($UnrecordedFile); $s -match 'u1' -and $s -match 'u2' }
    Check '[D] 대화를 추측해 기록하지 않는다' { @((Read-Map).Keys).Count -eq 0 }
    Check '[D] 처음 한 번 본 것만으로는 알림을 띄우지 않는다' { $script:Toasts.Count -eq 0 }
    Invoke-Snapshot; Invoke-Snapshot; Invoke-Snapshot
    Check '[D] 계속 남으면 알림은 1시간에 한 번' { $script:Toasts.Count -eq 1 }
    $txt = Write-Summary
    Check '[D] 복구 요약에도 창 수를 알려 준다' { $txt -match '대화를 확인할 수 없는 Codex 창 2개' }
    $script:W = @{}; Add-Win 'z'; Invoke-Snapshot
    Check '[D] 해당 창이 없어지면 파일도 사라진다' { -not (Test-Path $UnrecordedFile) }
    Reset-World; Add-Win 'u1' 'codex' $READY $PLAINCODEX; Put-Map @((Ent 'u1' $b)); $m = Read-Map; Set-Prop $m['u1'] 'orphan' $false; Save-Map $m; Invoke-Snapshot
    Check '[D] 같은 부팅의 이전 대화 기록이 있어도 지금 확인 못 하면 경고' { [IO.File]::ReadAllText($UnrecordedFile) -match 'u1' }
    Check '[D] 이전 대화 기록은 원본처럼 그대로 둔다' { "$((Read-Map)['u1'].sid)" -eq $b }
    Reset-World; New-Rollout $a; Add-Win 'k1' 'codex' $READY (New-NodeCmd $a); Invoke-Snapshot
    Check '[D] ID 가 확인된 창은 경고하지 않는다' { -not (Test-Path $UnrecordedFile) }
}

Get-ChildItem $T -Recurse -File -ErrorAction SilentlyContinue | ForEach-Object { [IO.File]::Delete($_.FullName) }
"합계: PASS $script:pass / FAIL $script:fail"
if ($script:fail) { exit 1 }
