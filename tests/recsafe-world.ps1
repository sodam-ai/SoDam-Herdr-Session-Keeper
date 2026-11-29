# 격리된 가짜 세계: 가짜 창·화면·프로세스·새 탭. 실제 hc/Herdr/Codex/알림/복구 잠금은 건드리지 않는다.
# 부르기 전에 $env:KEEPER_NO_MAIN 을 켜고 session-keeper.ps1 을 점(.)으로 읽어 두어야 한다.
$T = Join-Path $env:TEMP ('rs-' + [guid]::NewGuid().ToString('N').Substring(0, 8)); New-Item -ItemType Directory $T | Out-Null
$Dir = $T; $MapFile = Join-Path $T 'session-map.json'; $LogFile = Join-Path $T 'k.log'; $SummaryFile = Join-Path $T 'LAST-RESTORE.txt'; $HistoryFile = Join-Path $T 'hist.log'
$CutoffFile = Join-Path $T 'cutoff'; $AliveFile = Join-Path $T 'alive'; $CodexSessDir = $T
$LedgerFile = Join-Path $T 'session-keeper.ledger.log'; $UnrecordedFile = Join-Path $T 'session-keeper.codex-unrecorded.txt'

$BOOT = '2026-11-26T03:48:35'
$script:W = @{}; $script:Launched = @(); $script:Sent = @(); $script:TabPlan = @{}; $script:NextPid = 1000; $script:NextAddr = 0; $script:Toasts = @(); $script:OnSleep = $null
$DIALOG = "  Hooks need review`n  5 hooks are new or changed.`n`n> 1. Review hooks`n  2. Trust all and continue`n  3. Continue without trusting (hooks won't run)`n`n  enter confirm - esc skip"
$READY = "  >_ OpenAI Codex (v0.172.0)`n`n> Ask Codex to do anything`n`n  GPT-6.2 - ~`n  <- for agents - ? for shortcuts"
$BLANK = "  >_ OpenAI Codex (v0.172.0)`n  loading"
$PSLINE = 'PS C:\Users\tester>'
$PLAINCODEX = '"C:\Program Files\nodejs\node.exe" C:\n\node_modules\@openai\codex\bin\codex.js'
function New-NodeCmd([string]$sid) { "`"C:\Program Files\nodejs\node.exe`" C:\Users\tester\AppData\Roaming\npm/node_modules/@openai/codex/bin/codex.js resume $sid" }
function Add-Win([string]$addr, [string]$agent = 'powershell.exe', [string]$screen = $PSLINE, [string]$cmd = '', [string]$state = 'live', [string]$reason = '') {
    $script:NextPid += 10
    $script:W[$addr] = @{ agent = $agent; screen = $screen; cmd = $cmd; state = $state; reason = $reason; pid = $script:NextPid }
}
function Reset-World {
    $script:W = @{}; $script:Launched = @(); $script:Sent = @(); $script:TabPlan = @{}; $script:Outcome = @{}; $script:SidByAddr = @{}; $script:Toasts = @(); $script:OnSleep = $null
    $script:CodexLiveCache = @{ at = [datetime]::MinValue; sids = @{} }; $script:ProcCache = @{ at = [datetime]::MinValue; sess = $null; kids = $null }; $script:CodexHeadCache = @{}
    $script:RemovedNotes = @(); $script:LedgerSeen = $null; $script:UnrecStreak = @{}; $script:UnrecToastAt = $null; $script:UnrecSig = ''; $script:UnrecNow = 0
    Remove-Item $MapFile, "$MapFile.bak", $SummaryFile, $LedgerFile, "$LedgerFile.old", $UnrecordedFile -Recurse -Force -ErrorAction SilentlyContinue
    # 앞 시험의 가짜 대화 파일이 남으면 키퍼가 폴더·시각으로 짝지어 버린다(시험 사이 격리)
    Get-ChildItem -LiteralPath $T -Filter 'rollout-*.jsonl' -File -ErrorAction SilentlyContinue | ForEach-Object { [IO.File]::Delete($_.FullName) }
}
function Get-ChildTable {
    $kids = @{}; $info = @{}
    foreach ($a in $script:W.Keys) {
        $w = $script:W[$a]; if ($w.state -ne 'live') { continue }
        $info[$w.pid] = @{ name = 'powershell.exe'; cmd = 'powershell.exe'; created = (Get-Date).AddMinutes(-30); ppid = 1 }
        if ($w.cmd) { $c = $w.pid + 1; $kids[$w.pid] = New-Object System.Collections.ArrayList; [void]$kids[$w.pid].Add($c); $info[$c] = @{ name = 'node.exe'; cmd = $w.cmd; created = (Get-Date).AddMinutes(-1); ppid = $w.pid } }
    }
    $script:ProcInfo = $info; return $kids
}
function Get-ClaudeSessions { return @{} }
function Get-Process { return $null }      # 이 PC 의 실제 claude 프로세스가 "세션 파일 읽기 실패" 보호 규칙을 켜지 않게
function Get-BootId { return $BOOT }
function Invoke-HcJson([string[]]$HcArgs) {
    if ($HcArgs[0] -eq 'ls') { return [pscustomobject]@{ terminals = @($script:W.Keys | Sort-Object | Where-Object { $script:W[$_].state -eq 'live' } | ForEach-Object { [pscustomobject]@{ address = $_; state = 'live'; agent = $script:W[$_].agent } }) } }
    $w = $script:W["$($HcArgs[1])"]; if (-not $w) { return $null }
    return [pscustomobject]@{ state = $w.state; reason = $w.reason; exit_code = 1; finished_ms = 0; pid = $w.pid; cwd = 'C:\Users\tester'; foreground = [pscustomobject]@{ pid = $w.pid; name = 'powershell.exe'; cwd = 'C:\Users\tester' }; labels = [pscustomobject]@{ where = "S / $($HcArgs[1])"; 'herdr.tab' = '' }; status = [pscustomobject]@{ app = 'none' } }
}
function Set-WinPlan([string]$addr, [string]$sid) {
    $plan = $(if ($script:TabPlan.ContainsKey($sid)) { $script:TabPlan[$sid] } else { 'ready' })
    if ($plan -eq 'noproc') { return }
    $script:W[$addr].cmd = New-NodeCmd $sid
    $script:W[$addr].screen = $(if ($plan -eq 'dialog') { $DIALOG } elseif ($plan -eq 'blank') { $BLANK } else { $READY })
}
function hc {
    $global:LASTEXITCODE = 0
    if ($args[0] -eq 'read') {
        $w = $script:W["$($args[1])"]; if (-not $w) { return @() }
        $n = 1000; $i = [array]::IndexOf($args, '--lines'); if ($i -ge 0) { $n = [int]$args[$i + 1] }
        return @($w.screen -split "`n" | Select-Object -Last $n)
    }
    if ($args[0] -eq 'send') {
        $script:Sent += "$($args[1])"
        $m = [regex]::Match("$($args[2])", 'resume\s+([0-9a-f-]{36})'); if ($m.Success) { Set-WinPlan "$($args[1])" $m.Groups[1].Value }
    }
}
function Get-AppLs { return [pscustomobject]@{ spaces = @() } }
function Get-Selection($appLs) { return $null }
function Invoke-App([string[]]$AppArgs) {
    $j = $AppArgs[[array]::IndexOf($AppArgs, '--argv') + 1] | ConvertFrom-Json
    $sid = "$($j[-1])"; $script:Launched += $sid; $script:NextAddr++; $addr = "n$($script:NextAddr)"
    Add-Win $addr; Set-WinPlan $addr $sid
    return [pscustomobject]@{ Code = 0; Out = (@{ terminal = $addr; tab = "tb$addr"; space = 'sp1' } | ConvertTo-Json -Compress); Err = '' }
}
function Show-Toast([string]$Title, [string]$Body) { $script:Toasts += "$Title|$Body"; return $true }
function Test-CodexRolloutExists($e) { return $true }
function Start-Sleep { param([Parameter(Position = 0)]$Seconds, $Milliseconds) [Threading.Thread]::Sleep(5); if ($script:OnSleep) { & $script:OnSleep } }
function Id([int]$n) { '01a2{0:x4}-0000-7000-8000-{0:x12}' -f $n }
function Ent([string]$addr, [string]$sid, [string]$tool = 'codex') {
    $e = [pscustomobject]@{ addr = $addr; where = "S / $addr"; space = 'S'; tab = $addr; spaceId = ''; tabId = ''; sid = $sid; cwd = 'C:\Users\tester'; boot = $BOOT; seen = (Get-Date).ToString('yyyy-MM-ddTHH:mm:ss'); miss = 0; orphan = $true; attempts = 0 }
    if ($tool -eq 'codex') { Set-Prop $e 'tool' 'codex' }; return $e
}
function Put-Map($list) { $m = @{}; foreach ($e in $list) { $m[$e.addr] = $e }; Save-Map $m }
function New-Rollout([string]$sid) { [IO.File]::WriteAllText((Join-Path $T "rollout-2026-11-26T00-00-00-$sid.jsonl"), ((@{ payload = @{ id = $sid; cwd = 'C:\Users\tester'; originator = 'codex-tui'; source = 'cli' } } | ConvertTo-Json -Compress) + "`n")) }
function Write-Summary { $script:WinOpenAt = '00:00:00'; $script:PrevInfo = 'x'; $script:ShutdownAt = $null; Write-RestoreSummary $false; return [IO.File]::ReadAllText($SummaryFile) }
