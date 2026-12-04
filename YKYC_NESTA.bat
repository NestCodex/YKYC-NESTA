@echo off
setlocal EnableExtensions
title YKYC NESTA
chcp 65001 >nul 2>&1
mode con cols=100 lines=50 >nul 2>&1
color 0B

rem === mode flags: "undo" rolls changes back ===
set "MODE="
if /i "%~1"=="undo" set "MODE=undo"
if /i "%~2"=="undo" set "MODE=undo"

rem === "crimea" forces Crimea mode (useful when a VPN hides the real region) ===
set "YKYC_CRIMEA="
for %%A in (%1 %2 %3) do if /i "%%~A"=="crimea" set "YKYC_CRIMEA=1"

rem === already relaunched as admin? then never relaunch again (prevents window loop), but still verify the rights ===
if /i "%~1"=="elevated" goto elevcheck

rem === admin check (fltmc works even when the Server service is off) ===
fltmc >nul 2>&1
if errorlevel 1 goto needadmin
goto run

:elevcheck
fltmc >nul 2>&1
if errorlevel 1 goto adminfail
goto run

:adminfail
echo.
echo   ERROR: administrator rights were NOT granted, so network settings cannot be applied.
echo   Close this window, right-click YKYC_NESTA.bat and choose "Run as administrator".
echo.
pause
exit /b 1

:needadmin
echo.
echo   YKYC NESTA - requesting administrator rights...
rem paths go through environment variables: spaces, quotes and & in the path cannot break the command
set "YK_SELF=%~f0"
set "YK_ARGS=elevated %MODE%"
if defined YKYC_CRIMEA set "YK_ARGS=%YK_ARGS% crimea"
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath $env:YK_SELF -ArgumentList $env:YK_ARGS -Verb RunAs"
if errorlevel 1 (
    echo.
    echo   Administrator rights were not granted. Right-click YKYC_NESTA.bat and choose Run as administrator.
    echo.
    pause
)
exit /b

:run
echo.
echo   YKYC NESTA - starting...
set "YK_SELF=%~f0"
set "PSEXE=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
set "PSFILE=%TEMP%\YKYC_NESTA_run.ps1"
set "YK_PS=%PSFILE%"
if exist "%PSFILE%" del /f /q "%PSFILE%" >nul 2>&1

rem === extract embedded PowerShell code to a temp file (UTF-8 with BOM) ===
"%PSEXE%" -NoProfile -ExecutionPolicy Bypass -Command "$t=[IO.File]::ReadAllText($env:YK_SELF,[Text.Encoding]::UTF8); $i=$t.IndexOf(('#PS'+'-START')); if($i -lt 0){exit 2}; [IO.File]::WriteAllText($env:YK_PS,$t.Substring($i),(New-Object Text.UTF8Encoding $true))"
if not exist "%PSFILE%" goto fail

"%PSEXE%" -NoProfile -ExecutionPolicy Bypass -File "%PSFILE%" %MODE%
set "RC=%errorlevel%"
del /f /q "%PSFILE%" >nul 2>&1
echo.
echo   Finished with code %RC%.
pause
exit /b %RC%

:fail
echo.
echo   Could not extract the script. Move YKYC_NESTA.bat to a simple folder like C:\YKYC and run again.
echo.
pause
exit /b 1

#PS-START
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    Write-Host ''
    Write-Host '   Нужны права администратора.' -ForegroundColor Red
    Write-Host '   Закрой окно, нажми правой кнопкой на YKYC_NESTA.bat и выбери "Запуск от имени администратора".' -ForegroundColor Yellow
    return
}
$ErrorActionPreference = 'SilentlyContinue'
# Высокий приоритет процесса: замеры и применение настроек не зависят от фоновой нагрузки
try { (Get-Process -Id $PID).PriorityClass = 'High' } catch {}
# Отключаю QuickEdit: случайный клик мышью по окну иначе ставит скрипт на паузу посреди настройки
try {
    Add-Type -Namespace YkCon -Name Q -MemberDefinition '[DllImport("kernel32.dll")] public static extern IntPtr GetStdHandle(int n); [DllImport("kernel32.dll")] public static extern bool GetConsoleMode(IntPtr h, out int m); [DllImport("kernel32.dll")] public static extern bool SetConsoleMode(IntPtr h, int m);' -ErrorAction Stop
    $ih = [YkCon.Q]::GetStdHandle(-10); $im = 0
    if ([YkCon.Q]::GetConsoleMode($ih, [ref]$im)) { [void][YkCon.Q]::SetConsoleMode($ih, (($im -band (-bnot 0x40)) -bor 0x80)) }
} catch {}
$mode = if ($args.Count -gt 0) { "$($args[0])".ToLower() } else { '' }
[Console]::OutputEncoding = [Text.Encoding]::UTF8
try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 -bor 12288 } catch { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 }
$Host.UI.RawUI.WindowTitle = 'YKYC NESTA: Legacy'
try { $Host.UI.RawUI.BackgroundColor = 'Black'; $Host.UI.RawUI.ForegroundColor = 'Green'; Clear-Host } catch {}
try { $Host.UI.RawUI.BufferSize = New-Object Management.Automation.Host.Size(100, 3000) } catch {}

$desk   = [Environment]::GetFolderPath('Desktop')
$work   = Join-Path $desk 'YKYC_NESTA'
if (-not (Test-Path $work)) { New-Item -ItemType Directory -Path $work -Force | Out-Null }
$stamp    = Get-Date -Format 'yyyyMMdd_HHmmss'
$log      = Join-Path $work "report_$stamp.txt"
$backup   = Join-Path $work "backup_$stamp.txt"
$undoFile = Join-Path $work "undo_$stamp.json"
$global:n = 0
$global:total = 29
$global:crimea = $false
$global:pingWarn = 100
$global:checks = 0
$global:found = 0
$global:fixed = 0
$global:opts = 0
$global:attempts = 0
$global:needReboot = $false
$global:stepPass = 0
$global:lastProblem = ''
$global:fixLog = New-Object System.Collections.ArrayList
$global:manual = New-Object System.Collections.ArrayList
$global:undo = New-Object System.Collections.ArrayList
$global:dnsSnapped = @{}
$global:metricSnapped = @{}
$global:tuneMark = -1
# Имена и описания адаптеров VPN и туннелей: их не считаем физическими, а настраиваем отдельно (шаг «VPN»)
$global:vpnRx = 'VPN|\bTAP\b|TAP-Win|\bTUN\b|Wintun|WireGuard|WireSock|OpenVPN|NordLynx|Mullvad|Surfshark|Windscribe|TunnelBear|\bPIA\b|hide\.me|WARP|Amnezia|Outline|Shadowsocks|v2ray|Xray|sing-?tun|Clash|Mihomo|Hiddify|Tailscale|Speedify|ZeroTier|Hamachi|Radmin|SoftEther|AnyConnect|GlobalProtect|PANGP|Pulse Secure|Juniper|FortiClient|Fortinet|SonicWall|Check Point'
$global:vpnKeep = @()      # VPN, активные на старте: после перезапуска адаптеров ждём их возвращения
$global:vpnFull = $false   # весь трафик идёт через VPN: пороги проверок мягче
$global:softGuard = $false # VPN или мобильная сеть: скорость и пинг «плавают», пороги отката мягче
# ======================================================================
#  ДИЗАЙН И ФРЕЙМВОРК АВТОИСПРАВЛЕНИЯ
# ======================================================================
function Say($tag, $tc, $m, $mc) {
    $ic = switch ($tag) { '+' { '●' } '!' { '▲' } 'x' { '■' } '>' { '›' } default { $tag } }
    Write-Host '   ' -NoNewline
    Write-Host $ic -ForegroundColor $tc -NoNewline
    Write-Host " $m" -ForegroundColor $mc
    Add-Content -Path $log -Value "[$tag] $m" -Encoding UTF8
}
function Badge($label, $fg, $bg, $m, $mc) {
    $w = 13; $pad = [math]::Max(0, $w - $label.Length); $l = [int][math]::Floor($pad / 2)
    $chip = (' ' * $l) + $label + (' ' * ($pad - $l))
    Write-Host '  ' -NoNewline
    Write-Host $chip -ForegroundColor $fg -BackgroundColor $bg -NoNewline
    Write-Host " $m" -ForegroundColor $mc
    Add-Content -Path $log -Value "[$label] $m" -Encoding UTF8
}
function Ok($m)   { Say '+' 'Green'  $m 'Green' }
function Warn($m) { Say '!' 'Yellow' $m 'Yellow' }
function Bad($m)  { Say 'x' 'Red'    $m 'Red' }
function Info($m) { Say '>' 'Green'   $m 'DarkGreen' }

function Pass($m)    { $global:checks++; $global:stepPass++; Add-Content -Path $log -Value "[+] $m" -Encoding UTF8 }
function StepSummary { if ($global:stepPass -gt 0) { Write-Host ('   ● в норме: {0}' -f $global:stepPass) -ForegroundColor DarkGreen }; $global:stepPass = 0 }
function Problem($m) { $global:checks++; $global:found++; $global:lastProblem = $m; Badge 'ПРОБЛЕМА' 'Black' 'Yellow' $m 'Yellow' }
function Fixed($m)   { $global:fixed++; [void]$global:fixLog.Add(@($global:lastProblem, $m)); Badge 'ИСПРАВЛЕНО' 'Black' 'Green' $m 'Green' }
function FixFail($m) { Badge 'НЕ УДАЛОСЬ' 'Green' 'Red' $m 'Red' }
function Opt($m)     { $global:opts++; Badge 'ОПТИМИЗАЦИЯ' 'Green' 'DarkGreen' $m 'Green' }
function Advice($prob, $tip) {
    $global:checks++; $global:found++
    Badge 'ПРОБЛЕМА' 'Black' 'Yellow' $prob 'Yellow'
    Badge 'СОВЕТ' 'Black' 'Green' $tip 'DarkGreen'
    [void]$global:manual.Add(@($prob, $tip))
}

# ----------------------------------------------------------------------
#  ЖУРНАЛ ИЗМЕНЕНИЙ: каждое изменение записывается и может быть откачено
#  (запуск: YKYC_NESTA.bat undo)
# ----------------------------------------------------------------------
function Dbg($m) { Add-Content -Path $log -Value "      (диагностика) $m" -Encoding UTF8 }
function J($e) {
    [void]$global:undo.Add($e)
    try { ConvertTo-Json -InputObject @($global:undo) -Depth 6 | Set-Content -Path $undoFile -Encoding UTF8 } catch {}
}
function RegSet($p, $n, $v, $t = 'DWord') {
    $it = Get-ItemProperty -Path $p -Name $n
    $had = [bool]($it -and ($it.PSObject.Properties.Name -contains $n))
    $old = $null
    if ($had) { $old = $it.$n }
    if ($had -and ("$old" -eq "$v")) { return $false }
    if (-not (Test-Path $p)) { New-Item -Path $p -Force | Out-Null }
    J @{ T = 'reg'; P = $p; N = $n; E = $had; V = $old; K = $t }
    Set-ItemProperty -Path $p -Name $n -Value $v -Type $t -Force
    return $true
}
function RegDel($p, $n) {
    $it = Get-ItemProperty -Path $p -Name $n
    if (-not ($it -and ($it.PSObject.Properties.Name -contains $n))) { return $false }
    $kind = 'String'
    try { $kind = (Get-Item -Path $p).GetValueKind($n).ToString() } catch {}
    J @{ T = 'reg'; P = $p; N = $n; E = $true; V = $it.$n; K = $kind }
    Remove-ItemProperty -Path $p -Name $n -Force
    return $true
}
function DnsSet($a, $servers) {
    $nm = $a.Name
    if (-not $global:dnsSnapped.ContainsKey($nm)) {
        $global:dnsSnapped[$nm] = $true
        $rk = "HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces\$($a.InterfaceGuid)"
        $ns = "$((Get-ItemProperty -Path $rk).NameServer)".Trim()
        J @{ T = 'dns'; Name = $nm; Auto = [bool](-not $ns); S = @((Get-DnsClientServerAddress -InterfaceIndex $a.ifIndex -AddressFamily IPv4).ServerAddresses) }
    }
    Set-DnsClientServerAddress -InterfaceIndex $a.ifIndex -ServerAddresses $servers
}
function MetricSet($a, $m) {
    $nm = $a.Name
    if (-not $global:metricSnapped.ContainsKey($nm)) {
        $global:metricSnapped[$nm] = $true
        $ii = Get-NetIPInterface -InterfaceIndex $a.ifIndex -AddressFamily IPv4
        J @{ T = 'metric'; Name = $nm; Auto = ("$($ii.AutomaticMetric)" -eq 'Enabled'); V = [int]$ii.InterfaceMetric }
    }
    Set-NetIPInterface -InterfaceIndex $a.ifIndex -InterfaceMetric $m
}
function MtuSet($ifIdx, $nm, $v) {
    $cur = (Get-NetIPInterface -InterfaceIndex $ifIdx -AddressFamily IPv4).NlMtu
    if (-not $cur -or $cur -eq $v) { return }
    J @{ T = 'mtu'; Name = $nm; V = [int]$cur }
    netsh interface ipv4 set subinterface "$nm" mtu=$v store=persistent | Out-Null
}
function SvcJournal($n) {
    $x = Get-Service -Name $n
    if ($x -and (@('Automatic', 'Manual', 'Disabled') -contains "$($x.StartType)")) { J @{ T = 'svc'; N = $n; V = "$($x.StartType)" } }
}
function TcpGet {
    $t = Get-NetTCPSetting -SettingName InternetCustom
    if (-not $t) { $t = Get-NetTCPSetting -SettingName Internet }
    $o = Get-NetOffloadGlobalSetting
    return @{
        autotuninglevel      = "$($t.AutoTuningLevelLocal)".ToLower()
        heuristics           = "$($t.ScalingHeuristics)".ToLower()
        timestamps           = "$($t.Timestamps)".ToLower()
        ecncapability        = "$($t.EcnCapability)".ToLower()
        nonsackrttresiliency = "$($t.NonSackRttResiliency)".ToLower()
        maxsynretransmissions = "$($t.MaxSynRetransmissions)"
        initialRto           = "$($t.InitialRtoMs)"
        rss                  = "$($o.ReceiveSideScaling)".ToLower()
    }
}
function TcpSet($k, $v) {
    $cur = TcpGet
    if (-not $cur[$k]) { return $false }
    if ($cur[$k] -eq $v) { return $false }
    J @{ T = 'tcp'; K = $k; V = $cur[$k] }
    if ($k -eq 'heuristics') { netsh int tcp set heuristics $v | Out-Null } else { netsh int tcp set global "$k=$v" | Out-Null }
    return ((TcpGet)[$k] -eq $v)
}

# ----------------------------------------------------------------------
#  АВТОИСПРАВЛЕНИЕ v2: проверка -> лестница способов от мягкого к жёсткому ->
#  перепроверка с ожиданием после каждого этапа -> запись причины сбоя в отчёт
# ----------------------------------------------------------------------
function AutoFix($AFname, $AFprob, [scriptblock]$AFbroken, [scriptblock[]]$AFrepair, $AFfix, $AFwait = 2, $AFconfirm = 2) {
    $b = $false
    try { $b = [bool](& $AFbroken) } catch { $b = $false }
    if (-not $b) { Pass "${AFname}: в норме"; return }
    # Короткий сбой (например, провайдер «мигнул» на секунду) проблемой не считаем: перепроверяем с паузой и только потом чиним
    for ($cc = 0; $cc -lt $AFconfirm; $cc++) {
        Start-Sleep -Milliseconds 1500
        $b2 = $false
        try { $b2 = [bool](& $AFbroken) } catch { $b2 = $false }
        if (-not $b2) { Dbg "${AFname}: сбой не подтвердился при перепроверке (кратковременный), исправление не требуется"; Pass "${AFname}: в норме (разовый сбой не подтвердился)"; return }
    }
    Problem $AFprob
    $lvl = 0; $done = $false
    foreach ($rp in $AFrepair) {
        $lvl++; $global:attempts++
        $Error.Clear()
        try { & $rp | Out-Null } catch { Dbg "ошибка исправления '$AFname' (способ $lvl): $($_.Exception.Message)" }
        if ($Error.Count -gt 0) { Dbg "сообщения при исправлении '$AFname' (способ $lvl): $($Error[0].Exception.Message)" }
        $until = (Get-Date).AddSeconds($AFwait)
        $still = $true
        do {
            Start-Sleep -Milliseconds 600
            try { $still = [bool](& $AFbroken) } catch { $still = $false }
        } while ($still -and ((Get-Date) -lt $until))
        if (-not $still) { $done = $true; break }
        if ($lvl -lt $AFrepair.Count) { Info "Способ $lvl не помог - пробую более сильный ($($lvl + 1) из $($AFrepair.Count))..." }
    }
    if ($done) {
        $sfx = ''
        if ($AFrepair.Count -gt 1) { $sfx = " (помог способ $lvl из $($AFrepair.Count))" }
        Fixed ($AFfix + $sfx)
    } else {
        FixFail "$AFprob (перепробовано способов: $lvl)"
        [void]$global:manual.Add(@($AFprob, 'Автоисправление не помогло: перезагрузи ПК и запусти скрипт ещё раз, затем проверь вручную. Причины ошибок записаны в отчёт.'))
    }
}
# То же, но без перепроверки (исправление вступает в силу после перезагрузки)
function AutoFixNV($AFname, $AFprob, [scriptblock]$AFbroken, [scriptblock[]]$AFrepair, $AFfix) {
    $b = $false
    try { $b = [bool](& $AFbroken) } catch { $b = $false }
    if (-not $b) { Pass "${AFname}: в норме"; return }
    for ($cc = 0; $cc -lt 2; $cc++) {
        Start-Sleep -Milliseconds 1500
        $b2 = $false
        try { $b2 = [bool](& $AFbroken) } catch { $b2 = $false }
        if (-not $b2) { Pass "${AFname}: в норме (разовый сбой не подтвердился)"; return }
    }
    Problem $AFprob
    foreach ($rp in $AFrepair) {
        $global:attempts++
        try { & $rp | Out-Null } catch { Dbg "ошибка исправления '$AFname': $($_.Exception.Message)" }
    }
    $global:needReboot = $true
    # честная пометка: такие исправления проверить можно только после перезагрузки
    if ($AFfix -notmatch 'перезагруз') { $AFfix += ' (вступит в силу после перезагрузки)' }
    Fixed $AFfix
}

# ----------------------------------------------------------------------
#  ОТКАТ: читает журналы undo_*.json и возвращает всё как было
# ----------------------------------------------------------------------
function UndoOne($e) {
    $ErrorActionPreference = 'Stop'
    try {
        switch ($e.T) {
            'reg' {
                if ($e.E) { Set-ItemProperty -Path $e.P -Name $e.N -Value $e.V -Type $e.K -Force }
                else { Remove-ItemProperty -Path $e.P -Name $e.N -Force }
                Ok "Реестр: $($e.N) возвращён"
            }
            'dns' {
                if ($e.Auto) { Set-DnsClientServerAddress -InterfaceAlias $e.Name -ResetServerAddresses }
                else { Set-DnsClientServerAddress -InterfaceAlias $e.Name -ServerAddresses @($e.S) }
                Ok "DNS на '$($e.Name)' возвращён"
            }
            'metric' {
                if ($e.Auto) { Set-NetIPInterface -InterfaceAlias $e.Name -AddressFamily IPv4 -AutomaticMetric Enabled }
                else { Set-NetIPInterface -InterfaceAlias $e.Name -AddressFamily IPv4 -InterfaceMetric ([int]$e.V) }
                Ok "Приоритет '$($e.Name)' возвращён"
            }
            'mtu' { netsh interface ipv4 set subinterface "$($e.Name)" mtu=$($e.V) store=persistent | Out-Null; Ok "MTU на '$($e.Name)' возвращён ($($e.V))" }
            'tcp' {
                if ($e.K -eq 'heuristics') { netsh int tcp set heuristics $e.V | Out-Null } else { netsh int tcp set global "$($e.K)=$($e.V)" | Out-Null }
                Ok "TCP $($e.K) возвращён ($($e.V))"
            }
            'npm' { $npmH = @{ Name = $e.Name }; $npmH[$e.K] = $e.V; Set-NetAdapterPowerManagement @npmH; Ok "Управление питанием адаптера ($($e.K)) на '$($e.Name)' возвращено" }
            'adv' { Set-NetAdapterAdvancedProperty -Name $e.Name -RegistryKeyword $e.K -RegistryValue "$($e.V)"; Ok "Параметр адаптера $($e.K) на '$($e.Name)' возвращён" }
            'pwr' {
                Get-CimInstance -Namespace root\wmi -ClassName MSPower_DeviceEnable | Where-Object { $_.InstanceName -eq $e.I } | ForEach-Object { $_.Enable = $true; Set-CimInstance -InputObject $_ }
                Ok 'Энергосбережение адаптера возвращено'
            }
            'pcfg' {
                powercfg /setacvalueindex SCHEME_CURRENT 19cbb8fa-5279-450e-9fac-8a3d5fedd0c1 12bbebe6-58d6-4636-95bb-3217ef867c1a ([int]$e.AC) | Out-Null
                powercfg /setdcvalueindex SCHEME_CURRENT 19cbb8fa-5279-450e-9fac-8a3d5fedd0c1 12bbebe6-58d6-4636-95bb-3217ef867c1a ([int]$e.DC) | Out-Null
                powercfg /setactive SCHEME_CURRENT | Out-Null
                Ok 'Режим питания Wi-Fi возвращён'
            }
            'pcfg2' {
                powercfg /setacvalueindex SCHEME_CURRENT $e.Sub $e.Stg ([int]$e.AC) | Out-Null
                powercfg /setdcvalueindex SCHEME_CURRENT $e.Sub $e.Stg ([int]$e.DC) | Out-Null
                powercfg /setactive SCHEME_CURRENT | Out-Null
                Ok 'Параметр питания USB возвращён'
            }
            'teredo' { Set-NetTeredoConfiguration -Type Default; Ok 'Teredo возвращён' }
            'pfx' { netsh interface ipv6 set prefixpolicy ::ffff:0:0/96 35 4 | Out-Null; Ok 'Приоритет IPv4/IPv6 возвращён' }
            'route' { New-NetRoute -DestinationPrefix '0.0.0.0/0' -InterfaceIndex ([int]$e.Idx) -NextHop $e.NH -RouteMetric ([int]$e.M) | Out-Null; Ok "Маршрут по умолчанию через интерфейс $($e.Idx) возвращён" }
            'doh' { netsh dns delete encryption server=$($e.S) | Out-Null; Ok "Шифрование DNS для $($e.S) убрано" }
            'hosts' { if (Test-Path $e.B) { Copy-Item $e.B "$env:SystemRoot\System32\drivers\etc\hosts" -Force; Ok 'Файл hosts восстановлен из копии' } }
            'env' { [Environment]::SetEnvironmentVariable($e.N, $e.V, 'User'); Ok "Переменная $($e.N) возвращена" }
            'plan' {
                if ($e.G) { powercfg /setactive $e.G | Out-Null }
                if ($e.N) { powercfg /delete $e.N | Out-Null }
                Ok 'Схема питания возвращена'
            }
            'svc' {
                Set-Service -Name $e.N -StartupType $e.V
                if ($e.D) { Set-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Services\$($e.N)" -Name DelayedAutostart -Value 1 -Type DWord -Force }
                if ($e.R) { try { Start-Service -Name $e.N } catch {} }
                Ok "Тип запуска службы $($e.N) возвращён ($($e.V))"
            }
            'sapp' {
                if ($e.E) { Set-ItemProperty -Path $e.P -Name $e.N -Value ([byte[]]@($e.V)) -Type Binary -Force }
                else { Remove-ItemProperty -Path $e.P -Name $e.N -Force }
                Ok "Автозагрузка: $($e.N) включена обратно"
            }
            'mp' {
                Set-MpPreference -DisableRealtimeMonitoring ([bool]$e.RT) -DisableBehaviorMonitoring ([bool]$e.BM) -DisableIOAVProtection ([bool]$e.IO) -DisableScriptScanning ([bool]$e.SC) -DisableBlockAtFirstSeen ([bool]$e.BF) -MAPSReporting ([int]$e.MAPS) -SubmitSamplesConsent ([int]$e.SS) -PUAProtection ([int]$e.PUA)
                Ok 'Защита Defender возвращена'
            }
            'qos' { Remove-NetQosPolicy -Name $e.N -Confirm:$false; Ok "QoS-правило $($e.N) удалено" }
            'pthr' {
                powercfg /powerthrottling reset /path "$($e.P)" | Out-Null
                if ($LASTEXITCODE -ne 0) { powercfg /powerthrottling enable /path "$($e.P)" | Out-Null }
                Ok 'Энергосбережение Discord возвращено по умолчанию'
            }
            'fwen' { Enable-NetFirewallRule -Name $e.N; Ok 'Правило брандмауэра включено обратно' }
            'fwnew' { Remove-NetFirewallRule -DisplayName $e.N; Ok "Правило брандмауэра $($e.N) удалено" }
            'dynport' { netsh int "$($e.Pr)" set dynamicport udp start=$($e.St) num=$($e.Ct) | Out-Null; Ok "Диапазон UDP-портов ($($e.Pr)) возвращён" }
            'fotask' {
                if (Get-ScheduledTask -TaskName $e.N -ErrorAction SilentlyContinue) { Stop-ScheduledTask -TaskName $e.N; Unregister-ScheduledTask -TaskName $e.N -Confirm:$false }
                $cf = Join-Path $e.D 'failover.json'
                if (Test-Path $cf) {
                    $c = Get-Content $cf -Raw -Encoding UTF8 | ConvertFrom-Json
                    if ($c.P) { Set-NetIPInterface -InterfaceAlias $c.P -AddressFamily IPv4 -InterfaceMetric ([int]$c.PM) -PolicyStore ActiveStore -ErrorAction SilentlyContinue }
                }
                Remove-Item -Path (Join-Path $e.D 'failover.ps1'), $cf -Force -ErrorAction SilentlyContinue
                Ok "YKYCLIFY BETA: резерв канала ($($e.N)) отключён"
            }
            'spdmode' { if (Test-Path $e.C) { & $e.C mode $e.V | Out-Null }; Ok "Режим Speedify возвращён: $($e.V)" }
            'spdprio' { if (Test-Path $e.C) { & $e.C adapter priority $e.Id $e.V | Out-Null }; Ok "Приоритет канала Speedify $($e.Id) возвращён: $($e.V)" }
            'mtutask' {
                $sf = Join-Path $e.D 'mtu_state.json'
                if (Test-Path $sf) {
                    $sj = Get-Content $sf -Raw -Encoding UTF8 | ConvertFrom-Json
                    foreach ($s in $sj) {
                        if ($s.A -and $s.V4) { Set-NetIPInterface -InterfaceAlias $s.A -AddressFamily IPv4 -NlMtuBytes ([int]$s.V4) -PolicyStore ActiveStore -ErrorAction SilentlyContinue }
                        if ($s.A -and $s.V6) { Set-NetIPInterface -InterfaceAlias $s.A -AddressFamily IPv6 -NlMtuBytes ([int]$s.V6) -PolicyStore ActiveStore -ErrorAction SilentlyContinue }
                    }
                }
                if (Get-ScheduledTask -TaskName $e.N -ErrorAction SilentlyContinue) { Unregister-ScheduledTask -TaskName $e.N -Confirm:$false }
                if ("$($e.D)" -match '\\YKYC_NESTA$') { Remove-Item -Path $e.D -Recurse -Force -ErrorAction SilentlyContinue }
                Ok "Задача автоподстройки MTU ($($e.N)) удалена, MTU возвращён"
            }
            'task' { Enable-ScheduledTask -TaskPath $e.P -TaskName $e.N | Out-Null; Ok "Задача планировщика $($e.N) включена обратно" }
            'fw' { Set-NetFirewallProfile -Name $e.N -DefaultOutboundAction $e.V; Ok "Политика исходящих брандмауэра ($($e.N)) возвращена" }
        }
    } catch { Warn "Не удалось откатить запись ($($e.T)): $($_.Exception.Message)" }
}
# Откат только оптимизаций: возвращает записи журнала, начиная с контрольной точки $mark (исправления до неё остаются)
function RollbackFrom($mark) {
    $items = @($global:undo | Select-Object -Skip $mark)
    [array]::Reverse($items)
    foreach ($e in $items) { UndoOne $e }
    $keep = @($global:undo | Select-Object -First $mark)
    $global:undo.Clear()
    foreach ($k in $keep) { [void]$global:undo.Add($k) }
    try { ConvertTo-Json -InputObject @($global:undo) -Depth 6 | Set-Content -Path $undoFile -Encoding UTF8 } catch {}
}
function BoxTop($c = 'DarkGreen') { Write-Host ('  ╔' + ('═' * 84) + '╗') -ForegroundColor $c }
function BoxBot($c = 'DarkGreen') { Write-Host ('  ╚' + ('═' * 84) + '╝') -ForegroundColor $c }
function BoxRow($text, $tc = 'Green', $c = 'DarkGreen') {
    $text = "$text"
    if ($text.Length -gt 82) { $text = $text.Substring(0, 81) + '…' }
    Write-Host '  ║' -ForegroundColor $c -NoNewline
    Write-Host ((' ' + $text).PadRight(84)) -ForegroundColor $tc -NoNewline
    Write-Host '║' -ForegroundColor $c
    Add-Content -Path $log -Value $text -Encoding UTF8
}
function BoxText($text, $tc = 'Green', $c = 'DarkGreen') {
    $w = 80
    $text = "$text"
    while ($text.Length -gt $w) {
        $i = $text.LastIndexOf(' ', $w - 1)
        if ($i -lt 20) { $i = $w }
        BoxRow ($text.Substring(0, $i)) $tc $c
        $text = '     ' + $text.Substring($i).TrimStart()
    }
    BoxRow $text $tc $c
}
function Bar($v, $len = 20) {
    $f = [int]([math]::Max(0, [math]::Min(100, $v)) * $len / 100)
    return (('█' * $f) + ('░' * ($len - $f)))
}
function BarCol($p) { if ($p -lt 34) { 'Green' } elseif ($p -lt 67) { 'Green' } else { 'Green' } }
function HealthCol($p) { if ($p -lt 50) { 'Red' } elseif ($p -lt 80) { 'Yellow' } else { 'Green' } }
function BarW($v, $len, $col) {
    $f = [int]([math]::Max(0, [math]::Min(100, $v)) * $len / 100)
    Write-Host ('█' * $f) -ForegroundColor $col -NoNewline
    Write-Host ('░' * ($len - $f)) -ForegroundColor DarkGreen -NoNewline
}
# Строка рамки из разноцветных кусочков: @(@('текст','Цвет'[,'ЦветФона']), ...)
function BoxMulti($segs, $c = 'DarkGreen') {
    Write-Host '  ║' -ForegroundColor $c -NoNewline
    Write-Host ' ' -NoNewline
    $len = 1; $plain = ''
    foreach ($sg in $segs) {
        $t = "$($sg[0])"
        if ($len + $t.Length -gt 83) { $t = $t.Substring(0, [math]::Max(0, 83 - $len)) }
        if ($sg.Count -ge 3 -and $sg[2]) { Write-Host $t -ForegroundColor $sg[1] -BackgroundColor $sg[2] -NoNewline }
        else { Write-Host $t -ForegroundColor $sg[1] -NoNewline }
        $len += $t.Length; $plain += $t
    }
    Write-Host (' ' * [math]::Max(0, 84 - $len)) -NoNewline
    Write-Host '║' -ForegroundColor $c
    Add-Content -Path $log -Value $plain -Encoding UTF8
}
function BoxSection($title, $c = 'DarkGreen') {
    BoxMulti @(@('♦ ', 'Green'), @($title, 'Green')) $c
}
# Строка «было → стало» с подсветкой улучшения/ухудшения
function MRow($label, $b, $a, $unit, $lowerBetter, $c) {
    $nb = 0.0; $na = 0.0
    $ub = $unit; $ua = $unit
    if ("$b" -eq '-1' -or "$b" -eq '') { $b = 'н/д'; $ub = '' }
    if ("$a" -eq '-1' -or "$a" -eq '') { $a = 'н/д'; $ua = '' }
    $col = if ($a -eq 'н/д') { 'DarkGreen' } else { 'Green' }; $mark = ''
    $nst = [Globalization.NumberStyles]::Float; $nci = [Globalization.CultureInfo]::InvariantCulture   # в русской локали "93.4" без этого не разбирается
    if ([double]::TryParse("$b", $nst, $nci, [ref]$nb) -and [double]::TryParse("$a", $nst, $nci, [ref]$na) -and $nb -ne $na) {
        $better = if ($lowerBetter) { $na -lt $nb } else { $na -gt $nb }
        $col = if ($better) { 'Green' } else { 'Red' }
        $mark = if ($better) { '  ▲ лучше' } else { '  ▼ хуже' }
    }
    BoxMulti @(@(('{0,-16}' -f $label), 'DarkGreen'), @(("$b $ub").Trim(), 'Green'), @('  →  ', 'DarkGreen'), @(("$a $ua").Trim(), $col), @($mark, $col)) $c
}
function KRow($label, $value, $vc, $c) {
    BoxMulti @(@(('{0,-16}' -f $label), 'DarkGreen'), @("$value", $vc)) $c
}

function Step($t) {
    StepSummary
    $global:n++
    if (-not $global:t0) { $global:t0 = Get-Date }
    $pct = [int](100 * ($global:n - 1) / $global:total)
    $el = (Get-Date) - $global:t0
    $elS = '{0:00}:{1:00}' -f [int][math]::Floor($el.TotalMinutes), $el.Seconds
    $chip = ' ШАГ {0:00}/{1} ' -f $global:n, $global:total
    $tt = "$t"; if ($tt.Length -gt (82 - $chip.Length)) { $tt = $tt.Substring(0, 81 - $chip.Length) + '…' }
    Nest $t
    Write-Host ''
    BoxTop
    Write-Host '  ║ ' -ForegroundColor DarkGreen -NoNewline
    Write-Host $chip -ForegroundColor Black -BackgroundColor Green -NoNewline
    Write-Host ((' ' + $tt).PadRight(84 - 1 - $chip.Length)) -ForegroundColor Green -NoNewline
    Write-Host '║' -ForegroundColor DarkGreen
    Write-Host '  ║ ' -ForegroundColor DarkGreen -NoNewline
    BarW $pct 30 (BarCol $pct)
    Write-Host ((' {0,3}%   ·   прошло {1}' -f $pct, $elS).PadRight(84 - 1 - 30)) -ForegroundColor DarkGreen -NoNewline
    Write-Host '║' -ForegroundColor DarkGreen
    BoxBot
    Add-Content -Path $log -Value "`r`n=== ШАГ $($global:n)/$($global:total): $t ===" -Encoding UTF8
}

function Spin($msg, $sec) {
    if ($global:nestOn -and $sec -ge 4) {
        $global:nestPlayed = $false
        Nest ("тихо жду: $msg") 'sleep' ([int]($sec * 1000))
        if ($global:nestPlayed) { return }
    }
    $fr = '|', '/', '-', '\'
    $end = (Get-Date).AddSeconds($sec); $i = 0
    while ((Get-Date) -lt $end) {
        Write-Host ("`r   [{0}] {1}" -f $fr[$i % 4], $msg) -ForegroundColor Green -NoNewline
        $i++; Start-Sleep -Milliseconds 120
    }
    Write-Host ("`r" + (' ' * 80) + "`r") -NoNewline
}
function Busy($msg) { Write-Host ("`r   [~] " + $msg.PadRight(70)) -ForegroundColor DarkGreen -NoNewline }
function BusyEnd { Write-Host ("`r" + (' ' * 80) + "`r") -NoNewline }

# ----------------------------------------------------------------------
#  NEST ASSISTANT: маленький пиксельный зверёк-сыщик (шляпа, лупа, ноутбук, кофе). Только визуал.
#  Плавность: кадр целиком одной записью (без мерцания), движение по таймеру с разгоном и торможением,
#  шаги ног привязаны к пройденному расстоянию (ноги не «скользят»), моргание, печать, глоток кофе.
#  Рисуется полублоками ▀▄ (в Windows Terminal и новой консоли в полном цвете), после показа стирается.
#  Отключить: переменная окружения YKYC_NOANIM=1.
# ----------------------------------------------------------------------
$global:nestOn = $true
if ($env:YKYC_NOANIM -or $mode -eq 'undo') { $global:nestOn = $false }
$global:nestVT = $false
try {
    Add-Type -Namespace NestK -Name Con -MemberDefinition '[DllImport("kernel32.dll")] public static extern IntPtr GetStdHandle(int n); [DllImport("kernel32.dll")] public static extern bool GetConsoleMode(IntPtr h, out int m); [DllImport("kernel32.dll")] public static extern bool SetConsoleMode(IntPtr h, int m);' -ErrorAction Stop
    $nh = [NestK.Con]::GetStdHandle(-11); $nm0 = 0
    if ([NestK.Con]::GetConsoleMode($nh, [ref]$nm0)) {
        if (($nm0 -band 4) -eq 0) { [void][NestK.Con]::SetConsoleMode($nh, ($nm0 -bor 4)); [void][NestK.Con]::GetConsoleMode($nh, [ref]$nm0) }
        $global:nestVT = (($nm0 -band 4) -ne 0)
    }
} catch {}
$global:nestRGB = @{ o = 255, 127, 80; s = 214, 92, 58; k = 0, 0, 0; '1' = 58, 48, 46; '2' = 108, 93, 85; w = 222, 222, 222; '3' = 255, 255, 255; g = 80, 78, 78; c = 250, 230, 200; b = 64, 32, 16; '4' = 28, 28, 32; '5' = 80, 80, 88; y = 255, 215, 90; p = 240, 200, 150; '6' = 138, 150, 200; '7' = 88, 104, 150; '8' = 253, 248, 235 }
$global:nestCol = @{ o = 'DarkYellow'; s = 'Red'; k = 'DarkGreen'; '1' = 'DarkGreen'; '2' = 'DarkGreen'; w = 'Green'; '3' = 'Green'; g = 'DarkGreen'; c = 'Green'; b = 'DarkRed'; '4' = 'DarkGreen'; '5' = 'DarkGreen'; y = 'Yellow'; p = 'Yellow'; '6' = 'Green'; '7' = 'DarkGreen'; '8' = 'Green' }
$global:nestF = @{
    walk0 = @('......................', '........11...11.......', '........1111111.......', '.......122222221......', '......12222222221.....', '.....1111111111111....', '....12222222222221ggg.', '...11111111111111g33wg', '....soooooooooooogwwwg', '....soooooooooooogwwwg', '..oosookkoooooooooggg.', '.soosookkoookkkooog...', '..sssoooooooooooogoo..', '....sooooooooooogooo..', '.....sssssssssssssss..', '.....oo.oo..oo.oo.....', '.....ss.....ss........', '......................')
    walk1 = @('........11...11.......', '........1111111.......', '.......122222221......', '......12222222221.....', '.....1111111111111ggg.', '....1222222222222g33wg', '...11111111111111gwwwg', '....soooooooooooogwwwg', '....soooooooooooooggg.', '..oosookkooooooooog...', '.soosookkoookkkoogoo..', '..sssooooooooooogooo..', '....soooooooooooosss..', '.....ssssssssssss.....', '.....oo.oo..oo.oo.....', '......................', '......................', '......................')
    walk2 = @('......................', '........11...11.......', '........1111111.......', '.......122222221......', '......12222222221.....', '.....1111111111111....', '....12222222222221ggg.', '...11111111111111g33wg', '....soooooooooooogwwwg', '....soooooooooooogwwwg', '..oosookkoooooooooggg.', '.soosookkoookkkooog...', '..sssoooooooooooogoo..', '....sooooooooooogooo..', '.....sssssssssssssss..', '.....oo.oo..oo.oo.....', '........ss.....ss.....', '......................')
    walk3 = @('........11...11.......', '........1111111.......', '.......122222221......', '......12222222221.....', '.....1111111111111ggg.', '....1222222222222g33wg', '...11111111111111gwwwg', '....soooooooooooogwwwg', '....soooooooooooooggg.', '..oosookkooooooooog...', '.soosookkoookkkoogoo..', '..sssooooooooooogooo..', '....soooooooooooosss..', '.....ssssssssssss.....', '.....oo.oo..oo.oo.....', '......................', '......................', '......................')
    insp0 = @('......................', '........11...11.......', '........1111111.......', '.......122222221......', '......12222222221.....', '.....1111111111111ggg.', '....1222222222222g33wg', '...11111111111111gwwwg', '....soooooooooooogwwwg', '....soooooooooooooggg.', '..oosookkooooooooog...', '.soosookkoookkkoogoo..', '..sssooooooooooogooo..', '....soooooooooooosss..', '.....ssssssssssss.....', '.....oo.oo..oo.oo.....', '.....ss.ss..ss.ss.....', '......................')
    insp1 = @('......................', '........11...11.......', '........1111111.......', '.......122222221......', '......12222222221.....', '.....1111111111111....', '....12222222222221ggg.', '...11111111111111g33wg', '....soooooooooooogwwwg', '....soooooooooooogwwwg', '..oosookkoooooooooggg.', '.soosookkoookkkooog...', '..sssoooooooooooogoo..', '....sooooooooooogooo..', '.....sssssssssssssss..', '.....oo.oo..oo.oo.....', '.....ss.ss..ss.ss.....', '......................')
    insp2 = @('......................', '........11...11.......', '........1111111.......', '.......122222221......', '......12222222221.....', '.....1111111111111....', '....12222222222221....', '...111111111111111ggg.', '....soooooooooooog33wg', '....soooooooooooogwwwg', '..oosookkoookkooogwwwg', '.soosookkoookkooooggg.', '..sssooooooooooooog...', '....soooooooooooogoo..', '.....sssssssssssgooo..', '.....oo.oo..oo.oosss..', '.....ss.ss..ss.ss.....', '......................')
    insp3 = @('......................', '........11...11.......', '........1111111.......', '.......122222221......', '......12222222221.....', '.....1111111111111....', '....12222222222221ggg.', '...11111111111111g33wg', '....soooooooooooogwwwg', '....soooooooooooogwwwg', '..oosoooooooooooooggg.', '.soosookkoookkkooog...', '..sssoooooooooooogoo..', '....sooooooooooogooo..', '.....sssssssssssssss..', '.....oo.oo..oo.oo.....', '.....ss.ss..ss.ss.....', '......................')
    work0 = @('......................', '........11...11.......', '........1111111.......', '.......122222221....y.', '......12222222221.....', '.....1111111111111...y', '....12222222222221.y..', '...1111111111111111...', '....soooooooo.55555555', '....soooooooo444444444', '..oosoookoooo4444w4444', '.soosookokook44444w444', '..sssoooooooo444444444', '....soooooooo444444444', '.....ssssssss444444444', '.....oo.oo.55444444444', '.....ss.ss.44444444444', '......................')
    work1 = @('......................', '........11...11.......', '........1111111....y..', '.......122222221......', '......12222222221....y', '.....1111111111111....', '....12222222222221....', '...1111111111111111.y.', '....soooooooo.55555555', '..oosoooooooo444444444', '.soosoookoooo44444w444', '..sssookokook4444w4444', '....soooooooo444444444', '....soooooooo444444444', '.....ssssssss444444444', '.....oo.oo.55444444444', '.....ss.ss.44444444444', '......................')
    work2 = @('......................', '........11...11.......', '........1111111.....y.', '.......122222221......', '......12222222221..y..', '.....1111111111111....', '....12222222222221...y', '...1111111111111111...', '....soooooooo.55555555', '....soooooooo444444444', '..oosoookoooo4444w4444', '.soosookokook444444444', '..sssoooooooo444444w44', '....soooooooo444444444', '.....ssssssss444444444', '.....oo.oo.55444444444', '.....ss.ss.44444444444', '......................')
    work3 = @('......................', '........11...11.......', '........1111111.......', '.......122222221.....y', '......12222222221.....', '.....1111111111111..y.', '....12222222222221....', '...1111111111111111y..', '....soooooooo.55555555', '..oosoooooooo444444444', '.soosoookoooo444444w44', '..sssookokook44444w444', '....soooooooo444444444', '....soooooooo444444444', '.....ssssssss444444444', '.....oo.oo.55444444444', '.....ss.ss.44444444444', '......................')
    done0 = @('......................', '......................', '......................', '.p....................', '......................', '..p...................', '......................', '.p....................', '....sooooooooooooo....', 'cbbcsooooooooooooo....', 'ccccsoookooookoooo....', 'ccccsookokookokooo....', 'cccooooooooooooooo....', '.cc.sooooooooooooo....', '.....ssssssssssss.....', '.....oo.oo..oo.oo.....', '.....ss.ss..ss.ss.....', '......................')
    done1 = @('......................', '..p...................', '......................', '.p....................', '......................', '..p...................', '......................', '......................', 'cbbcsooooooooooooo....', 'ccccsooooooooooooo....', 'ccccsoookooookoooo....', 'ccccsookokookokooo....', '.ccooooooooooooooo....', '....sooooooooooooo....', '.....ssssssssssss.....', '.....oo.oo..oo.oo.....', '.....ss.ss..ss.ss.....', '......................')
    done2 = @('......................', '.p....................', '......................', '..p...................', '......................', '.p....................', '......................', '......................', 'cbbcsooooooooooooo....', 'ccccsooooooooooooo....', 'ccccsoookooookoooo....', 'ccccsookokookokooo....', '.ccooooooooooooooo....', '....sooooooooooooo....', '.....ssssssssssss.....', '.....oo.oo..oo.oo.....', '.....ss.ss..ss.ss.....', '......................')
    done3 = @('......................', '......................', '......................', '..p...................', '......................', '.p....................', '......................', '..p...................', '....sooooooooooooo....', 'cbbcsooooooooooooo....', 'ccccsoookooookoooo....', 'ccccsookokookokooo....', 'cccooooooooooooooo....', '.cc.sooooooooooooo....', '.....ssssssssssss.....', '.....oo.oo..oo.oo.....', '.....ss.ss..ss.ss.....', '......................')
    sleep0 = @('......................', '.....666..............', '......6...............', '.....666..............', '............7777......', '..666......766667.....', '...6.....766666667....', '..666..766666666667...', '.....766666666666667..', '.666s8888888888866667.', '..6.so8888oooooooo6667', '.666sooooooooooooo.888', '.soosookkkookkkooo.888', '..sssooooooooooooooo..', '.....ssssssssssss.oo..', '.....oo.oo..oo.oo.....', '.....ss.ss..ss.ss.....', '......................')
    sleep1 = @('......................', '......................', '......................', '............7777......', '..666......766667.....', '...6.....766666667....', '..666..766666666667...', '.....766666666666667..', '.666s8888888888866667.', '..6.so8888oooooooo6667', '.666sooooooooooooo.888', '..oosooooooooooooo.888', '.soosookkkookkkooo....', '..sssooooooooooooooo..', '.....ssssssssssss.oo..', '.....oo.oo..oo.oo.....', '.....ss.ss..ss.ss.....', '......................')
    sleep2 = @('......................', '......................', '......................', '..666666....7777......', '...6..6....766667.....', '..666666.766666667....', '.......766666666667...', '.666.766666666666667..', '..6.s8888888888866667.', '.666so8888oooooooo6667', '....sooooooooooooo.888', '..oosooooooooooooo.888', '.soosookkkookkkooo....', '..sssooooooooooooooo..', '.....ssssssssssss.oo..', '.....oo.oo..oo.oo.....', '.....ss.ss..ss.ss.....', '......................')
    sleep3 = @('......................', '......................', '.....666..............', '......6...............', '.....666....7777......', '...........766667.....', '.6666....766666667....', '..66...766666666667...', '.6666766666666666667..', '....s8888888888866667.', '....so8888oooooooo6667', '..oosooooooooooooo.888', '.soosookkkookkkooo.888', '..sssooooooooooooooo..', '.....ssssssssssss.oo..', '.....oo.oo..oo.oo.....', '.....ss.ss..ss.ss.....', '......................')
}
$global:nestCache = @{}
# готовые строки кадра (по одной на текстовую строку), считаются один раз
function NestRows($name) {
    if ($global:nestCache.ContainsKey($name)) { return $global:nestCache[$name] }
    $e = [char]27
    $rows = $global:nestF[$name]
    $out = @()
    for ($r = 0; $r -lt 9; $r++) {
        $a = $rows[2 * $r]; $b = $rows[2 * $r + 1]
        $sb = New-Object System.Text.StringBuilder
        for ($c = 0; $c -lt 22; $c++) {
            $u = "$($a[$c])"; $l = "$($b[$c])"
            if ($u -eq '.' -and $l -eq '.') { [void]$sb.Append("$e[0m ") }
            elseif ($u -eq '.') { $q = $global:nestRGB[$l]; [void]$sb.Append("$e[0m$e[38;2;$($q[0]);$($q[1]);$($q[2])m▄") }
            elseif ($l -eq '.') { $q = $global:nestRGB[$u]; [void]$sb.Append("$e[0m$e[38;2;$($q[0]);$($q[1]);$($q[2])m▀") }
            else { $q = $global:nestRGB[$u]; $z = $global:nestRGB[$l]; [void]$sb.Append("$e[0m$e[38;2;$($q[0]);$($q[1]);$($q[2]);48;2;$($z[0]);$($z[1]);$($z[2])m▀") }
        }
        [void]$sb.Append("$e[0m")
        $out += $sb.ToString()
    }
    $global:nestCache[$name] = $out
    return $out
}
# Рисует кадр name в колонке x; from = где спрайт стоял до этого (след стирается пробелами в том же вызове)
function NestPut($name, $x, $top, $from) {
    $rows = $global:nestF[$name]
    if ($global:nestVT) {
        $e = [char]27
        $rs = NestRows $name
        $x0 = [math]::Max(0, [math]::Min($from, $x))
        $lead = $x - $x0
        $sb = New-Object System.Text.StringBuilder
        [void]$sb.Append("$e[?2026h")
        for ($r = 0; $r -lt 9; $r++) {
            [void]$sb.Append("$e[$($x0 + 1)G")
            if ($lead -gt 0) { [void]$sb.Append(' ' * $lead) }
            [void]$sb.Append($rs[$r])
            if ($r -lt 8) { [void]$sb.Append("$e[1B") }
        }
        [void]$sb.Append("$e[?2026l")
        [Console]::SetCursorPosition(0, $top + 1)
        [Console]::Write($sb.ToString())
    }
    else {
        for ($r = 0; $r -lt 9; $r++) {
            $a = $rows[2 * $r]; $b = $rows[2 * $r + 1]
            [Console]::SetCursorPosition([math]::Max(0, [math]::Min($from, $x)), $top + 1 + $r)
            if ($x -gt $from) { Write-Host (' ' * ($x - $from)) -NoNewline }
            for ($c = 0; $c -lt 22; $c++) {
                $u = "$($a[$c])"; $l = "$($b[$c])"
                if ($u -eq '.' -and $l -eq '.') { Write-Host ' ' -NoNewline }
                elseif ($u -eq '.') { Write-Host '▄' -ForegroundColor $global:nestCol[$l] -BackgroundColor Black -NoNewline }
                elseif ($l -eq '.') { Write-Host '▀' -ForegroundColor $global:nestCol[$u] -BackgroundColor Black -NoNewline }
                else { Write-Host '▀' -ForegroundColor $global:nestCol[$u] -BackgroundColor $global:nestCol[$l] -NoNewline }
            }
        }
    }
}
function NestLabel($text, $top, $col) {
    $w = [Console]::WindowWidth - 4
    $s = "Nest Assistant ▸ $text"
    if ($s.Length -gt $w) { $s = $s.Substring(0, $w) }
    [Console]::SetCursorPosition(2, $top)
    Write-Host $s.PadRight($w) -ForegroundColor $col -NoNewline
}
function Nest($text = 'чиню сеть', $kind = 'work', $ms = 1700) {
    $global:nestPlayed = $false
    if (-not $global:nestOn) { return }
    $top = -1; $H = 10
    try {
        if ([Console]::IsOutputRedirected) { return }
        $w = [Console]::WindowWidth
        if ($w -lt 60) { return }
        [Console]::CursorVisible = $false
        for ($i = 0; $i -lt $H; $i++) { Write-Host '' }
        $top = [Console]::CursorTop - $H
        if ($top -lt 0) { $top = -1; return }
        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        if ($kind -eq 'sleep') {
            # спящий зверёк в колпаке: показывается на время ожидания (перезапуск адаптера, стабилизация связи)
            NestLabel $text $top 'DarkGreen'
            $x = 4; $last = ''
            while ($sw.ElapsedMilliseconds -lt $ms) {
                $nm = 'sleep' + ([int][math]::Floor($sw.ElapsedMilliseconds / 320) % 4)
                if ($nm -ne $last) { NestPut $nm $x $top $x; $last = $nm }
                Start-Sleep -Milliseconds 20
            }
        }
        elseif ($kind -eq 'done') {
            NestLabel $text $top 'Green'
            $x = 4; $last = ''; $lx = $x
            while ($sw.ElapsedMilliseconds -lt 1700) {
                $nm = 'done' + ([int][math]::Floor($sw.ElapsedMilliseconds / 170) % 4)
                if ($nm -ne $last) { NestPut $nm $x $top $lx; $last = $nm; $lx = $x }
                Start-Sleep -Milliseconds 10
            }
        }
        else {
            $x0 = 2; $x1 = [math]::Min($w - 28, 64)
            # 1) бег: плавный разгон и торможение; кадр ног зависит от пройденного расстояния
            NestLabel 'бегу по следу...' $top 'DarkGreen'
            $dur = 750; $lx = $x0; $lastX = -1; $lastN = ''
            while ($true) {
                $el = $sw.ElapsedMilliseconds
                $tt = [math]::Min(1.0, $el / $dur)
                $ease = $tt * $tt * (3 - 2 * $tt)
                $x = [int][math]::Round($x0 + ($x1 - $x0) * $ease)
                $nm = 'walk' + ([int][math]::Floor(($x - $x0) / 3) % 4)
                if ($x -ne $lastX -or $nm -ne $lastN) { NestPut $nm $x $top $lx; $lx = $x; $lastX = $x; $lastN = $nm }
                if ($el -ge $dur) { break }
                Start-Sleep -Milliseconds 8
            }
            # 2) осмотр лупой (с морганием)
            NestLabel ("ищу причину: $text") $top 'Yellow'
            $sw.Restart(); $last = ''
            while ($sw.ElapsedMilliseconds -lt 520) {
                $nm = 'insp' + ([int][math]::Floor($sw.ElapsedMilliseconds / 130) % 4)
                if ($nm -ne $last) { NestPut $nm $x1 $top $x1; $last = $nm }
                Start-Sleep -Milliseconds 10
            }
            # 3) ремонт за ноутбуком (искры, печать)
            NestLabel ("чиню: $text") $top 'Green'
            $sw.Restart(); $last = ''
            while ($sw.ElapsedMilliseconds -lt 680) {
                $nm = 'work' + ([int][math]::Floor($sw.ElapsedMilliseconds / 85) % 4)
                if ($nm -ne $last) { NestPut $nm $x1 $top $x1; $last = $nm }
                Start-Sleep -Milliseconds 10
            }
        }
        $global:nestPlayed = $true
    }
    catch { $global:nestOn = $false }
    finally {
        try {
            if ($top -ge 0) {
                $blank = ' ' * ([Console]::WindowWidth - 1)
                for ($r = 0; $r -lt $H; $r++) { [Console]::SetCursorPosition(0, $top + $r); Write-Host $blank -NoNewline }
                [Console]::SetCursorPosition(0, $top)
            }
            [Console]::CursorVisible = $true
            if ($global:nestVT) { [Console]::Write(([char]27) + '[0m') }
        } catch {}
    }
}

function Banner {
    Clear-Host
    $g = @{
        Y = @('██╗   ██╗', '╚██╗ ██╔╝', ' ╚████╔╝ ', '  ╚██╔╝  ', '   ██║   ', '   ╚═╝   ')
        K = @('██╗  ██╗', '██║ ██╔╝', '█████╔╝ ', '██╔═██╗ ', '██║  ██╗', '╚═╝  ╚═╝')
        C = @(' ██████╗', '██╔════╝', '██║     ', '██║     ', '╚██████╗', ' ╚═════╝')
        N = @('███╗   ██╗', '████╗  ██║', '██╔██╗ ██║', '██║╚██╗██║', '██║ ╚████║', '╚═╝  ╚═══╝')
        E = @('███████╗', '██╔════╝', '█████╗  ', '██╔══╝  ', '███████╗', '╚══════╝')
        S = @('███████╗', '██╔════╝', '███████╗', '╚════██║', '███████║', '╚══════╝')
        T = @('████████╗', '╚══██╔══╝', '   ██║   ', '   ██║   ', '   ██║   ', '   ╚═╝   ')
        A = @(' █████╗ ', '██╔══██╗', '███████║', '██╔══██║', '██║  ██║', '╚═╝  ╚═╝')
    }
    $ca = 'Green', 'Green', 'Green', 'Green', 'DarkGreen', 'DarkGreen'
    $cb = 'Green', 'Green', 'Green', 'Green', 'DarkGreen', 'DarkGreen'
    Write-Host ''
    for ($i = 0; $i -lt 6; $i++) {
        $left  = (('Y', 'K', 'Y', 'C') | ForEach-Object { $g[$_][$i] }) -join ''
        $right = (('N', 'E', 'S', 'T', 'A') | ForEach-Object { $g[$_][$i] }) -join ''
        Write-Host '      ' -NoNewline
        Write-Host $left -ForegroundColor $ca[$i] -NoNewline
        Write-Host '   ' -NoNewline
        Write-Host $right -ForegroundColor $cb[$i]
        Start-Sleep -Milliseconds 70
    }
    Write-Host ''
    Write-Host ('  ' + ('═' * 86)) -ForegroundColor DarkGreen
    $sub = 'Диагностика  ♦  Автоисправление  ♦  Wi-Fi  ♦  VPN  ♦  Скрытые настройки  ♦  Тесты стабильности'
    Write-Host ((' ' * [math]::Max(0, [int]((90 - $sub.Length) / 2))) + $sub) -ForegroundColor Green
    Write-Host ('  ' + ('═' * 86)) -ForegroundColor DarkGreen
    $osn = ''
    try { $o = Get-CimInstance Win32_OperatingSystem; $osn = (($o.Caption -replace 'Microsoft ', '').Trim()) + '  ·  сборка ' + $o.BuildNumber } catch {}
    Write-Host '   ' -NoNewline
    Write-Host ' ADMIN ' -ForegroundColor Black -BackgroundColor Green -NoNewline
    Write-Host ' ' -NoNewline
    if ($osn) { Write-Host " $osn " -ForegroundColor Green -BackgroundColor DarkGreen -NoNewline; Write-Host ' ' -NoNewline }
    Write-Host " $env:COMPUTERNAME " -ForegroundColor Green -BackgroundColor DarkGreen -NoNewline
    Write-Host ' ' -NoNewline
    Write-Host (" {0} " -f (Get-Date).ToString('dd.MM.yyyy HH:mm')) -ForegroundColor Green -BackgroundColor DarkGreen
    Write-Host ''
    for ($i = 0; $i -le 30; $i++) {
        $pp = [int]($i * 100 / 30)
        Write-Host '   Инициализация  ' -ForegroundColor Green -NoNewline
        BarW $pp 30 (BarCol $pp)
        Write-Host (" {0,3}%`r" -f $pp) -ForegroundColor Green -NoNewline
        Start-Sleep -Milliseconds 25
    }
    Write-Host ''
}
# ======================================================================
#  ИНСТРУМЕНТЫ ДИАГНОСТИКИ
# ======================================================================
function PingTest($h, $n = 12) {
    $p = New-Object Net.NetworkInformation.Ping
    $ok = 0; $t = @()
    1..$n | ForEach-Object {
        try {
            $r = $p.Send($h, 1500)
            if ($r.Status -eq 'Success') { $ok++; $t += $r.RoundtripTime }
        } catch {}
        Start-Sleep -Milliseconds 120
    }
    $jit = 0
    if ($t.Count -gt 1) {
        $dsum = 0
        for ($q = 1; $q -lt $t.Count; $q++) { $dsum += [math]::Abs($t[$q] - $t[$q - 1]) }
        $jit = [int][math]::Round($dsum / ($t.Count - 1))
    }
    [pscustomobject]@{
        Host   = $h
        Loss   = [int](100 * ($n - $ok) / $n)
        Avg    = $(if ($t.Count) { [int]($t | Measure-Object -Average).Average } else { -1 })
        Jitter = $jit
    }
}
function TcpTest($h, $p, $ms = 2000) {
    try {
        $c = New-Object Net.Sockets.TcpClient
        $iar = $c.BeginConnect($h, $p, $null, $null)
        $ok = $iar.AsyncWaitHandle.WaitOne($ms, $false)
        if ($ok -and $c.Connected) { $c.EndConnect($iar); $c.Close(); return $true }
        $c.Close(); return $false
    } catch { return $false }
}
function SpeedTest($sec = 7) {
    # Несколько зеркал (HTTPS и обычный HTTP, зарубежные и российские): часть из них в РФ режется или тормозит.
    # Рабочее зеркало запоминается, ошибки каждого - в $global:speedErr.
    $global:speedErr = @()
    $all = @(
        'https://speed.cloudflare.com/__down?bytes=100000000',
        'http://speedtest.tele2.net/100MB.zip',
        'https://proof.ovh.net/files/100Mb.dat',
        'https://fsn1-speed.hetzner.com/100MB.bin',
        'http://ipv4.download.thinkbroadband.com/100MB.zip',
        'https://speed.hetzner.de/100MB.bin',
        'https://mirror.yandex.ru/ubuntu/ls-lR.gz',
        'http://mirror.yandex.ru/debian/ls-lR.gz'
    )
    if ($global:crimea) { $all = @($all | Where-Object { $_ -match 'yandex' }) + @($all | Where-Object { $_ -notmatch 'yandex' }) }
    $urls = if ($global:speedUrl) { @($global:speedUrl) + @($all | Where-Object { $_ -ne $global:speedUrl }) } else { $all }
    $t0 = Get-Date
    foreach ($u in $urls) {
        if (((Get-Date) - $t0).TotalSeconds -gt 35) { break }
        $hostN = ([uri]$u).Host
        $viaProxy = $false
        try { $px = [Net.WebRequest]::GetSystemWebProxy().GetProxy([uri]$u); $viaProxy = ($px -and $px.AbsoluteUri -ne ([uri]$u).AbsoluteUri) } catch {}
        foreach ($direct in @($false, $true)) {
            if ($direct -and -not $viaProxy) { continue }
            $resp = $null
            try {
                $req = [Net.HttpWebRequest]::Create($u)
                $req.Timeout = 5000; $req.ReadWriteTimeout = 5000; $req.KeepAlive = $false; $req.AllowAutoRedirect = $true
                $req.UserAgent = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120 Safari/537.36'
                $req.Accept = '*/*'
                if ($direct) { $req.Proxy = $null }
                $resp = $req.GetResponse(); $st = $resp.GetResponseStream()
                $buf = New-Object byte[] 65536
                $tot = 0; $mark = $null; $base = 0
                $sw = [Diagnostics.Stopwatch]::StartNew()
                while ($sw.Elapsed.TotalSeconds -lt $sec) {
                    $r = $st.Read($buf, 0, $buf.Length)
                    if ($r -le 0) { break }
                    $tot += $r
                    if ($null -eq $mark -and $sw.Elapsed.TotalSeconds -ge 1.0) { $mark = $sw.Elapsed.TotalSeconds; $base = $tot }
                }
                $el = $sw.Elapsed.TotalSeconds; $sw.Stop(); $resp.Close(); $resp = $null
                if ($tot -lt 200000) { $global:speedErr += "${hostN}: получено только $tot байт"; continue }
                $global:speedUrl = $u
                if ($null -ne $mark -and ($el - $mark) -gt 1) { return [math]::Round(($tot - $base) * 8 / ($el - $mark) / 1e6, 1) }
                if ($el -gt 0) { return [math]::Round($tot * 8 / $el / 1e6, 1) }
            } catch {
                $ex = $_.Exception; if ($ex.InnerException) { $ex = $ex.InnerException }
                $global:speedErr += "${hostN}: $($ex.Message)"
                Dbg "тест скорости, $hostN$(if ($direct) { ' (без прокси)' }): $($ex.Message)"
            } finally { if ($resp) { try { $resp.Close() } catch {} } }
        }
    }
    $global:speedUrl = $null
    return -1
}
# Скорость с повтором: одиночный замер шумит (Wi-Fi, провайдер, сервер теста); если результат ниже порога $floor, меряем ещё раз и берём лучший
function SpeedBest($sec = 5, $floor = 0) {
    $a = SpeedTest $sec
    if (($a -le 0) -or (($floor -gt 0) -and ($a -lt $floor))) {
        Start-Sleep -Milliseconds 1500
        $b = SpeedTest $sec
        if ($b -gt $a) { $a = $b }
    }
    return $a
}
# Устойчивые проверки связи: короткий обрыв (секунда-две) не считается «интернета нет»
function NetAlive($rounds = 3) {
    for ($r = 0; $r -lt $rounds; $r++) {
        foreach ($t in '1.1.1.1', '8.8.8.8', '77.88.8.8', '9.9.9.9') { if (TcpTest $t 443 1500) { return $true } }
        if ($r -lt ($rounds - 1)) { Start-Sleep -Milliseconds 1200 }
    }
    return $false
}
function DnsAlive($rounds = 2) {
    for ($r = 0; $r -lt $rounds; $r++) {
        foreach ($d in 'www.microsoft.com', 'ya.ru', 'www.cloudflare.com') { if (Resolve-DnsName $d -DnsOnly -Type A -QuickTimeout) { return $true } }
        if ($r -lt ($rounds - 1)) { Start-Sleep -Milliseconds 1000 }
    }
    return $false
}
# Ждёт возвращения связи (после короткого обрыва или перезапуска адаптера), чтобы замеры не попадали в провал
function WaitNet($sec = 30) {
    $until = (Get-Date).AddSeconds($sec)
    do {
        if (NetAlive 1) { return $true }
        Start-Sleep -Milliseconds 1500
    } while ((Get-Date) -lt $until)
    return $false
}
# DNS-запрос к конкретному серверу с одним повтором: потерянный пакет не должен считаться ошибкой сервера
function DnsQ($d, $srv) {
    $x = Resolve-DnsName $d -Server $srv -DnsOnly -Type A -QuickTimeout
    if (-not $x) { Start-Sleep -Milliseconds 400; $x = Resolve-DnsName $d -Server $srv -DnsOnly -Type A -QuickTimeout }
    return $x
}
# Проверка доступа по уровням: DNS → TCP → TLS с именем сайта. Так видно, чем именно закрыт сайт: адресом (IP/порт), подменой DNS или фильтром по имени (DPI)
function TlsProbe($h, $ms = 4000) {
    $r = [pscustomobject]@{ Host = $h; Dns = $false; Fake = $false; Tcp = $false; Tls = $false; Ms = -1; Err = '' }
    $ip = $null
    try { $ip = @([Net.Dns]::GetHostAddresses($h) | Where-Object { $_.AddressFamily -eq 'InterNetwork' })[0] } catch {}
    if (-not $ip) { return $r }
    $r.Dns = $true
    if ($ip.IPAddressToString -match '^(0\.|127\.|10\.|192\.168\.|169\.254\.|172\.(1[6-9]|2\d|3[01])\.)') { $r.Fake = $true; return $r }
    $cl = New-Object Net.Sockets.TcpClient
    try {
        $sw = [Diagnostics.Stopwatch]::StartNew()
        $iar = $cl.BeginConnect($ip, 443, $null, $null)
        if (-not $iar.AsyncWaitHandle.WaitOne($ms)) { $r.Err = 'timeout'; return $r }
        $cl.EndConnect($iar)
        $r.Tcp = $true
        $ns = $cl.GetStream(); $ns.ReadTimeout = $ms; $ns.WriteTimeout = $ms
        $ssl = New-Object Net.Security.SslStream($ns, $false)
        $ssl.AuthenticateAsClient($h, $null, [Security.Authentication.SslProtocols]::Tls12, $false)
        $r.Tls = $true; $r.Ms = [int]$sw.ElapsedMilliseconds
        $ssl.Close()
    }
    catch {
        $be = $_.Exception.GetBaseException()
        if (($be -is [Security.Authentication.AuthenticationException]) -or ("$($_.Exception.Message)" -match 'certificate|сертификат')) { $r.Err = 'cert' }
        elseif ($be -is [Net.Sockets.SocketException]) { $r.Err = "$($be.SocketErrorCode)" }
        else { $r.Err = "$($be.GetType().Name)" }
    }
    finally { $cl.Close() }
    return $r
}
function TlsClass($r) {
    if (-not $r.Dns) { return 'dns' }
    if ($r.Fake) { return 'fake' }
    if (-not $r.Tcp) { return 'tcp' }
    if ($r.Tls) { return 'ok' }
    if ($r.Err -eq 'cert') { return 'cert' }
    return 'dpi'
}
function TlsProbeR($h, $ms = 4000) {
    $r = TlsProbe $h $ms
    if ((TlsClass $r) -eq 'ok') { return $r }
    Start-Sleep -Milliseconds 1500
    $r2 = TlsProbe $h $ms
    if ((TlsClass $r2) -eq 'ok') { return $r2 }
    return $r
}
# Быстрая проверка сайта: запрос HEAD (без загрузки страницы), без перехода по редиректам (любой ответ сервера = сайт открывается),
# таймаут 6 с. Если прокси не настроен, автопоиск прокси (WPAD) пропускается: именно он давал многосекундную задержку на первом сайте.
$global:siteNoProxy = $false
try {
    $ie0 = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings'
    $global:siteNoProxy = (-not ($ie0.ProxyEnable -eq 1)) -and (-not $ie0.AutoConfigURL)
} catch {}
$global:siteTestCode = {
    param($u, $retry, $noProxy)
    $one = {
        $sw = [Diagnostics.Stopwatch]::StartNew()
        try {
            $q = [Net.HttpWebRequest]::Create($u)
            $q.Method = 'HEAD'; $q.Timeout = 6000; $q.ReadWriteTimeout = 6000; $q.AllowAutoRedirect = $false
            $q.UserAgent = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)'
            if ($noProxy) { $q.Proxy = $null }
            $rs = $q.GetResponse(); $code = [int]$rs.StatusCode; $rs.Close()
            return [pscustomobject]@{ Ok = $true; Code = $code; Ms = [int]$sw.ElapsedMilliseconds; Err = '' }
        } catch {
            $ex = $_.Exception
            if ($ex.InnerException) { $ex = $ex.InnerException }
            if ($ex.Response) {
                $hc = [int]$ex.Response.StatusCode
                try { $ex.Response.Close() } catch {}   # иначе соединение не освобождается и повторные проверки того же сайта зависают
                return [pscustomobject]@{ Ok = $true; Code = $hc; Ms = [int]$sw.ElapsedMilliseconds; Err = '' }
            }
            return [pscustomobject]@{ Ok = $false; Code = 0; Ms = [int]$sw.ElapsedMilliseconds; Err = "$($ex.Status)" }
        }
    }
    $r = & $one
    if ($r.Ok -or -not $retry) { return $r }
    Start-Sleep -Milliseconds 700
    $r2 = & $one
    if ($r2.Ok) { return $r2 }
    return $r
}
function SiteTest($u) { & $global:siteTestCode $u $false $global:siteNoProxy }
# Все сайты проверяются одновременно: общее время ≈ время самого медленного сайта, а не сумма всех
function SiteTestMany($urls, $retry = $true) {
    $res = @{}
    $urls = @($urls | Where-Object { $_ } | Select-Object -Unique)
    if (-not $urls.Count) { return $res }
    $pool = $null
    try {
        $pool = [runspacefactory]::CreateRunspacePool(1, [math]::Min(12, $urls.Count))
        $pool.Open()
        $jobs = @(foreach ($u in $urls) {
            $ps = [powershell]::Create(); $ps.RunspacePool = $pool
            [void]$ps.AddScript($global:siteTestCode).AddArgument($u).AddArgument([bool]$retry).AddArgument([bool]$global:siteNoProxy)
            [pscustomobject]@{ U = $u; P = $ps; A = $ps.BeginInvoke() }
        })
        foreach ($j in $jobs) {
            $r = $null
            try { $r = @($j.P.EndInvoke($j.A)) | Select-Object -First 1 } catch {}
            $res[$j.U] = $r
            $j.P.Dispose()
        }
    } catch { Dbg "параллельная проверка сайтов: $($_.Exception.Message)" }
    finally { if ($pool) { $pool.Close(); $pool.Dispose() } }
    # запасной путь: если параллельный запуск не удался, проверяю по очереди
    foreach ($u in $urls) { if (-not $res[$u]) { $res[$u] = & $global:siteTestCode $u ([bool]$retry) $global:siteNoProxy } }
    return $res
}
function ProxyAlive($s) {
    if (-not $s) { return $false }
    $m = [regex]::Match($s, '([\w\.\-]+):(\d+)')
    if (-not $m.Success) { return $true }
    return (TcpTest $m.Groups[1].Value ([int]$m.Groups[2].Value) 1500)
}
function UrlReachable($u) {
    if ($u -match '^file:') { return $true }
    try { $null = Invoke-WebRequest -Uri $u -UseBasicParsing -TimeoutSec 5; return $true } catch { return $false }
}
function NetDate {
    try {
        $r = Invoke-WebRequest -Uri 'http://www.msftconnecttest.com/connecttest.txt' -UseBasicParsing -TimeoutSec 8
        $d = "$($r.Headers['Date'])"
        if ($d) { return [datetime]::Parse($d, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::AdjustToUniversal) }
    } catch {}
    return $null
}
function TimeSkew {
    $d = NetDate
    if (-not $d) { return $null }
    return [math]::Abs(($d - (Get-Date).ToUniversalTime()).TotalSeconds)
}
function Test6 {
    try { return ((New-Object Net.NetworkInformation.Ping).Send('2606:4700:4700::1111', 2000).Status -eq 'Success') } catch { return $false }
}

# Нагрузка на канал: общий трафик адаптеров + разбивка по процессам (трассировка ETW Kernel-Network).
# Если трассировка недоступна, остаётся общий замер и поиск известных программ по числу соединений.
function NetLoad($sec = 6) {
    $res = [pscustomobject]@{ Rx = 0.0; Tx = 0.0; Procs = @(); Etw = $false }
    $sess = 'YKYC_NET'
    $etl = Join-Path $env:TEMP 'ykyc_net.etl'
    $xml = Join-Path $env:TEMP 'ykyc_net.xml'
    logman stop $sess -ets 2>&1 | Out-Null
    Remove-Item $etl, $xml -Force
    $s0 = @{}
    foreach ($x in $ads) { $st = Get-NetAdapterStatistics -Name $x.Name; $s0[$x.Name] = @([double]$st.ReceivedBytes, [double]$st.SentBytes) }
    $t0 = Get-Date
    logman create trace $sess -p 'Microsoft-Windows-Kernel-Network' -o $etl -ets -max 4 2>&1 | Out-Null
    Spin 'Смотрю, кто грузит канал...' $sec
    logman stop $sess -ets 2>&1 | Out-Null
    $el = ((Get-Date) - $t0).TotalSeconds
    $rx = 0.0; $tx = 0.0
    foreach ($x in $ads) {
        $st = Get-NetAdapterStatistics -Name $x.Name
        $rx += [double]$st.ReceivedBytes - $s0[$x.Name][0]
        $tx += [double]$st.SentBytes - $s0[$x.Name][1]
    }
    if ($el -gt 0) { $res.Rx = [math]::Round($rx * 8 / $el / 1e6, 1); $res.Tx = [math]::Round($tx * 8 / $el / 1e6, 1) }
    $bytes = @{}; $total = 0.0
    if ((Test-Path $etl) -and ((Get-Item $etl).Length -gt 0)) {
        tracerpt $etl -o $xml -of XML -y 2>&1 | Out-Null
        if ((Test-Path $xml) -and ((Get-Item $xml).Length -lt 120MB)) {
            $txt = [IO.File]::ReadAllText($xml)
            foreach ($m in [regex]::Matches($txt, '(?s)<Event[ >].*?</Event>')) {
                $ev = $m.Value
                $pm = [regex]::Match($ev, 'Name=.PID.>(\d+)<')
                $sm = [regex]::Match($ev, 'Name=.size.>(\d+)<')
                if (-not ($pm.Success -and $sm.Success)) { continue }
                if ($ev -match 'Name=.daddr.>(127\.|::1<|0\.0\.0\.0)') { continue }
                $pp = [int]$pm.Groups[1].Value
                $bytes[$pp] = [double]$bytes[$pp] + [double]$sm.Groups[1].Value
                $total += [double]$sm.Groups[1].Value
            }
        } else { Dbg 'tracerpt не создал разбор трафика (или он слишком большой)' }
    } else { Dbg 'трассировка Kernel-Network не запустилась' }
    Remove-Item $etl, $xml -Force
    if ($total -gt 0) {
        $svcMap = @{}
        foreach ($sv in (Get-CimInstance Win32_Service | Where-Object { $_.ProcessId -gt 0 })) {
            $kk = [int]$sv.ProcessId
            if (-not $svcMap.ContainsKey($kk)) { $svcMap[$kk] = @() }
            $svcMap[$kk] += $sv.Name
        }
        $all = $res.Rx + $res.Tx
        $list = @()
        foreach ($kk in $bytes.Keys) {
            $pn = (Get-Process -Id $kk).ProcessName
            if (-not $pn) { $pn = "PID $kk" }
            $sa = ''
            if ($svcMap.ContainsKey([int]$kk)) { $sa = @($svcMap[[int]$kk]) -join ',' }
            $ss = ''
            if ($sa) { $ss = (@($svcMap[[int]$kk]) | Select-Object -First 3) -join ', ' }
            $list += [pscustomobject]@{ Pid = $kk; Name = $pn; Svc = $ss; SvcAll = $sa; Mbps = [math]::Round($all * $bytes[$kk] / $total, 1) }
        }
        $res.Procs = @($list | Sort-Object Mbps -Descending | Select-Object -First 6)
        $res.Etw = $true
    }
    return $res
}
function NetCulprits($nl) {
    $cats = [ordered]@{
        torrent  = 'qbittorrent|utorrent|bittorrent|transmission|deluge|vuze|biglybt|tixati'
        cloud    = 'onedrive|dropbox|googledrive|yandex\.?disk|ydisk|megasync|nextcloud|syncthing|pcloud|icloud'
        launcher = 'steam|epicgames|battle\.net|battlenet|eadesktop|eaapp|^origin|ubisoftconnect|^upc$|uplay|galaxyclient|riotclient'
    }
    $msg = @{
        torrent  = @('Торрент-клиент', 'Ограничь скорость раздачи (upload) примерно до 80% от исходящей скорости тарифа, а на время игр и звонков ставь клиент на паузу: полностью занятый канал даёт лаги везде.')
        cloud    = @('Облачная синхронизация', 'Поставь синхронизацию на паузу на время игр и звонков или включи в настройках ограничение скорости: загрузка большого числа файлов забивает канал.')
        launcher = @('Игровой лаунчер', 'Идёт загрузка или раздача игры: включи в настройках лаунчера ограничение скорости или качай в нерабочее время.')
    }
    $adv = 0
    if ($nl.Procs.Count -eq 0) {
        Info 'Точный разбор по процессам недоступен: ищу известные программы по числу соединений.'
        $cnt = @{}
        Get-NetTCPConnection -State Established | ForEach-Object { $cnt[[int]$_.OwningProcess] = 1 + [int]$cnt[[int]$_.OwningProcess] }
        foreach ($kk in @($cnt.Keys)) {
            if ($cnt[$kk] -lt 15 -or $kk -le 4) { continue }
            $pn = (Get-Process -Id $kk).ProcessName
            foreach ($c in $cats.Keys) {
                if ($adv -lt 3 -and $pn -match $cats[$c]) {
                    $adv++
                    Advice ("{0} '{1}' держит много соединений ({2}), возможно грузит канал" -f $msg[$c][0], $pn, $cnt[$kk]) $msg[$c][1]
                    break
                }
            }
        }
        return
    }
    Info 'Больше всего трафика сейчас у:'
    foreach ($p in $nl.Procs) {
        if ($p.Mbps -lt 0.5) { continue }
        $label = $p.Name
        if ($p.Svc) { $label = "$($p.Name) [$($p.Svc)]" }
        Info ("{0}  ≈ {1} Мбит/с" -f $label, $p.Mbps)
        if ($p.SvcAll -match 'DoSvc') { Info '   ↳ Delivery Optimization: загрузка и раздача обновлений Windows'; continue }
        if (($p.SvcAll -match 'wuauserv|BITS|UsoSvc|WaaSMedicSvc') -or ($p.Name -match 'tiworker|musnotification|usoclient|storeexperiencehost')) { Info '   ↳ загрузка обновлений Windows: закончится сама'; continue }
        foreach ($c in $cats.Keys) {
            if ($adv -lt 3 -and $p.Name -match $cats[$c]) {
                $adv++
                Advice ("{0} '{1}' грузит канал (≈ {2} Мбит/с)" -f $msg[$c][0], $p.Name, $p.Mbps) $msg[$c][1]
                break
            }
        }
    }
}
# ======================================================================
#  ТЕСТЫ СТАБИЛЬНОСТИ И ИНСТРУМЕНТЫ WI-FI
# ======================================================================
function IsBogon($ip) {
    if (-not $ip) { return $false }
    return [bool]($ip -match '^(0\.|10\.|127\.|169\.254\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.|100\.(6[4-9]|[7-9]\d|1[01]\d|12[0-7])\.)')
}
function JitOf($l) {
    $a = @($l)
    if ($a.Count -lt 2) { return 0 }
    $s = 0.0
    for ($q = 1; $q -lt $a.Count; $q++) { $s += [math]::Abs([double]$a[$q] - [double]$a[$q - 1]) }
    return [math]::Round($s / ($a.Count - 1), 1)
}
# Тест стабильности: несколько секунд подряд пингует роутер и два внешних адреса, делает DNS-запросы
# и TCP-соединения. Возвращает потери, задержку, джиттер, p95, долю успешных DNS/TCP и общую оценку 0-100.
function StabTest($sec = 20, $gwIp = $null) {
    $pg = New-Object Net.NetworkInformation.Ping
    $ext = @('1.1.1.1', '8.8.8.8')
    $hosts = @()
    if ($gwIp) { $hosts += $gwIp }
    $hosts += $ext
    $dn = @('www.microsoft.com', 'www.wikipedia.org', 'www.cloudflare.com', 'github.com', 'ya.ru', 'www.amazon.com')
    $tp = @(@('1.1.1.1', 443), @('8.8.8.8', 443), @('www.microsoft.com', 443))
    $ticks = New-Object System.Collections.ArrayList
    $i = 0
    $t0 = Get-Date
    while (((Get-Date) - $t0).TotalSeconds -lt $sec) {
        $tk = @{ T = ((Get-Date) - $t0).TotalSeconds; R = @{}; Rtt = @{}; Dns = $null; Tcp = $null; Down = $false }
        $extUp = $false
        foreach ($h in $hosts) {
            $ok = $false; $ms = 0.0
            try {
                $r = $pg.Send($h, 1000)
                if ($r.Status -eq 'Success') { $ok = $true; $ms = [double]$r.RoundtripTime }
            } catch {}
            $tk.R[$h] = $ok; $tk.Rtt[$h] = $ms
            if ($ok -and ($ext -contains $h)) { $extUp = $true }
        }
        # оба внешних адреса молчат одновременно = обрыв линии; ниже решаем, короткий он или нет
        $tk.Down = (-not $extUp)
        if (-not $tk.Down) {
            if ($i % 10 -eq 0) {
                $di = [int]($i / 10) % $dn.Count
                $tk.Dns = [bool](Resolve-DnsName $dn[$di] -DnsOnly -Type A -QuickTimeout)
            }
            if ($i % 15 -eq 7) {
                $ti = [int](($i - 7) / 15) % $tp.Count
                $tg = $tp[$ti]
                $tk.Tcp = [bool](TcpTest $tg[0] $tg[1] 1500)
            }
        }
        [void]$ticks.Add($tk)
        $i++
        $el = [int](((Get-Date) - $t0).TotalSeconds)
        Busy ('Тест стабильности: {0} из {1} с ...' -f $el, $sec)
        Start-Sleep -Milliseconds 250
    }
    BusyEnd
    # Короткие полные провалы внешней связи (до 6 с, не больше двух за замер): сбой провайдера на секунду-другую.
    # Они не говорят ничего о качестве канала и о результате настроек, поэтому не входят в потери и оценку (считаются отдельно).
    $n = $ticks.Count
    $skip = @{}; $blips = 0
    $q = 0
    while ($q -lt $n) {
        if ($ticks[$q].Down) {
            $e = $q
            while (($e + 1) -lt $n -and $ticks[$e + 1].Down) { $e++ }
            $recovered = (($e + 1) -lt $n)
            if ($recovered -and (($ticks[$e + 1].T - $ticks[$q].T) -le 6)) {
                for ($z = $q; $z -le $e; $z++) { $skip[$z] = $true }
                $blips++
            }
            $q = $e + 1
        } else { $q++ }
    }
    if ($blips -gt 2 -or ($n - $skip.Count) -lt 4) { $skip = @{}; $blips = 0 }   # частые обрывы = реальная нестабильность: ничего не скрываем
    $rtt = @{}; $sent = @{}; $lost = @{}
    foreach ($h in $hosts) { $rtt[$h] = New-Object System.Collections.ArrayList; $sent[$h] = 0; $lost[$h] = 0 }
    $dnsN = 0; $dnsOk = 0; $tcpN = 0; $tcpOk = 0
    for ($q = 0; $q -lt $n; $q++) {
        if ($skip.ContainsKey($q)) { continue }
        $tk = $ticks[$q]
        foreach ($h in $hosts) {
            $sent[$h]++
            if ($tk.R[$h]) { [void]$rtt[$h].Add([double]$tk.Rtt[$h]) } else { $lost[$h]++ }
        }
        if ($null -ne $tk.Dns) { $dnsN++; if ($tk.Dns) { $dnsOk++ } }
        if ($null -ne $tk.Tcp) { $tcpN++; if ($tk.Tcp) { $tcpOk++ } }
    }
    $extR = @(); $extSent = 0; $extLost = 0; $jits = @()
    foreach ($h in $ext) {
        $extR += @($rtt[$h]); $extSent += $sent[$h]; $extLost += $lost[$h]
        $jits += (JitOf ($rtt[$h]))
    }
    $loss = 100
    if ($extSent -gt 0) { $loss = [math]::Round(100.0 * $extLost / $extSent, 1) }
    $avg = -1; $p95 = -1; $max = -1
    if ($extR.Count -gt 0) {
        $srt = @($extR | Sort-Object)
        $avg = [int]($extR | Measure-Object -Average).Average
        $p95 = [int]$srt[[int][math]::Floor(0.95 * ($srt.Count - 1))]
        $max = [int]$srt[$srt.Count - 1]
    }
    $jit = 0
    if ($jits.Count -gt 0) { $jit = [math]::Round(($jits | Measure-Object -Average).Average, 1) }
    $gl = -1; $gj = 0; $ga = -1
    if ($gwIp) {
        $gl = 100
        if ($sent[$gwIp] -gt 0) { $gl = [math]::Round(100.0 * $lost[$gwIp] / $sent[$gwIp], 1) }
        $gj = JitOf ($rtt[$gwIp])
        if ($rtt[$gwIp].Count -gt 0) { $ga = [int]($rtt[$gwIp] | Measure-Object -Average).Average }
    }
    $dnsPct = 100; if ($dnsN -gt 0) { $dnsPct = [int](100 * $dnsOk / $dnsN) }
    $tcpPct = 100; if ($tcpN -gt 0) { $tcpPct = [int](100 * $tcpOk / $tcpN) }
    $score = 100 - [math]::Min(50, $loss * 5) - [math]::Min(25, [math]::Max(0, $jit - 5) * 1.5) - [math]::Min(15, [math]::Max(0, $p95 - 80) / 10) - (100 - $dnsPct) * 0.2 - (100 - $tcpPct) * 0.2
    if ($avg -lt 0) { $score = 0 }
    $score = [int][math]::Max(0, [math]::Min(100, $score))
    return [pscustomobject]@{ Score = $score; Loss = $loss; Avg = $avg; P95 = $p95; Max = $max; Jitter = $jit; GwLoss = $gl; GwAvg = $ga; GwJitter = $gj; DnsPct = $dnsPct; TcpPct = $tcpPct; Blips = $blips }
}
function StabPrint($tag, $s) {
    $line = ('Стабильность ({0}): {1}/100  |  потери {2}%  |  задержка {3} мс (p95 {4}, макс {5})  |  джиттер {6} мс' -f $tag, $s.Score, $s.Loss, $s.Avg, $s.P95, $s.Max, $s.Jitter)
    if ($s.Score -ge 85) { Ok $line } elseif ($s.Score -ge 60) { Warn $line } else { Bad $line }
    if ($s.Blips -gt 0) { Info ('Короткие обрывы связи у провайдера в замере: {0} (учтены отдельно и не портят оценку: это сбой линии, а не результат настроек).' -f $s.Blips) }
    $l2 = ('DNS-запросы: {0}% успешно  |  TCP-соединения: {1}% успешно' -f $s.DnsPct, $s.TcpPct)
    if ($s.DnsPct -lt 100 -or $s.TcpPct -lt 100) { Warn $l2 } else { Info $l2 }
    if ($s.GwLoss -ge 0) {
        Info ('До роутера: потери {0}%, ответ {1} мс, джиттер {2} мс' -f $s.GwLoss, $s.GwAvg, $s.GwJitter)
        if ($s.GwLoss -gt 2 -and $s.Loss -gt 2) { Warn 'Потери уже до роутера: виноват Wi-Fi-канал, кабель или сам роутер.' }
        elseif ($s.GwLoss -le 2 -and $s.Loss -gt 2) { Warn 'До роутера чисто, а дальше потери: проблема на линии провайдера.' }
    }
}
# $a заметно хуже $b (порог регрессии для страхующего отката)
function StabWorse($a, $b) {
    $wl = 3; $wj = 20; $ws = 12   # через VPN пороги мягче: туннель сам добавляет шум
    if ($global:softGuard) { $wl = 5; $wj = 35; $ws = 18 }
    return [bool]((($a.Avg -lt 0) -and ($b.Avg -ge 0)) -or ($a.Loss -gt ($b.Loss + $wl)) -or ($a.Jitter -gt [math]::Max($wj, $b.Jitter * 2)) -or ($a.Score -lt ($b.Score - $ws)) -or ($a.TcpPct -lt ($b.TcpPct - 20)) -or ($a.DnsPct -lt ($b.DnsPct - 20)))
}
# $a не хуже $b (строгий критерий: оставить настройку, только если она не ухудшила канал)
function StabKeep($a, $b) {
    $kl = 1; $kf = 1.3; $kj = 2; $ks = 4
    if ($global:softGuard) { $kl = 2; $kf = 1.6; $kj = 6; $ks = 8 }
    return [bool](($a.Avg -ge 0) -and ($a.Loss -le ($b.Loss + $kl)) -and ($a.Jitter -le ($b.Jitter * $kf + $kj)) -and ($a.Avg -le ($b.Avg * $kf + 3)) -and ($a.Score -ge ($b.Score - $ks)))
}
# Wi-Fi шумит: один короткий замер ничего не доказывает. Для честного «до/после» берём среднее из нескольких замеров.
function StabAvg($list) {
    $a = @($list | Where-Object { $_ })
    if ($a.Count -eq 0) { return $null }
    $m = { param($n) [math]::Round((($a | ForEach-Object { [double]$_.$n }) | Measure-Object -Average).Average, 1) }
    $avg = [int](& $m 'Avg')
    if (@($a | Where-Object { $_.Avg -lt 0 }).Count -gt 0) { $avg = -1 }
    return [pscustomobject]@{
        Score = [int](& $m 'Score'); Loss = (& $m 'Loss'); Avg = $avg; P95 = [int](& $m 'P95')
        Max = [int](($a | Measure-Object -Property Max -Maximum).Maximum); Jitter = (& $m 'Jitter')
        GwLoss = (& $m 'GwLoss'); GwAvg = [int](& $m 'GwAvg'); GwJitter = (& $m 'GwJitter')
        DnsPct = [int](& $m 'DnsPct'); TcpPct = [int](& $m 'TcpPct'); Blips = [int](($a | Measure-Object -Property Blips -Sum).Sum)
    }
}
function WifiSample($gwIp, $n = 2, $sec = 10) {
    $r = @()
    for ($q = 0; $q -lt $n; $q++) { $r += StabTest $sec $gwIp }
    return (StabAvg $r)
}
# Для Wi-Fi главное качество «воздуха» до роутера: потери и джиттер до шлюза меряют именно радиоканал, внешние адреса добавляют шум провайдера.
function WifiKeep($a, $b) {
    if (-not (StabKeep $a $b)) { return $false }
    if ($a.GwLoss -ge 0 -and $b.GwLoss -ge 0) {
        if ($a.GwLoss -gt ($b.GwLoss + 1)) { return $false }
        if ($a.GwJitter -gt ($b.GwJitter * 1.3 + 2)) { return $false }
        if ($a.GwAvg -gt ($b.GwAvg * 1.3 + 2)) { return $false }
    }
    return $true
}
# Ждёт, пока адаптер поднимется и появится связь (после перезапуска адаптера); при необходимости переподключает Wi-Fi
function WaitLink($nm, $pf = $null, $sec = 40) {
    $until = (Get-Date).AddSeconds($sec); $tried = $false; $t0 = Get-Date
    do {
        Start-Sleep -Seconds 2
        $ad = Get-NetAdapter -Name $nm
        if ($ad -and ("$($ad.Status)" -eq 'Up')) {
            if ((TcpTest '1.1.1.1' 443 1500) -or (TcpTest '8.8.8.8' 443 1500)) { [void](VpnWait 30); return $true }
        }
        if ($pf -and -not $tried -and (((Get-Date) - $t0).TotalSeconds -gt 12)) {
            $tried = $true
            netsh wlan connect name="$pf" | Out-Null
        }
    } while ((Get-Date) -lt $until)
    return $false
}

# --- Wi-Fi: текущее подключение (работает и на русской, и на английской Windows) ---
function WifiNow {
    $o = netsh wlan show interfaces | Out-String
    if ($o -notmatch 'SSID') { return $null }
    $g = { param($rx) $m = [regex]::Match($o, $rx); if ($m.Success) { $m.Groups[2].Value.Trim() } else { '' } }
    $num = { param($s) $d = 0.0; if ([double]::TryParse(("$s" -replace ',', '.'), [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$d)) { $d } else { 0.0 } }
    $ch = 0; [void][int]::TryParse((& $g '(?m)^\s*(Channel|Канал)\s*:\s*(\d+)'), [ref]$ch)
    $sg = 0; [void][int]::TryParse((& $g '(?m)^\s*(Signal|Сигнал)\s*:\s*(\d+)'), [ref]$sg)
    $bt = & $g '(?m)^\s*(Band|Диапазон)\s*:\s*(.+)$'
    $band = '?'
    if ($bt -match '^6') { $band = '6' }
    elseif ($bt -match '^5') { $band = '5' }
    elseif ($bt -match '^2') { $band = '2.4' }
    elseif ($ch -ge 1 -and $ch -le 14) { $band = '2.4' }
    elseif ($ch -gt 14) { $band = '5' }
    return [pscustomobject]@{
        Ssid    = (& $g '(?m)^\s*(SSID)\s*:\s*(.+)$')
        Bssid   = (& $g '(?m)^\s*(BSSID)\s*:\s*(.+)$')
        Radio   = (& $g '(?m)^\s*(Radio type|Тип радио)\s*:\s*(.+)$')
        Auth    = (& $g '(?m)^\s*(Authentication|Проверка подлинности)\s*:\s*(.+)$')
        Cipher  = (& $g '(?m)^\s*(Cipher|Шифр(?:ование)?)\s*:\s*(.+)$')
        Profile = (& $g '(?m)^\s*(Profile|Профиль)\s*:\s*(.+)$')
        Channel = $ch
        Signal  = $sg
        Band    = $band
        Rx      = (& $num (& $g '(?m)^\s*(Receive rate|Скорость приёма|Скорость приема)[^:]*:\s*([\d\.,]+)'))
        Tx      = (& $num (& $g '(?m)^\s*(Transmit rate|Скорость передачи)[^:]*:\s*([\d\.,]+)'))
    }
}
# Список видимых точек доступа с каналом, диапазоном и уровнем сигнала
function WifiScan {
    $out = @(netsh wlan show networks mode=bssid)
    $list = @(); $ss = ''; $cur = $null
    foreach ($ln in $out) {
        $m = [regex]::Match($ln, '^\s*SSID\s+\d+\s*:\s*(.*)$')
        if ($m.Success) { $ss = $m.Groups[1].Value.Trim(); $cur = $null; continue }
        $m = [regex]::Match($ln, '^\s*BSSID\s+\d+\s*:\s*(\S+)')
        if ($m.Success) {
            $cur = [pscustomobject]@{ Ssid = $ss; Bssid = $m.Groups[1].Value; Signal = 0; Channel = 0; Band = '' }
            $list += $cur
            continue
        }
        if ($cur) {
            $m = [regex]::Match($ln, '^\s*(Signal|Сигнал)\s*:\s*(\d+)')
            if ($m.Success) { $cur.Signal = [int]$m.Groups[2].Value; continue }
            $m = [regex]::Match($ln, '^\s*(Channel|Канал)\s*:\s*(\d+)')
            if ($m.Success) { $cur.Channel = [int]$m.Groups[2].Value; continue }
            $m = [regex]::Match($ln, '^\s*(Band|Диапазон)\s*:\s*(.+)$')
            if ($m.Success) { $cur.Band = $m.Groups[2].Value.Trim(); continue }
        }
    }
    foreach ($x in $list) {
        $b = "$($x.Band)"
        if ($b -match '^6') { $x.Band = '6' }
        elseif ($b -match '^5') { $x.Band = '5' }
        elseif ($b -match '^2') { $x.Band = '2.4' }
        elseif ($x.Channel -ge 1 -and $x.Channel -le 14) { $x.Band = '2.4' }
        elseif ($x.Channel -gt 14) { $x.Band = '5' }
        else { $x.Band = '?' }
    }
    return $list
}
# Индекс загруженности канала: сумма сигналов чужих сетей, которые мешают на этом канале (0 = пусто)
function WifiChanScore($nets, $band, $ch, $mySsid) {
    $s = 0.0
    foreach ($n in $nets) {
        if ($n.Band -ne $band -or $n.Ssid -eq $mySsid) { continue }
        $d = [math]::Abs($n.Channel - $ch)
        if ($band -eq '2.4') { if ($d -le 4) { $s += $n.Signal * (1 - $d / 5.0) } }
        else { if ($d -eq 0) { $s += $n.Signal } elseif ($d -le 4) { $s += $n.Signal * 0.3 } }
    }
    return [int]$s
}
# Выбирает из допустимых значений свойства адаптера то, что подходит под регулярку; возвращает @(отображаемое, реестровое)
function AdvPick($p, $rx) {
    $dv = @($p.ValidDisplayValues); $rv = @($p.ValidRegistryValues)
    if ($dv.Count -eq 0 -or $dv.Count -ne $rv.Count) { return $null }
    for ($q = 0; $q -lt $dv.Count; $q++) {
        $d = "$($dv[$q])" -replace '^\s*\d+\s*[\.\)]\s*', ''
        if ($d -match $rx) { return @("$($dv[$q])", "$($rv[$q])") }
    }
    return $null
}
function UdpStun($srv, $port, $n = 20) {
    $res = [pscustomobject]@{ Srv = $srv; Loss = 100; Avg = -1; Jitter = 0 }
    $u = New-Object Net.Sockets.UdpClient
    try {
        $u.Client.ReceiveTimeout = 800
        $u.Connect($srv, $port)
        $t = @(); $rnd = New-Object Random
        for ($i = 0; $i -lt $n; $i++) {
            $req = New-Object byte[] 20
            $req[1] = 1; $req[4] = 0x21; $req[5] = 0x12; $req[6] = 0xA4; $req[7] = 0x42
            $tid = New-Object byte[] 12; $rnd.NextBytes($tid); [Array]::Copy($tid, 0, $req, 8, 12)
            $sw = [Diagnostics.Stopwatch]::StartNew()
            [void]$u.Send($req, $req.Length)
            try {
                $ep = New-Object Net.IPEndPoint([Net.IPAddress]::Any, 0)
                $rs = $u.Receive([ref]$ep)
                if ($rs.Length -ge 20 -and $rs[0] -eq 1 -and $rs[1] -eq 1) { $t += $sw.Elapsed.TotalMilliseconds }
            } catch {}
            Start-Sleep -Milliseconds 100
        }
        $res.Loss = [int](100 * ($n - $t.Count) / $n)
        if ($t.Count) { $res.Avg = [int](($t | Measure-Object -Average).Average) }
        if ($t.Count -gt 1) { $d = 0; for ($q = 1; $q -lt $t.Count; $q++) { $d += [math]::Abs($t[$q] - $t[$q - 1]) }; $res.Jitter = [int][math]::Round($d / ($t.Count - 1)) }
    } catch {} finally { $u.Close() }
    return $res
}
# Поиск активных VPN: сторонние клиенты (WireGuard, OpenVPN, WARP и др.) и встроенные подключения Windows.
# Full = весь трафик идёт через туннель (маршрут по умолчанию или пара 0.0.0.0/1 + 128.0.0.0/1 через VPN-интерфейс).
function VpnScan {
    $res = [pscustomobject]@{ List = @(); Full = $false; Cons = @() }
    $list = @()
    foreach ($x in @(Get-NetAdapter | Where-Object { $_.Status -eq 'Up' -and ("$($_.InterfaceDescription) $($_.Name)" -match $global:vpnRx) })) {
        $list += [pscustomobject]@{ Name = $x.Name; ifIndex = $x.ifIndex; Desc = "$($x.InterfaceDescription)"; Built = $false }
    }
    $cons = @(@(Get-VpnConnection) + @(Get-VpnConnection -AllUserConnection) | Where-Object { $_ })
    foreach ($vc in $cons) {
        if ("$($vc.ConnectionStatus)" -ne 'Connected') { continue }
        $ni = Get-NetIPInterface -InterfaceAlias $vc.Name -AddressFamily IPv4
        if ($ni -and -not ($list | Where-Object { $_.ifIndex -eq $ni.ifIndex })) {
            $list += [pscustomobject]@{ Name = $vc.Name; ifIndex = $ni.ifIndex; Desc = "Windows VPN ($($vc.TunnelType))"; Built = $true }
        }
    }
    $idx = @($list | ForEach-Object { $_.ifIndex })
    if ($idx.Count) {
        $res.Full = [bool](@(Get-NetRoute -AddressFamily IPv4 | Where-Object { (@('0.0.0.0/0', '0.0.0.0/1', '128.0.0.0/1') -contains $_.DestinationPrefix) -and ($idx -contains $_.ifIndex) }).Count)
    }
    $res.List = $list; $res.Cons = $cons
    return $res
}
# Ждёт возвращения VPN после перезапуска адаптеров; встроенные подключения Windows пробует поднять сам (rasdial)
function VpnWait($sec = 40) {
    if (@($global:vpnKeep).Count -eq 0) { return $true }
    $until = (Get-Date).AddSeconds($sec); $tried = @{}
    do {
        $allUp = $true
        foreach ($v in @($global:vpnKeep)) {
            $up = $false
            if ($v.Built) {
                $vc = Get-VpnConnection -Name $v.Name
                if (-not $vc) { $vc = Get-VpnConnection -Name $v.Name -AllUserConnection }
                $up = [bool]($vc -and "$($vc.ConnectionStatus)" -eq 'Connected')
                if (-not $up -and -not $tried.ContainsKey($v.Name)) { $tried[$v.Name] = $true; rasdial "$($v.Name)" | Out-Null; Start-Sleep -Seconds 3 }
            }
            else {
                $ad = Get-NetAdapter -Name $v.Name
                $up = [bool]($ad -and "$($ad.Status)" -eq 'Up')
            }
            if (-not $up) { $allUp = $false }
        }
        if ($allUp) { Start-Sleep -Seconds 2; return $true }
        Start-Sleep -Seconds 2
    } while ((Get-Date) -lt $until)
    return $false
}
# Снижение MTU VPN-туннеля с проверкой и записью в журнал отката
function VpnMtuFix($vi, $vn, $new) {
    AutoFix "MTU VPN-туннеля '$vn'" "MTU туннеля '$vn' больше, чем проходит через него ($new): пакеты теряются, сайты, мессенджеры и звонки зависают" {
        (Get-NetIPInterface -InterfaceIndex $vi -AddressFamily IPv4).NlMtu -gt $new
    } {
        MtuSet $vi $vn $new
    } "MTU VPN-туннеля '$vn' установлен в $new (держится до переподключения VPN; для постоянного значения укажи MTU $new в настройках VPN-клиента)"
}
# ----------------------------------------------------------------------
# Заставка: глаз из символов кода этого же скрипта (~13 с, полноэкранное окно): моргает, смотрит по сторонам, зелёная радужка, полёт в зрачок. Любая клавиша или клик - пропустить.
# Отключить совсем: переменная окружения YKYC_NOANIM=1. Любая ошибка заставки молча игнорируется.
# ----------------------------------------------------------------------
$global:introSrc = @'
using System;
using System.Text;
using System.Diagnostics;
using System.Threading;
using System.Runtime.InteropServices;

public static class YkIntro
{
    [DllImport("kernel32.dll")] static extern IntPtr GetStdHandle(int n);
    [DllImport("kernel32.dll")] static extern bool GetConsoleMode(IntPtr h, out int m);
    [DllImport("kernel32.dll")] static extern bool SetConsoleMode(IntPtr h, int m);

    const string ESC = "\u001b";
    const string Heavy = "#@%&MWB8mw";
    const string StarCh = ".+*:'";

    // геометрия глаза (в долях половины ширины глаза)
    const double HU = 0.42;   // раскрытие верхнего века
    const double HL = 0.30;   // раскрытие нижнего века
    const double RI = 0.31;   // радиус радужки

    public static bool EnableVt()
    {
        try
        {
            IntPtr h = GetStdHandle(-11);
            int m;
            if (!GetConsoleMode(h, out m)) return false;
            if ((m & 4) != 0) return true;
            return SetConsoleMode(h, m | 4);
        }
        catch (Exception) { return false; }
    }

    static double Ss(double a, double b, double x)
    {
        double t = (x - a) / (b - a);
        if (t < 0) t = 0;
        if (t > 1) t = 1;
        return t * t * (3 - 2 * t);
    }

    static double Lerp(double a, double b, double t) { return a + (b - a) * t; }

    static double Cl(double v) { return v < 0 ? 0 : (v > 1 ? 1 : v); }

    static double Pulse(double t, double c, double w) { double d = (t - c) / w; return Math.Exp(-d * d); }

    static int Cq(double v)
    {
        int q = (int)Math.Round(v / 255.0 * 5.0);
        if (q < 0) q = 0;
        if (q > 5) q = 5;
        return q;
    }

    static int Q(double r, double g, double b) { return 16 + 36 * Cq(r) + 6 * Cq(g) + Cq(b); }

    // профиль века: 1 в центре, 0 в уголках
    static double Sh(double u)
    {
        double t = 1.0 - u * u;
        if (t <= 0) return 0;
        return Math.Pow(t, 0.75);
    }

    static void Overlay(char[] oc, int[] ocol, int[] obg, int W, int row, string txt, int vis, double r, double g, double b, double k)
    {
        if (txt == null) return;
        int s = (W - txt.Length) / 2;
        if (s < 0) s = 0;
        int ci = Q(r * k, g * k, b * k);
        if (ci == 16) return;
        for (int j = 0; j < txt.Length && j < vis; j++)
        {
            if (s + j >= W) break;
            if (txt[j] == ' ') continue;
            oc[row * W + s + j] = txt[j];
            ocol[row * W + s + j] = ci;
            obg[row * W + s + j] = 16;
        }
    }

    // цвет точки глаза в локальных координатах (u,v); возвращает тип: 0 кожа, 1 белок, 2 радужка, 3 зрачок/космос, 4 сердце, 5 ресницы
    static int Pix(double u, double v, double gu, double gv, double rp, double o, double spT, double beat, out double r, out double g, out double b)
    {
        double au = Math.Abs(u);
        double s = Sh(u);
        double topY = -HU * s + (HU + 0.6 * HL) * s * (1.0 - o);
        double botY = HL * s * (0.6 + 0.4 * o);
        int tag = 0;

        // кожа
        double ks = Ss(0.3, 1.2, Math.Abs(v));
        r = Lerp(214, 196, ks); g = Lerp(168, 146, ks); b = Lerp(144, 130, ks);

        if (au < 1.0)
        {
            // розовые тени на веке и складка
            double s2 = Sh(u * 0.93);
            double crease = topY - 0.16 * s2 - 0.03;
            if (v < topY && v > crease)
            {
                double m = Ss(crease, crease + 0.05, v) * 0.75;
                r = Lerp(r, 226, m); g = Lerp(g, 156, m); b = Lerp(b, 158, m);
            }
            if (Math.Abs(v - crease) < 0.014)
            {
                double m2 = 0.85 * s2;
                r = Lerp(r, 150, m2); g = Lerp(g, 92, m2); b = Lerp(b, 94, m2);
            }
        }

        // бровь
        if (au < 1.1)
        {
            double yb = -0.80 + 0.10 * u * u - 0.07 * u + 0.05 * (1.0 - o);
            double th = 0.07 * Cl(1.4 - 1.3 * Math.Abs(u + 0.15));
            if (Math.Abs(v - yb) < th)
            {
                double hk = 0.75 + 0.25 * Math.Sin(u * 70.0 + v * 25.0);
                r = 62 * hk; g = 40 * hk; b = 36 * hk;
                tag = 5;
            }
        }

        bool inEye = au < 1.0 && v > topY && v < botY;

        if (au < 1.0 && !inEye)
        {
            // линия верхнего века и нижнего века
            double thick = 0.040 * s + 0.012;
            if (v <= topY + 0.004 && v > topY - thick) { r = 34; g = 20; b = 28; tag = 5; }
            else if (v >= botY - 0.004 && v < botY + 0.010 * s + 0.005) { r = 110; g = 70; b = 70; tag = 5; }

            // верхние ресницы
            double h = topY - v;
            double L = 0.17 * Sh(u * 0.95);
            if (h > 0 && h < L)
            {
                double ph = (u + 0.9 * u * h) * 36.0;
                double idx = Math.Floor(ph);
                double f = ph - idx;
                double len = L * (0.65 + 0.35 * Math.Sin(idx * 2.399));
                if (h < len && f < 0.30 * (1.0 - h / len) + 0.05) { r = 40; g = 24; b = 32; tag = 5; }
            }
            // нижние ресницы
            double h2 = v - botY;
            double L2 = 0.08 * Sh(u);
            if (h2 > 0 && h2 < L2)
            {
                double ph2 = u * 30.0 - 0.8 * u * h2 * 30.0;
                double idx2 = Math.Floor(ph2);
                double f2 = ph2 - idx2;
                double len2 = L2 * (0.6 + 0.4 * Math.Sin(idx2 * 1.7));
                if (h2 < len2 && f2 < 0.20) { r = 72; g = 42; b = 46; tag = 5; }
            }
        }

        if (!inEye) return tag;

        // белок глаза
        double dt = v - topY;
        double db = botY - v;
        double sh = 1.0 - 0.38 * Math.Exp(-dt / 0.06) - 0.14 * Math.Exp(-db / 0.05) - 0.25 * au * au * au * au;
        double sr = 236, sg = 235, sb = 240;
        double mc = Ss(0.80, 0.98, -u);
        sr = Lerp(sr, 224, mc); sg = Lerp(sg, 150, mc); sb = Lerp(sb, 150, mc);
        double mc2 = Ss(0.88, 0.99, u) * 0.5;
        sr = Lerp(sr, 225, mc2); sg = Lerp(sg, 170, mc2); sb = Lerp(sb, 170, mc2);
        r = sr * sh; g = sg * sh; b = sb * sh;
        tag = 1;

        // радужка (зелёная)
        double dx = u - gu;
        double dy = v - gv;
        double d = Math.Sqrt(dx * dx + dy * dy);
        if (d < RI + 0.012)
        {
            double edge = 1.0 - Ss(RI - 0.012, RI + 0.008, d);
            double t = d / RI;
            double ang = Math.Atan2(dy, dx);
            double fib = 0.5 + 0.5 * Math.Sin(ang * 28.0 + 2.0 * Math.Sin(ang * 5.0));
            double ir, ig, ib, m;
            if (t < 0.62) { m = t / 0.62; ir = Lerp(140, 60, m); ig = Lerp(225, 175, m); ib = Lerp(90, 70, m); }
            else if (t < 0.88) { m = (t - 0.62) / 0.26; ir = Lerp(60, 22, m); ig = Lerp(175, 105, m); ib = Lerp(70, 55, m); }
            else { m = (t - 0.88) / 0.12; ir = Lerp(22, 5, m); ig = Lerp(105, 45, m); ib = Lerp(55, 25, m); }
            double fk = 0.80 + 0.30 * fib;
            double shI = 1.0 - 0.55 * Math.Exp(-dt / 0.07);
            ir = ir * fk * shI; ig = ig * fk * shI; ib = ib * fk * shI;
            r = Lerp(r, ir, edge); g = Lerp(g, ig, edge); b = Lerp(b, ib, edge);
            tag = 2;

            // зрачок
            if (d < rp + 0.006)
            {
                double pa = 1.0 - Ss(rp - 0.005, rp + 0.005, d);
                // чёрный зрачок с бликом
                double gx = u - (gu - 0.40 * rp);
                double gy = v - (gv - 0.45 * rp);
                double gd = Math.Sqrt(gx * gx + gy * gy) / (0.30 * rp);
                double gl = (1.0 - spT) * Math.Exp(-gd * gd * 2.0) * 0.9;
                double pr = Lerp(10, 235, gl), pg = Lerp(10, 240, gl), pb = Lerp(16, 255, gl);
                if (spT > 0)
                {
                    // космос внутри зрачка
                    double qx = dx / rp;
                    double qy = dy / rp;
                    double n = 0.5 + 0.5 * Math.Sin(qx * 3.0 + 1.0) * Math.Sin(qy * 2.5 - 0.5);
                    double vg = 1.0 - 0.5 * Ss(0.6, 1.0, Math.Sqrt(qx * qx + qy * qy));
                    double cr = (16 + 40 * n) * vg, cg = (8 + 14 * n) * vg, cb = (40 + 55 * n) * vg;
                    // сердце
                    double hs = 0.20 * (1.0 + beat);
                    double X = qx / hs;
                    double Y = -qy / hs + 0.12;
                    double A = X * X + Y * Y - 1.0;
                    double F = A * A * A - X * X * Y * Y * Y;
                    bool heart = false;
                    if (F <= 0)
                    {
                        double hh = Math.Exp(-((X + 0.5) * (X + 0.5) + (Y - 0.55) * (Y - 0.55)) / 0.15);
                        double f3 = Ss(-0.35, 0.0, F);
                        double hr = Lerp(236, 255, hh * 0.85), hg = Lerp(64, 205, hh * 0.85), hb = Lerp(134, 228, hh * 0.85);
                        hr *= 1.0 - 0.30 * f3; hg *= 1.0 - 0.30 * f3; hb *= 1.0 - 0.30 * f3;
                        double ha = Ss(0.3, 0.7, spT);
                        cr = Lerp(cr, hr, ha); cg = Lerp(cg, hg, ha); cb = Lerp(cb, hb, ha);
                        heart = ha > 0.5;
                    }
                    pr = Lerp(pr, cr, spT); pg = Lerp(pg, cg, spT); pb = Lerp(pb, cb, spT);
                    tag = heart ? 4 : 3;
                }
                else tag = 3;
                r = Lerp(r, pr, pa); g = Lerp(g, pg, pa); b = Lerp(b, pb, pa);
                if (pa < 0.5) tag = 2;
            }
        }
        return tag;
    }

    public static void Run(string code, int W, int H, int left, int top, double seconds, string title, string subtitle)
    {
        if (code == null) code = "";
        StringBuilder pb = new StringBuilder();
        bool lastSp = true;
        for (int k = 0; k < code.Length; k++)
        {
            char c0 = code[k];
            if (c0 <= ' ') { if (!lastSp) { pb.Append(' '); lastSp = true; } }
            else if (c0 < (char)127) { pb.Append(c0); lastSp = false; }
        }
        string fbk = "function Get-NetAdapter { param($Name) $x = 0x1F; foreach ($a in $list) { Set-Item -Path $p } } ";
        if (pb.Length < 2000) { while (pb.Length < 4000) pb.Append(fbk); }
        StringBuilder nb = new StringBuilder();
        for (int k = 0; k < pb.Length; k++) { if (pb[k] != ' ') nb.Append(pb[k]); }
        char[] poolNS = nb.ToString().ToCharArray();
        int nlen = poolNS.Length;

        int N = W * H;
        double xr = W / (2.0 * H);
        double a = Math.Min(xr * 0.92, 0.85);
        if (a < 0.5) a = 0.5;
        double[] PU = new double[N];
        double[] PV = new double[N];
        double[] RN = new double[N];
        double[] RN2 = new double[N];
        Random rng = new Random(7);
        for (int r = 0; r < H; r++)
        {
            for (int c = 0; c < W; c++)
            {
                int i = r * W + c;
                PU[i] = (c + 0.5 - W / 2.0) / H / a;
                PV[i] = (r + 0.5 - H / 2.0) * 2.0 / H / a;
                RN[i] = rng.NextDouble();
                RN2[i] = rng.NextDouble();
            }
        }
        double rpMax = 0.16;
        double zmax = Math.Sqrt(xr * xr + 1.0) / a / rpMax * 1.15;
        double lzm = Math.Log(zmax);

        char[] outCh = new char[N];
        int[] outCol = new int[N];
        int[] outBg = new int[N];
        StringBuilder sb = new StringBuilder(N * 16);
        Stopwatch sw = Stopwatch.StartNew();
        int off = 1234;

        try
        {
            Console.Out.Write(ESC + "[0m" + ESC + "[2J" + ESC + "[?25l");
            while (true)
            {
                double el = sw.Elapsed.TotalSeconds;
                if (el >= seconds) break;
                double tau = el / seconds;

                int scroll = (int)(tau * 30);
                double fade = 1.0 - Ss(0.955, 1.0, tau);
                double cov = Ss(0.0, 0.06, tau);

                // камера: влетаем в зрачок и обратно
                double zs = Ss(0.34, 0.54, tau) - Ss(0.68, 0.80, tau);
                double z = Math.Exp(zs * lzm);
                double rp = 0.125 + 0.035 * zs;
                double spT = Ss(0.12, 0.55, zs);

                // взгляд бродит, потом возвращается в центр
                double gw = Ss(0.10, 0.15, tau) * (1.0 - Ss(0.30, 0.35, tau));
                double gu = gw * 0.30 * Math.Sin(tau * 24.0 + 0.5 * Math.Sin(tau * 7.0));
                double gv = gw * 0.045 * Math.Sin(tau * 17.0 + 1.0);
                double cu = gu * zs;
                double cv = gv * zs;

                // открытие глаза и моргания
                double cl = Math.Min(1.0, 1.7 * Math.Max(Pulse(tau, 0.20, 0.007), Math.Max(Pulse(tau, 0.285, 0.007), Pulse(tau, 0.815, 0.007))));
                double o = Ss(0.045, 0.11, tau) * (1.0 - cl) * (1.0 - Ss(0.935, 0.955, tau));
                double beat = 0.05 * Math.Sin(tau * 75.0);

                for (int r = 0; r < H; r++)
                {
                    for (int c = 0; c < W; c++)
                    {
                        int i = r * W + c;
                        if (RN[i] > cov) { outCh[i] = ' '; outCol[i] = 16; outBg[i] = 16; continue; }

                        double wu = cu + PU[i] / z;
                        double wv = cv + PV[i] / z;
                        double fr, fg, fb;
                        int tag = Pix(wu, wv, gu, gv, rp, o, spT, beat, out fr, out fg, out fb);

                        int baseIdx = off + (r + scroll) * W + c;
                        char oc = poolNS[baseIdx % nlen];
                        double kk = 0.78 + 0.22 * RN2[i];
                        fr *= kk; fg *= kk; fb *= kk;
                        double tr = -1, tg = 0, tb = 0;

                        if (tag == 4) { oc = Heavy[(baseIdx * 7) % 10]; }
                        else if (tag == 3 && spT > 0.5 && RN2[i] > 0.95)
                        {
                            double tw = 0.5 + 0.5 * Math.Sin(tau * 40.0 + RN[i] * 6.28);
                            double k4 = 0.35 + 0.65 * tw;
                            tr = 200 * k4; tg = 205 * k4; tb = 255 * k4;
                            oc = StarCh[((int)(RN[i] * 50.0)) % 5];
                        }

                        if (tr < 0)
                        {
                            double lum = (fr + fg + fb) / 3.0;
                            if (lum > 90) { tr = fr * 0.62; tg = fg * 0.62; tb = fb * 0.62; }
                            else { tr = Math.Min(255.0, fr * 1.4 + 22); tg = Math.Min(255.0, fg * 1.4 + 22); tb = Math.Min(255.0, fb * 1.4 + 22); }
                        }
                        int cbg = Q(fr * fade, fg * fade, fb * fade);
                        int cfg = Q(tr * fade, tg * fade, tb * fade);
                        if (cbg == 16 && cfg == 16) { outCh[i] = ' '; outCol[i] = 16; outBg[i] = 16; }
                        else { outCh[i] = oc; outCol[i] = cfg; outBg[i] = cbg; }
                    }
                }

                double ta = Ss(0.82, 0.88, tau);
                if (ta > 0 && H >= 6)
                {
                    int tv = (int)(Ss(0.82, 0.92, tau) * (title.Length + 1));
                    int sv = (int)(Ss(0.88, 0.95, tau) * (subtitle.Length + 1));
                    double shim = 0.85 + 0.15 * Math.Sin(tau * 90.0);
                    Overlay(outCh, outCol, outBg, W, H - 3, title, tv, 255, 240, 220, ta * fade * shim);
                    Overlay(outCh, outCol, outBg, W, H - 1, subtitle, sv, 235, 225, 225, ta * fade);
                }

                sb.Length = 0;
                int last = -2;
                for (int r = 0; r < H; r++)
                {
                    sb.Append(ESC).Append('[').Append(top + r).Append(';').Append(left).Append('H');
                    for (int c = 0; c < W; c++)
                    {
                        int i = r * W + c;
                        int k5 = outCol[i];
                        int kb = outBg[i];
                        int key = k5 * 512 + kb;
                        if (key != last) { sb.Append(ESC).Append("[38;5;").Append(k5).Append(";48;5;").Append(kb).Append('m'); last = key; }
                        sb.Append(outCh[i]);
                    }
                }
                Console.Out.Write(sb.ToString());

                try { if (Console.KeyAvailable) { Console.ReadKey(true); break; } } catch (Exception) { }
                double spent = sw.Elapsed.TotalSeconds - el;
                if (spent < 0.025) Thread.Sleep((int)((0.025 - spent) * 1000.0));
            }
        }
        finally
        {
            try { Console.Out.Write(ESC + "[0m" + ESC + "[2J" + ESC + "[H" + ESC + "[?25h"); } catch (Exception) { }
        }
    }
}
'@
$global:eyeSrc = @'
using System;
using System.Text;
using System.Drawing;
using System.Drawing.Imaging;
using System.Drawing.Text;
using System.Windows.Forms;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Threading;
using System.Threading.Tasks;

public static class YkEye
{
    [DllImport("user32.dll")] static extern bool SetProcessDPIAware();
    [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr h);

    const string Heavy = "#@%&MWB8mw";
    const string StarCh = ".+*:'";
    const int BLK = unchecked((int)0xFF000000);
    const double HU = 0.42;
    const double HL = 0.30;
    const double RI = 0.31;

    static double Ss(double a, double b, double x)
    {
        double t = (x - a) / (b - a);
        if (t < 0) t = 0;
        if (t > 1) t = 1;
        return t * t * (3 - 2 * t);
    }

    static double Lerp(double a, double b, double t) { return a + (b - a) * t; }

    static double Pulse(double t, double c, double w) { double d = (t - c) / w; return Math.Exp(-d * d); }

    static double Hash(double x)
    {
        double h = Math.Sin(x * 12.9898) * 43758.5453;
        return h - Math.Floor(h);
    }

    // профиль века: 1 в центре, 0 в уголках
    static double Sh(double x)
    {
        double t = 1.0 - x * x;
        if (t <= 0) return 0;
        return Math.Pow(t, 0.75);
    }

    // цвет точки в локальных координатах (u,v), половина ширины глаза = 1.
    // Тип: 0 кожа, 1 белок, 2 радужка, 3 зрачок/космос, 4 сердце, 5 ресницы/бровь
    static int Pix(double u, double v, double gu, double gv, double rp, double o, double spT, double beat, out double r, out double g, out double b)
    {
        double au = Math.Abs(u);
        double ve = v - 0.03 + 0.16 * u;
        double uu = (u + 0.10) / (u < -0.10 ? 0.90 : 1.10);
        double su = Sh(uu);
        double ul = (u - 0.05) / (u < 0.05 ? 1.05 : 0.95);
        double sl = Sh(ul);
        double yc = 0.10 * sl;
        double topY = Lerp(yc, -HU * su, o);
        double botY = Lerp(yc, HL * sl, o);
        int tag = 0;

        // кожа
        double kv = Ss(-0.9, -0.45, v);
        double kd = Ss(0.35, 0.95, v);
        r = Lerp(228, 206, kv) * (1.0 - 0.14 * kd);
        g = Lerp(186, 160, kv) * (1.0 - 0.16 * kd);
        b = Lerp(154, 132, kv) * (1.0 - 0.16 * kd);

        // розовое веко и складка
        if (au < 1.0)
        {
            double sc2 = Sh(uu * 0.97);
            double creaseY = topY - 0.22 * sc2 - 0.02;
            if (ve < topY && ve > creaseY)
            {
                double m = Ss(creaseY, creaseY + 0.07, ve) * 0.80;
                r = Lerp(r, 208, m); g = Lerp(g, 132, m); b = Lerp(b, 140, m);
                double ms = Ss(topY - 0.09, topY, ve) * 0.45;
                r = Lerp(r, 120, ms); g = Lerp(g, 70, ms); b = Lerp(b, 95, ms);
            }
            if (Math.Abs(ve - creaseY) < 0.013)
            {
                double m2 = 0.8 * sc2;
                r = Lerp(r, 140, m2); g = Lerp(g, 84, m2); b = Lerp(b, 88, m2);
            }
        }

        // бровь
        double bt = (u + 0.9) / 1.95;
        if (bt > 0 && bt < 1)
        {
            double yb = -0.60 - 0.16 * u + 0.10 * u * u + 0.05 * (1.0 - o);
            double th = 0.15 * Math.Pow(Math.Sin(3.14159265 * bt), 0.7) * (1.0 - 0.45 * bt) * (0.85 + 0.15 * Math.Sin(u * 47.0));
            double dd = v - yb;
            double ad = Math.Abs(dd);
            if (ad < th)
            {
                double hair = 0.65 + 0.35 * Math.Sin(u * 55.0 + dd * 9.0 + Math.Sin(u * 11.0) * 2.0);
                double fa = (1.0 - Ss(th * 0.55, th, ad)) * 0.92;
                r = Lerp(r, 78 * hair, fa); g = Lerp(g, 50 * hair, fa); b = Lerp(b, 50 * hair, fa);
                tag = 5;
            }
        }

        bool inEye = au < 1.0 && ve > topY && ve < botY;

        if (au < 1.0 && !inEye)
        {
            // подводка и ресницы
            double lw = (0.028 + 0.060 * Ss(-0.6, 0.9, u)) * Math.Pow(su, 0.35);
            if (ve <= topY + 0.004 && ve > topY - lw) { r = 30; g = 17; b = 32; tag = 5; }
            else if (ve >= botY - 0.004 && ve < botY + 0.014 * Math.Pow(sl, 0.4) + 0.004) { r = 120; g = 74; b = 82; tag = 5; }

            double h = topY - ve;
            double lmax = (0.10 + 0.22 * Ss(-0.6, 0.8, u)) * Math.Pow(su, 0.5);
            if (h > 0 && h < lmax * 1.3)
            {
                double tilt = -0.2 + 1.3 * Ss(-0.6, 0.9, u);
                double ph = (u - tilt * h) * 17.0;
                double idx = Math.Floor(ph);
                double f = ph - idx;
                double len = lmax * (0.7 + 0.3 * Hash(idx * 1.37));
                if (h < len && f < 0.34 * (1.0 - h / len) + 0.06) { r = 36; g = 21; b = 38; tag = 5; }
            }
            double h2 = ve - botY;
            double l2 = (0.07 + 0.10 * Ss(-0.4, 0.6, u)) * Math.Pow(sl, 0.5);
            if (h2 > 0 && h2 < l2 * 1.3)
            {
                double ph2 = (u + 0.3 * h2) * 15.0;
                double idx2 = Math.Floor(ph2);
                double f2 = ph2 - idx2;
                double len2 = l2 * (0.7 + 0.3 * Hash(idx2 * 2.11 + 5.0));
                if (h2 < len2 && f2 < 0.26 * (1.0 - h2 / len2) + 0.05) { r = 62; g = 37; b = 50; tag = 5; }
            }
        }

        if (!inEye) return tag;

        // белок глаза
        double dt = ve - topY;
        double db = botY - ve;
        double sh = 1.0 - 0.55 * Math.Exp(-dt / 0.05) - 0.12 * Math.Exp(-db / 0.05) - 0.28 * au * au * au * au;
        double sr = 240, sg = 238, sb = 244;
        double mc = Ss(0.76, 0.98, -u);
        sr = Lerp(sr, 232, mc); sg = Lerp(sg, 150, mc); sb = Lerp(sb, 152, mc);
        double mc2 = Ss(0.90, 1.0, u) * 0.4;
        sr = Lerp(sr, 228, mc2); sg = Lerp(sg, 175, mc2); sb = Lerp(sb, 175, mc2);
        r = sr * sh; g = sg * sh; b = sb * sh;
        tag = 1;

        // радужка (зелёная): круг в мировых координатах, центр лежит на линии глаза
        double gvw = gv + 0.03 - 0.16 * gu;
        double dx = u - gu;
        double dy = v - gvw;
        double d = Math.Sqrt(dx * dx + dy * dy);
        if (d < RI + 0.012)
        {
            double edge = 1.0 - Ss(RI - 0.010, RI + 0.008, d);
            double t = d / RI;
            double ang = Math.Atan2(dy, dx);
            double fib = 0.5 + 0.5 * Math.Sin(ang * 34.0 + 3.0 * Math.Sin(ang * 7.0) + t * 5.0);
            double fib2 = 0.5 + 0.5 * Math.Sin(ang * 71.0 + 1.7);
            double ir, ig, ib, m;
            if (t < 0.55) { m = t / 0.55; ir = Lerp(150, 70, m); ig = Lerp(235, 185, m); ib = Lerp(95, 65, m); }
            else if (t < 0.86) { m = (t - 0.55) / 0.31; ir = Lerp(70, 22, m); ig = Lerp(185, 110, m); ib = Lerp(65, 45, m); }
            else { m = (t - 0.86) / 0.14; ir = Lerp(22, 6, m); ig = Lerp(110, 40, m); ib = Lerp(45, 20, m); }
            double fk = 0.62 + 0.45 * fib + 0.18 * fib2 * (1.0 - t);
            double cring = Math.Exp(-((t - 0.52) / 0.07) * ((t - 0.52) / 0.07)) * 45.0;
            double shI = 1.0 - 0.60 * Math.Exp(-dt / 0.09);
            double lit = 1.0 + 0.30 * Ss(-0.3, 1.0, dy / RI) * (1.0 - t);
            ir = (ir * fk + cring) * shI * lit;
            ig = (ig * fk + cring) * shI * lit;
            ib = (ib * fk + cring * 0.4) * shI * lit;
            r = Lerp(r, ir, edge); g = Lerp(g, ig, edge); b = Lerp(b, ib, edge);
            tag = 2;

            // зрачок
            if (d < rp + 0.006)
            {
                double pa = 1.0 - Ss(rp - 0.005, rp + 0.005, d);
                double gx = u - (gu - 0.38 * rp);
                double gy = v - (gvw - 0.42 * rp);
                double gd = Math.Sqrt(gx * gx + gy * gy) / (0.55 * rp);
                double gl = (1.0 - spT) * Math.Exp(-gd * gd * 1.6) * 0.62;
                double pe = 16.0 * Ss(0.5, 1.0, d / rp);
                double pr = Lerp(14 + pe, 165, gl), pg = Lerp(14 + pe, 165, gl), pb = Lerp(18 + pe, 170, gl);
                if (spT > 0)
                {
                    double qx = dx / rp;
                    double qy = dy / rp;
                    double n = 0.5 + 0.5 * Math.Sin(qx * 3.0 + 1.0) * Math.Sin(qy * 2.5 - 0.5);
                    double vg = 1.0 - 0.5 * Ss(0.6, 1.0, Math.Sqrt(qx * qx + qy * qy));
                    double cr = (16 + 40 * n) * vg, cg = (8 + 14 * n) * vg, cb = (40 + 55 * n) * vg;
                    double hs = 0.20 * (1.0 + beat);
                    double X = qx / hs;
                    double Y = -qy / hs + 0.12;
                    double A = X * X + Y * Y - 1.0;
                    double F = A * A * A - X * X * Y * Y * Y;
                    bool heart = false;
                    if (F <= 0)
                    {
                        double hh = Math.Exp(-((X + 0.5) * (X + 0.5) + (Y - 0.55) * (Y - 0.55)) / 0.15);
                        double f3 = Ss(-0.35, 0.0, F);
                        double hr = Lerp(236, 255, hh * 0.85), hg = Lerp(64, 205, hh * 0.85), hb = Lerp(134, 228, hh * 0.85);
                        hr *= 1.0 - 0.30 * f3; hg *= 1.0 - 0.30 * f3; hb *= 1.0 - 0.30 * f3;
                        double ha = Ss(0.3, 0.7, spT);
                        cr = Lerp(cr, hr, ha); cg = Lerp(cg, hg, ha); cb = Lerp(cb, hb, ha);
                        heart = ha > 0.5;
                    }
                    pr = Lerp(pr, cr, spT); pg = Lerp(pg, cg, spT); pb = Lerp(pb, cb, spT);
                    tag = heart ? 4 : 3;
                }
                else tag = 3;
                r = Lerp(r, pr, pa); g = Lerp(g, pg, pa); b = Lerp(b, pb, pa);
                if (pa < 0.5) tag = 2;
            }
        }
        return tag;
    }

    sealed class St
    {
        public int cols, rows, cw, ch, bw, bh, plen, pixShift;
        public int[] pix;
        public double[] PU, PV, RN, RN2;
        public byte[][] gl;
        public char[] pool;
        public double tau, cov, fade, cu, cv, z, gu, gv, rp, o, spT, beat;
    }

    [DllImport("winmm.dll")] static extern uint timeBeginPeriod(uint period);
    [DllImport("winmm.dll")] static extern uint timeEndPeriod(uint period);
    [DllImport("user32.dll")] static extern IntPtr GetDC(IntPtr hwnd);
    [DllImport("user32.dll")] static extern int ReleaseDC(IntPtr hwnd, IntPtr dc);
    [DllImport("gdi32.dll")] static extern int GetDeviceCaps(IntPtr dc, int index);

    static int Cb(double v)
    {
        if (v < 0) return 0;
        if (v > 255) return 255;
        return (int)v;
    }

    // Одна строка клеток. Прокрутка идёт по пикселям: каждый пиксель берёт
    // строку символа из общей ленты, поэтому текст плывёт плавно, без скачков.
    static void Row(St s, int r)
    {
        int ch = s.ch, cw = s.cw, bw = s.bw;
        for (int c = 0; c < s.cols; c++)
        {
            int i = r * s.cols + c;
            bool on = s.RN[i] <= s.cov;
            int bR = 0, bG = 0, bB = 0, fR = 0, fG = 0, fB = 0;
            if (on)
            {
                double wu = s.cu + s.PU[i] / s.z;
                double wv = s.cv + s.PV[i] / s.z;
                double dr, dg, dbl;
                int tag = Pix(wu, wv, s.gu, s.gv, s.rp, s.o, s.spT, s.beat, out dr, out dg, out dbl);
                double kk = (0.92 + 0.08 * s.RN2[i]) * s.fade;
                dr *= kk; dg *= kk; dbl *= kk;
                double tr = -1, tg = 0, tb = 0;
                if (tag == 3 && s.spT > 0.5 && s.RN2[i] > 0.95)
                {
                    double tw = 0.5 + 0.5 * Math.Sin(s.tau * 40.0 + s.RN[i] * 6.28);
                    double k4 = (0.35 + 0.65 * tw) * s.fade;
                    tr = 200 * k4; tg = 205 * k4; tb = 255 * k4;
                }
                if (tr < 0)
                {
                    double lum = (dr + dg + dbl) / 3.0;
                    if (lum > 110) { tr = dr * 0.55; tg = dg * 0.55; tb = dbl * 0.55; }
                    else
                    {
                        double add = 40 * s.fade;
                        tr = Math.Min(255.0, dr * 1.25 + add);
                        tg = Math.Min(255.0, dg * 1.25 + add);
                        tb = Math.Min(255.0, dbl * 1.25 + add);
                    }
                }
                bR = Cb(dr); bG = Cb(dg); bB = Cb(dbl);
                fR = Cb(tr); fG = Cb(tg); fB = Cb(tb);
                double lbg = (0.30 * bR + 0.59 * bG + 0.11 * bB) / 255.0;
                double lfg = (0.30 * fR + 0.59 * fG + 0.11 * fB) / 255.0;
                bR = 0; bG = Cb(lbg * 70.0); bB = 0;
                fR = 0; fG = Cb(Math.Pow(lfg, 0.9) * 255.0); fB = 0;
            }
            int x0 = c * cw;
            for (int yy = 0; yy < ch; yy++)
            {
                long gy = (long)r * ch + yy + s.pixShift;
                long cr = gy / ch;
                int ly = (int)(gy % ch);
                int po = (r * ch + yy) * bw + x0;
                if (!on)
                {
                    for (int xx = 0; xx < cw; xx++) s.pix[po + xx] = BLK;
                    continue;
                }
                long idx = (cr * s.cols + c) % s.plen;
                byte[] mm = s.gl[s.pool[idx]];
                for (int xx = 0; xx < cw; xx++)
                {
                    int m = mm[ly * cw + xx];
                    int pg2 = bG + (fG - bG) * m / 255;
                    if (((r * ch + yy) & 1) == 1) pg2 = pg2 * 78 / 100;
                    s.pix[po + xx] = BLK | (pg2 << 8);
                }
            }
        }
    }

    public static void RunWin(string code, double seconds, string title, string subtitle)
    {
        try { SetProcessDPIAware(); } catch (Exception) { }
        try { timeBeginPeriod(1); } catch (Exception) { }
        try { RunCore(code, seconds, title, subtitle); }
        finally { try { timeEndPeriod(1); } catch (Exception) { } }
    }

    static void RunCore(string code, double seconds, string title, string subtitle)
    {
        Rectangle scr = Screen.PrimaryScreen.Bounds;
        int sw0 = scr.Width;
        int sh0 = scr.Height;

        // частота кадров: по частоте монитора, но в диапазоне 60..120
        int hz = 60;
        try
        {
            IntPtr dc = GetDC(IntPtr.Zero);
            int v = GetDeviceCaps(dc, 116);
            ReleaseDC(IntPtr.Zero, dc);
            if (v > 1) hz = v;
        }
        catch (Exception) { }
        int fps = Math.Min(120, Math.Max(60, hz));
        int ovFps;
        string fenv = Environment.GetEnvironmentVariable("YKYC_FPS");
        if (int.TryParse(fenv, out ovFps) && ovFps >= 30 && ovFps <= 240) fps = ovFps;

        // рабочее разрешение не больше 1080 по высоте, чтобы кадры успевали
        double sc = sh0 > 1080 ? 1080.0 / sh0 : 1.0;
        int PW = (int)(sw0 * sc);
        int PH = (int)(sh0 * sc);
        int cellH = Math.Max(8, PH / 90);
        int cellW = Math.Max(4, (int)Math.Round(cellH * 0.56));
        int cols = PW / cellW + 1;
        int rows = PH / cellH + 1;
        int bw = cols * cellW;
        int bh = rows * cellH;

        if (code == null) code = "";
        StringBuilder pb = new StringBuilder();
        bool lastSp = true;
        for (int k = 0; k < code.Length; k++)
        {
            char c0 = code[k];
            if (c0 <= ' ') { if (!lastSp) { pb.Append(' '); lastSp = true; } }
            else if (c0 < (char)127) { pb.Append(c0); lastSp = false; }
        }
        string fbk = "function Get-NetAdapter { param($Name) $x = 0x1F; foreach ($a in $list) { Set-Item -Path $p } } ";
        if (pb.Length < 2000) { while (pb.Length < 4000) pb.Append(fbk); }
        StringBuilder nb = new StringBuilder();
        for (int k2 = 0; k2 < pb.Length; k2++) { if (pb[k2] != ' ') nb.Append(pb[k2]); }
        char[] poolNS = nb.ToString().ToCharArray();

        byte[][] gl = new byte[128][];
        FontFamily ff = null;
        try { ff = new FontFamily("Consolas"); } catch (Exception) { ff = FontFamily.GenericMonospace; }
        float em = (float)Math.Min(cellH * 0.92, cellW / 0.55);
        Font gf = new Font(ff, em, FontStyle.Regular, GraphicsUnit.Pixel);
        using (Bitmap gb = new Bitmap(cellW, cellH, PixelFormat.Format32bppArgb))
        using (Graphics gg = Graphics.FromImage(gb))
        {
            gg.TextRenderingHint = TextRenderingHint.AntiAliasGridFit;
            for (int gi = 33; gi < 127; gi++)
            {
                gg.Clear(Color.Black);
                gg.DrawString(((char)gi).ToString(), gf, Brushes.White, new PointF(0f, (cellH - gf.Height) / 2f), StringFormat.GenericTypographic);
                byte[] mk = new byte[cellW * cellH];
                for (int my = 0; my < cellH; my++)
                    for (int mx = 0; mx < cellW; mx++)
                        mk[my * cellW + mx] = gb.GetPixel(mx, my).R;
                gl[gi] = mk;
            }
        }
        gf.Dispose();

        double xr = (double)PW / PH;
        double a = Math.Min(xr * 0.93, 1.05);
        if (a < 0.5) a = 0.5;
        int N = cols * rows;
        St st = new St();
        st.cols = cols; st.rows = rows; st.cw = cellW; st.ch = cellH; st.bw = bw; st.bh = bh;
        st.pix = new int[bw * bh];
        st.PU = new double[N]; st.PV = new double[N]; st.RN = new double[N]; st.RN2 = new double[N];
        st.gl = gl; st.pool = poolNS; st.plen = poolNS.Length;
        Random rng = new Random(7);
        for (int rr0 = 0; rr0 < rows; rr0++)
        {
            for (int cc0 = 0; cc0 < cols; cc0++)
            {
                int ii = rr0 * cols + cc0;
                st.PU[ii] = ((cc0 + 0.5) * cellW - PW / 2.0) / (PH / 2.0) / a;
                st.PV[ii] = ((rr0 + 0.5) * cellH - PH / 2.0) / (PH / 2.0) / a;
                st.RN[ii] = rng.NextDouble();
                st.RN2[ii] = rng.NextDouble();
            }
        }
        double rpMax = 0.19;
        double zmax = Math.Sqrt(xr * xr + 1.0) / a / rpMax * 1.15;
        double lzm = Math.Log(zmax);

        Form frm = new Form();
        frm.FormBorderStyle = FormBorderStyle.None;
        frm.StartPosition = FormStartPosition.Manual;
        frm.Bounds = scr;
        frm.BackColor = Color.Black;
        frm.TopMost = true;
        frm.ShowInTaskbar = false;
        frm.KeyPreview = true;
        bool[] stop = new bool[1];
        frm.KeyDown += delegate(object so, KeyEventArgs ke) { stop[0] = true; };
        frm.MouseDown += delegate(object so2, MouseEventArgs me) { stop[0] = true; };

        Bitmap bmp = new Bitmap(bw, bh, PixelFormat.Format32bppPArgb);
        Rectangle full = new Rectangle(0, 0, bw, bh);
        Rectangle dest = new Rectangle(0, 0, sw0, sh0);
        Font tf = new Font(ff, Math.Max(14f, PH / 20f), FontStyle.Bold, GraphicsUnit.Pixel);
        Font sf2 = new Font(ff, Math.Max(10f, PH / 42f), FontStyle.Regular, GraphicsUnit.Pixel);
        StringFormat ctr = new StringFormat();
        ctr.Alignment = StringAlignment.Center;
        Graphics g = null;
        try
        {
            frm.Show();
            try { frm.Activate(); frm.Focus(); SetForegroundWindow(frm.Handle); } catch (Exception) { }
            try { Cursor.Hide(); } catch (Exception) { }
            g = frm.CreateGraphics();
            g.CompositingMode = System.Drawing.Drawing2D.CompositingMode.SourceCopy;
            g.InterpolationMode = System.Drawing.Drawing2D.InterpolationMode.Low;

            double frameDur = 1.0 / fps;
            double scrollPx = 120.0;
            double next = 0;
            Stopwatch sw = Stopwatch.StartNew();
            while (!stop[0])
            {
                double el = sw.Elapsed.TotalSeconds;
                if (el >= seconds) break;
                double tau = el / seconds;

                st.tau = tau;
                st.pixShift = (int)Math.Floor(el * scrollPx);
                st.fade = 1.0 - Ss(0.955, 1.0, tau);
                st.cov = Ss(0.0, 0.06, tau);
                double zs = Ss(0.34, 0.54, tau) - Ss(0.68, 0.80, tau);
                st.z = Math.Exp(zs * lzm);
                st.rp = 0.15 + 0.04 * zs;
                st.spT = Ss(0.12, 0.55, zs);
                double gw = Ss(0.10, 0.15, tau) * (1.0 - Ss(0.30, 0.35, tau));
                st.gu = gw * 0.30 * Math.Sin(tau * 24.0 + 0.5 * Math.Sin(tau * 7.0));
                st.gv = gw * 0.045 * Math.Sin(tau * 17.0 + 1.0);
                st.cu = st.gu * zs;
                st.cv = (st.gv + 0.03 - 0.16 * st.gu) * zs;
                double cls = Math.Min(1.0, 1.7 * Math.Max(Pulse(tau, 0.20, 0.007), Math.Max(Pulse(tau, 0.285, 0.007), Pulse(tau, 0.815, 0.007))));
                st.o = Ss(0.045, 0.11, tau) * (1.0 - cls) * (1.0 - Ss(0.935, 0.955, tau));
                st.beat = 0.05 * Math.Sin(tau * 75.0);

                Parallel.For(0, rows, delegate(int rw) { Row(st, rw); });

                BitmapData bd = bmp.LockBits(full, ImageLockMode.WriteOnly, PixelFormat.Format32bppPArgb);
                Marshal.Copy(st.pix, 0, bd.Scan0, st.pix.Length);
                bmp.UnlockBits(bd);

                double ta = Ss(0.82, 0.88, tau);
                if (ta > 0)
                {
                    int tv = (int)(Ss(0.82, 0.92, tau) * (title.Length + 1));
                    int sv = (int)(Ss(0.88, 0.95, tau) * (subtitle.Length + 1));
                    if (tv > title.Length) tv = title.Length;
                    if (sv > subtitle.Length) sv = subtitle.Length;
                    int al = (int)(255.0 * ta * st.fade);
                    if (al > 255) al = 255;
                    if (al < 0) al = 0;
                    using (Graphics gx = Graphics.FromImage(bmp))
                    {
                        gx.TextRenderingHint = TextRenderingHint.AntiAliasGridFit;
                        RectangleF r1 = new RectangleF(0f, PH * 0.80f, PW, PH * 0.09f);
                        RectangleF r2 = new RectangleF(0f, PH * 0.89f, PW, PH * 0.05f);
                        using (SolidBrush sh1 = new SolidBrush(Color.FromArgb(al, 0, 0, 0)))
                        using (SolidBrush tb1 = new SolidBrush(Color.FromArgb(al, 255, 176, 0)))
                        {
                            RectangleF r1s = new RectangleF(r1.X + 2f, r1.Y + 2f, r1.Width, r1.Height);
                            RectangleF r2s = new RectangleF(r2.X + 1f, r2.Y + 1f, r2.Width, r2.Height);
                            gx.DrawString(title.Substring(0, tv), tf, sh1, r1s, ctr);
                            gx.DrawString(title.Substring(0, tv), tf, tb1, r1, ctr);
                            gx.DrawString(subtitle.Substring(0, sv), sf2, sh1, r2s, ctr);
                            gx.DrawString(subtitle.Substring(0, sv), sf2, tb1, r2, ctr);
                        }
                    }
                }

                g.DrawImage(bmp, dest, 0, 0, PW, PH, GraphicsUnit.Pixel);
                Application.DoEvents();

                // ждём следующего кадра по расписанию; если отстали - не копим долг
                next += frameDur;
                double now = sw.Elapsed.TotalSeconds;
                if (next < now) next = now + frameDur * 0.5;
                while (!stop[0])
                {
                    double rem = next - sw.Elapsed.TotalSeconds;
                    if (rem <= 0) break;
                    if (rem > 0.002) Thread.Sleep(1);
                    else Thread.SpinWait(30);
                }
            }
        }
        finally
        {
            try { Cursor.Show(); } catch (Exception) { }
            if (g != null) g.Dispose();
            try { frm.Close(); frm.Dispose(); } catch (Exception) { }
            bmp.Dispose();
            tf.Dispose();
            sf2.Dispose();
        }
    }
}
'@
function Intro {
    if ($mode -eq 'undo' -or $env:YKYC_NOANIM) { return }
    # Основная заставка: полноэкранное окно (настоящий цвет, 60 к/с). Если окно не открылось - ниже запасная консольная версия.
    try {
        if (-not ('YkEye' -as [type])) { Add-Type -TypeDefinition $global:eyeSrc -Language CSharp -ReferencedAssemblies 'System.Windows.Forms', 'System.Drawing' -ErrorAction Stop }
        $eyeTxt = ''
        try { $eyeTxt = [IO.File]::ReadAllText($PSCommandPath) } catch {}
        [YkEye]::RunWin($eyeTxt, 13.0, 'Y K Y C   N E S T A', 'запуск оптимизации сети')
        try { Clear-Host } catch {}
        return
    }
    catch { try { Set-Content -Path (Join-Path $env:TEMP 'ykyc_intro_error.txt') -Value ($_ | Out-String) -Encoding UTF8 } catch {} }
    $introWin = [IntPtr]::Zero; $introOldWin = $null; $introOldBuf = $null; $introMax = $false
    try {
        if ([Console]::IsOutputRedirected) { return }
        $raw = $Host.UI.RawUI
        # Заставка на весь экран: в обычной консоли разворачиваем окно на монитор, в Windows Terminal она занимает всю панель (для полного экрана нажми F11 до запуска)
        if (-not $env:WT_SESSION) {
            try {
                $introOldWin = $raw.WindowSize; $introOldBuf = $raw.BufferSize
                if (-not ('YK.IntroWin' -as [type])) {
                    Add-Type -Namespace YK -Name IntroWin -MemberDefinition '[DllImport("kernel32.dll")] public static extern IntPtr GetConsoleWindow(); [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int n);' -ErrorAction Stop
                }
                $introWin = [YK.IntroWin]::GetConsoleWindow()
                $mxs = $raw.MaxPhysicalWindowSize
                if ($introWin -ne [IntPtr]::Zero -and $mxs.Width -gt 0) {
                    $raw.BufferSize = New-Object Management.Automation.Host.Size([math]::Max($mxs.Width, $introOldBuf.Width), $introOldBuf.Height)
                    [void][YK.IntroWin]::ShowWindow($introWin, 3)
                    for ($q = 0; $q -lt 10; $q++) { Start-Sleep -Milliseconds 100; if ($raw.WindowSize.Width -gt $introOldWin.Width) { break } }
                    $introMax = $true
                }
            } catch {}
        }
        $cw = $raw.WindowSize.Width
        $chh = $raw.WindowSize.Height
        $gw = $cw
        $gh = $chh
        if ($gw -lt 50 -or $gh -lt 20) { return }
        $clock = [Diagnostics.Stopwatch]::StartNew()
        if (-not ('YkIntro' -as [type])) { Add-Type -TypeDefinition $global:introSrc -Language CSharp -ErrorAction Stop }
        if (-not ('YkIntro' -as [type])) { return }
        if (-not [YkIntro]::EnableVt()) { return }
        $codeTxt = ''
        try { $codeTxt = [IO.File]::ReadAllText($PSCommandPath) } catch {}
        # вместе со временем компиляции заставка укладывается примерно в 13 секунд
        $dur = [math]::Max(8.0, 13.0 - $clock.Elapsed.TotalSeconds)
        [YkIntro]::Run($codeTxt, [int]$gw, [int]$gh, [int](($cw - $gw) / 2 + 1), [int](($chh - $gh) / 2 + 1), [double]$dur, 'Y K Y C   N E S T A', 'запуск оптимизации сети')
    }
    catch { try { Set-Content -Path (Join-Path $env:TEMP 'ykyc_intro_error.txt') -Value ($_ | Out-String) -Encoding UTF8 } catch {} }
    finally {
        try { [Console]::Out.Write(([string][char]27) + '[0m' + ([string][char]27) + '[?25h') } catch {}
        # возвращаем прежний размер окна: дальнейший вывод рассчитан на 100 колонок
        if ($introMax) {
            try { [void][YK.IntroWin]::ShowWindow($introWin, 9); Start-Sleep -Milliseconds 250 } catch {}
            try { $Host.UI.RawUI.WindowSize = $introOldWin } catch {}
            try { $Host.UI.RawUI.BufferSize = $introOldBuf } catch {}
        }
    }
    try { Clear-Host } catch {}
}
# ======================================================================
#  СТАРТ
# ======================================================================
if ($mode -eq 'undo') {
    Write-Host ''
    Write-Host '   YKYC NESTA - ОТКАТ ИЗМЕНЕНИЙ' -ForegroundColor Green
    Write-Host ''
    $jf = @(Get-ChildItem -Path $work -Filter 'undo_*.json' | Sort-Object Name -Descending)
    if ($jf.Count -eq 0) { Warn 'Журналов изменений не найдено - откатывать нечего.'; return }
    foreach ($f in $jf) {
        Info "Журнал: $($f.Name)"
        $raw = Get-Content -Path $f.FullName -Raw
        $parsed = $null
        if ($raw) { $parsed = ConvertFrom-Json -InputObject $raw }
        if ($null -eq $parsed) { Warn "Журнал $($f.Name) пуст или повреждён: пропускаю"; continue }
        $items = @($parsed | ForEach-Object { $_ })   # в PowerShell 5.1 массив из JSON иначе приходит одним объектом
        [array]::Reverse($items)
        foreach ($e in $items) { UndoOne $e }
        Rename-Item -Path $f.FullName -NewName ($f.Name + '.done') -Force
    }
    Write-Host ''
    Ok 'Откат выполнен. Для полного эффекта перезагрузи ПК.'
    return
}
Intro
Banner
Set-Content -Path $log -Value "YKYC NESTA | Отчёт: $(Get-Date)" -Encoding UTF8
Write-Host ("   Дата: {0}   |   ПК: {1}   |   Пользователь: {2}" -f (Get-Date -Format 'dd.MM.yyyy HH:mm'), $env:COMPUTERNAME, $env:USERNAME) -ForegroundColor DarkGreen
# ---------------------------------------------------------------- 1. БЭКАП
Step 'Резервная копия настроек и журнал изменений (для отката)'
netsh dump | Out-File $backup -Encoding UTF8
Get-DnsClientServerAddress -AddressFamily IPv4 | Out-String | Add-Content $backup -Encoding UTF8
Get-NetIPInterface -AddressFamily IPv4 | Out-String | Add-Content $backup -Encoding UTF8
foreach ($pat in 'report_*.txt', 'backup_*.txt', 'hosts_backup_*.txt') {
    Get-ChildItem -Path $work -Filter $pat | Sort-Object LastWriteTime -Descending | Select-Object -Skip 8 | Remove-Item -Force
}
Ok "Бэкап настроек: $backup"
Info 'Каждое изменение пишется в журнал. Полный откат: запусти YKYC_NESTA.bat с параметром undo.'

# ---------------------------------------------------------------- 2. АДАПТЕРЫ
Step 'Адаптеры: состояние, привязки, скорость, ошибки'
$allPhys = @(Get-NetAdapter -Physical | Where-Object { $_.InterfaceDescription -notmatch 'Bluetooth' })
if (@($allPhys | Where-Object { $_.Status -eq 'Up' }).Count -eq 0) {
    $dis = @($allPhys | Where-Object { $_.Status -eq 'Disabled' })
    if ($dis.Count) {
        Problem 'Все сетевые адаптеры отключены - интернета нет'
        foreach ($d in $dis) { Enable-NetAdapter -Name $d.Name -Confirm:$false }
        Spin 'Включаю адаптеры...' 7
        if (@(Get-NetAdapter -Physical | Where-Object { $_.Status -eq 'Up' }).Count) { Fixed 'Сетевые адаптеры включены' }
        else {
            FixFail 'Адаптеры включены, но линка нет'
            [void]$global:manual.Add(@('Нет активного подключения', 'Проверь кабель/роутер или подключись к Wi-Fi.'))
        }
    }
}
$ads = @(Get-NetAdapter | Where-Object {
    $_.Status -eq 'Up' -and $_.InterfaceDescription -notmatch 'Virtual|Loopback|Hyper-V|VMware|VirtualBox|Bluetooth|Wi-Fi Direct' -and ("$($_.InterfaceDescription) $($_.Name)" -notmatch $global:vpnRx) -and ($_.HardwareInterface -ne $false)
})
if ($ads.Count -eq 0) {
    Bad 'Нет активных адаптеров! Проверь кабель или включи Wi-Fi и запусти скрипт снова.'
    return
}
$hasWifi = [bool]($ads | Where-Object { $_.PhysicalMediaType -match '802\.11|Native' })
$vpn = VpnScan
$vpnInfo = 'не обнаружен'
$global:vpnKeep = @($vpn.List)
$global:vpnFull = [bool]$vpn.Full
$global:softGuard = $global:vpnFull
$spK = 0.7   # допустимое падение скорости; через VPN скорость скачет сильнее
if ($vpn.Full) { $spK = 0.55 }
if ($vpn.List.Count) {
    Info ('Обнаружен VPN: {0} ({1})' -f (($vpn.List | ForEach-Object { $_.Name }) -join ', '), $(if ($vpn.Full) { 'весь трафик идёт через туннель' } else { 'раздельный туннель' }))
    Info 'Замеры пинга и скорости идут через VPN. Во время проверки VPN может переподключиться (адаптеры перезапускаются) - это нормально.'
}
foreach ($a in $ads) {
    $nm = $a.Name
    $type = if ($a.PhysicalMediaType -match '802\.11|Native') { 'Wi-Fi' } else { 'Ethernet' }
    Info ("{0} [{1}]  линк: {2}" -f $nm, $type, $a.LinkSpeed)

    AutoFix "Протокол TCP/IPv4 на '$nm'" "Отключён протокол TCP/IPv4 на '$nm' - интернет работать не будет" {
        -not (Get-NetAdapterBinding -Name $nm -ComponentID ms_tcpip).Enabled
    } {
        Enable-NetAdapterBinding -Name $nm -ComponentID ms_tcpip
    } "Протокол TCP/IPv4 на '$nm' включён"

    if ($type -eq 'Ethernet' -and $a.Speed -gt 0 -and $a.Speed -le 100000000) {
        $sd = Get-NetAdapterAdvancedProperty -Name $nm -RegistryKeyword '*SpeedDuplex'
        if ($sd -and "$($sd.RegistryValue)" -ne '0') {
            Problem "Скорость/дуплекс на '$nm' зафиксированы вручную, линк только $($a.LinkSpeed)"
            J @{ T = 'adv'; Name = $nm; K = '*SpeedDuplex'; V = "$($sd.RegistryValue)" }
            Set-NetAdapterAdvancedProperty -Name $nm -RegistryKeyword '*SpeedDuplex' -RegistryValue 0
            Restart-NetAdapter -Name $nm -Confirm:$false
            Spin 'Перезапускаю адаптер...' 8
            $a2 = Get-NetAdapter -Name $nm
            if ($a2.Speed -gt 100000000) { Fixed "Включено автосогласование скорости: теперь $($a2.LinkSpeed)" }
            else { Advice "Линк '$nm' всё ещё $($a2.LinkSpeed)" 'Проверь/замени кабель (нужен Cat5e и выше), порт роутера и разъёмы.' }
        } else {
            Advice "Скорость Ethernet на '$nm' только $($a.LinkSpeed)" 'Проверь/замени кабель (нужен Cat5e и выше) и порт роутера: должно быть 1 Gbps.'
        }
    } else {
        Pass "Скорость линка '$nm': $($a.LinkSpeed)"
    }

    $st = Get-NetAdapterStatistics -Name $nm
    $tot = [double]($st.ReceivedUnicastPackets + $st.SentUnicastPackets)
    $err = [double]($st.ReceivedPacketErrors + $st.OutboundPacketErrors)
    if ($tot -gt 5000 -and ($err / $tot) -gt 0.005) {
        Advice "На '$nm' много сетевых ошибок ($([int]$err) из $([int]$tot) пакетов)" 'Признак плохого кабеля/контакта или глючного драйвера: замени кабель, обнови драйвер адаптера.'
    } else {
        Pass "Ошибки пакетов на '$nm': в норме"
    }
}
$withGw = @($ads | Where-Object { Get-NetRoute -InterfaceIndex $_.ifIndex -DestinationPrefix '0.0.0.0/0' })
$gwDistinct = @($withGw | ForEach-Object { "$(@((Get-NetIPConfiguration -InterfaceIndex $_.ifIndex).IPv4DefaultGateway)[0].NextHop)" } | Select-Object -Unique).Count
if ($withGw.Count -gt 1 -and $gwDistinct -gt 1) { Info 'Подключено два разных роутера: основной канал выберу позже по замеру пинга и скорости (шаг YKYCLIFY BETA).' }
elseif ($withGw.Count -gt 1) {
    $ord = @($withGw | Sort-Object Speed -Descending)
    $bestAd = $ord[0]
    AutoFix 'Приоритет подключений' "Активно несколько подключений, а самый быстрый адаптер ('$($bestAd.Name)') не основной: лаги и конфликт маршрутов" {
        $dr = @(Get-NetRoute -DestinationPrefix '0.0.0.0/0' | Sort-Object { $_.RouteMetric + $_.InterfaceMetric })
        ($dr.Count -ge 2) -and (@($dr | Where-Object { $_.ifIndex -eq $bestAd.ifIndex }).Count -gt 0) -and ($dr[0].ifIndex -ne $bestAd.ifIndex)
    } {
        MetricSet $bestAd 10
        $k = 40
        foreach ($x in ($ord | Select-Object -Skip 1)) { MetricSet $x $k; $k += 10 }
    } "Основным назначен самый быстрый адаптер '$($bestAd.Name)' (прежние приоритеты сохранены в журнале)"
}

# ---------------------------------------------------------------- 3. ПРОВАЙДЕР
Step 'Определение провайдера'
$ispName = 'unknown'
$isp = Invoke-RestMethod -Uri 'https://ipinfo.io/json' -TimeoutSec 8
if ($isp) {
    Ok "Провайдер:   $($isp.org)"
    Ok "Внешний IP:  $($isp.ip)   |   $($isp.city), $($isp.country)"
    $ispName = $isp.org
    if ($vpn.Full) {
        Warn 'Активен VPN: выше выход VPN, а не твой провайдер. Профиль оператора и режим «Крым» не определяю (отключи VPN на время теста, если нужна точная подстройка под провайдера).'
        $ispName = 'VPN: ' + $isp.org
        $isp = $null
        if (-not $env:YKYC_CRIMEA) { Info 'Если ты в Крыму: запусти скрипт с параметром  YKYC_NESTA.bat crimea  - режим «Крым» включится вручную даже при VPN.' }
    }
} else {
    Warn 'Не удалось определить провайдера (нет интернета или заблокирован ipinfo.io).'
}

# --- Профиль оператора: от него зависят выбор DNS, таймеры TCP и советы ---
function IspProfile($org) {
    $o = "$org"
    $mob = [bool]($ads | Where-Object { "$($_.InterfaceDescription) $($_.Name)" -match 'RNDIS|Remote NDIS|WWAN|Mobile|Cellular|Tether|iPhone|Android|Modem' })
    $p = [pscustomobject]@{ Key = 'generic'; Name = 'общий профиль'; Mobile = $mob; Rto = $(if ($mob) { '3000' } else { '2000' }); DnsPrefer = @('Cloudflare', 'Google'); Tip = '' }
    $cgn = 'Мобильные сети часто дают общий (CGNAT) адрес, высокий джиттер и MTU ниже 1500: ставлю мягкие таймеры TCP, MTU подбираю замером.'
    if ($o -match 'Rostelecom|Ростелеком') { $p.Key = 'rostelecom'; $p.Name = 'Ростелеком'; $p.DnsPrefer = @('Yandex', 'Google', 'Cloudflare'); $p.Tip = 'Часто PPPoE и подмена DNS: MTU подберу замером, подмену DNS обойду. В роутере IPoE обычно быстрее PPPoE.' }
    elseif ($o -match 'Farline|Far Line|Фарлайн') { $p.Key = 'farline'; $p.Name = 'Фарлайн (Farline, Крым)'; $p.DnsPrefer = @('Yandex', 'Google', 'Cloudflare'); $p.Tip = 'Фарлайн: GPON-оптика по Крыму. Выход на материк идёт по магистралям, при их повреждениях растут пинг и потери: это вне ПК, скрипт лечит только настройки на твоей стороне.' }
    elseif ($o -match 'Krymtelecom|Крымтелеком|Miranda[- ]?Media|Миранда|Sevstar|Севстар|Lifelink|Лайфлинк') { $p.Key = 'crimea-local'; $p.Name = 'Крымский провайдер'; $p.DnsPrefer = @('Yandex', 'Google', 'Cloudflare'); $p.Tip = 'Местный крымский провайдер: выход на материк по общим магистралям, при их сбоях растут пинг и потери.' }
    elseif ($o -match 'K-Telecom|Win Mobile|Volna Mobile|Волна Мобайл|Mirtelecom') { $p.Key = 'crimea-mobile'; $p.Name = 'Крымский мобильный оператор'; $p.DnsPrefer = @('Google', 'Cloudflare', 'Yandex'); $p.Tip = $cgn }
    elseif ($o -match 'ER-Telecom|Er Telecom|Dom\.ru|ЭР-Телеком') { $p.Key = 'domru'; $p.Name = 'Дом.ру (ЭР-Телеком)'; $p.DnsPrefer = @('Yandex', 'Cloudflare', 'Google'); $p.Tip = 'Дом.ру нередко работает через PPPoE: MTU подберу замером; на роутере проверь тип подключения.' }
    elseif ($o -match 'TransTeleCom|\bTTK\b|ТрансТелеКом') { $p.Key = 'ttk'; $p.Name = 'ТТК'; $p.DnsPrefer = @('Yandex', 'Google', 'Cloudflare'); $p.Tip = 'Для ТТК приоритет у российских DNS и IPv4; если есть потери, проверь кабель/роутер до поддержки.' }
    elseif ($o -match '\bMTS\b|\bМТС\b|Mobile TeleSystems|Мобильные ТелеСистемы') { $p.Key = 'mts'; $p.Name = 'МТС'; $p.DnsPrefer = @('Google', 'Cloudflare', 'Yandex'); $p.Tip = $cgn }
    elseif ($o -match 'Beeline|VimpelCom|Вымпел') { $p.Key = 'beeline'; $p.Name = 'Билайн'; $p.DnsPrefer = @('Google', 'Cloudflare', 'Yandex'); $p.Tip = $cgn }
    elseif ($o -match 'MegaFon|Мегафон') { $p.Key = 'megafon'; $p.Name = 'МегаФон'; $p.DnsPrefer = @('Google', 'Cloudflare', 'Yandex'); $p.Tip = $cgn }
    elseif ($o -match 'Tele2|T2 Mobile') { $p.Key = 'tele2'; $p.Name = 'Tele2 / T2'; $p.DnsPrefer = @('Google', 'Cloudflare', 'Yandex'); $p.Tip = $cgn }
    elseif ($o -match 'Yota|Scartel|Скартел') { $p.Key = 'yota'; $p.Name = 'Yota'; $p.DnsPrefer = @('Google', 'Cloudflare', 'Yandex'); $p.Tip = $cgn }
    return $p
}
$prof = IspProfile $(if ($vpn.Full) { '' } else { $ispName })
# --- Тип выхода в интернет: мобильный (4G/5G, модем, раздача с телефона) или домашний ---
# От этого зависят таймеры TCP, пороги отката и то, с чем сравнивать скорость: через 4G её определяет оператор, а не Wi-Fi или кабель.
$upFile = Join-Path $work 'uplink.txt'
$upKind = ''
if (Test-Path $upFile) { $upKind = "$(Get-Content -Path $upFile -TotalCount 1)".Trim().ToLower() }
# --- Раздача с телефона по Wi-Fi: адаптер обычный (Intel/Realtek), поэтому признаки ищем в шлюзе и имени сети ---
$global:hotspot = $false
# шлюз на этом шаге ещё не определён (его находит шаг 5): берём предварительный
$gwPre = $gw
if (-not $gwPre) { $gcPre = Get-NetIPConfiguration | Where-Object { $_.IPv4DefaultGateway } | Select-Object -First 1; if ($gcPre) { $gwPre = "$(@($gcPre.IPv4DefaultGateway)[0].NextHop)" } }
$hsGw = ("$gwPre" -match '^(192\.168\.(43|42|44|49|137)\.|172\.20\.10\.)')   # типовые адреса Android, iPhone и «мобильного хот-спота» Windows
$hsSsid = [regex]::Match((netsh wlan show interfaces | Out-String), '(?m)^\s*SSID\s*:\s*(.+?)\s*$').Groups[1].Value
$hsName = ($hsSsid -match 'iPhone|iPad|Android|Galaxy|SM-[A-Z]\d|Pixel|OnePlus|Hotspot|Точка доступа')
if (($hsGw -or $hsName) -and ($upKind -ne 'fixed')) {
    $global:hotspot = $true
    Info ('Похоже, интернет раздаёт телефон (точка доступа{0}): считаю подключение мобильным.' -f $(if ($hsSsid) { " «$hsSsid»" } else { '' }))
}
if (-not $prof.Mobile) {
    $autoMob = $global:hotspot -or ($prof.Key -in @('yota', 'crimea-mobile')) -or ("$($isp.hostname)" -match 'mobile|lte|gprs|umts|\b[345]g\b|cgn')
    if ($upKind -eq 'mobile') { $prof.Mobile = $true; Info "Тип подключения (мобильный) взят из сохранённого ответа; чтобы определить заново, удали файл $upFile" }
    elseif ($autoMob) { $prof.Mobile = $true }
    elseif ($upKind -eq 'fixed') { Info "Тип подключения (домашний) взят из сохранённого ответа; чтобы определить заново, удали файл $upFile" }
    elseif ((-not $vpn.Full) -and ($prof.Key -in @('mts', 'beeline', 'megafon', 'tele2'))) {
        # у этих операторов и мобильная связь, и домашний интернет: по названию их не отличить, поэтому спрашиваю один раз
        $ans = "$(Read-Host '  Интернет мобильный (4G/5G, модем, раздача с телефона)? 1 = да, 2 = нет (дом/оптика), Enter = пропустить')".Trim()
        if ($ans -eq '1') { $prof.Mobile = $true; Set-Content -Path $upFile -Value 'mobile' -Encoding ASCII }
        elseif ($ans -eq '2') { Set-Content -Path $upFile -Value 'fixed' -Encoding ASCII }
    }
}
if ($prof.Mobile) { $prof.Rto = '3000'; $spK = [math]::Min($spK, 0.4) }
$global:softGuard = ($global:vpnFull -or $prof.Mobile)
if ($prof.Mobile) { $global:pingWarn = 150 }   # у 4G пинг 40-80 мс - норма
Info ('Профиль оператора: {0}{1}' -f $prof.Name, $(if ($prof.Mobile) { '  (мобильное подключение: мягкие таймеры)' } else { '' }))
if ($prof.Tip) { Info $prof.Tip }
$geoTxt = "$($isp.region) $($isp.city) $($isp.org)"
if ($env:YKYC_CRIMEA -or $geoTxt -match 'Crimea|Крым|Sevastopol|Севастополь|Simferopol|Симферополь|Yalta|Ялта|Evpatoria|Евпатория|Feodosia|Феодосия|Kerch|Керчь|Dzhankoy|Джанкой|Bakhchisaray|Бахчисарай|Sudak|Судак|Alushta|Алушта|Armyansk|Армянск|Krymtelecom|Крымтелеком|Miranda[- ]?Media|Миранда|Sevstar|Севстар|K-Telecom|Win Mobile|Volna Mobile|Волна Мобайл|Mirtelecom|Farline|Фарлайн|Lifelink|Лайфлинк') {
    $global:crimea = $true
    $global:pingWarn = 180
    if ($env:YKYC_CRIMEA) { Info 'Режим «Крым» включён вручную (параметр crimea): работает и при активном VPN.' }
    Info 'Режим «Крым»: учитываю высокий пинг до материка и зарубежных серверов, перебои питания и связи, ограничения части зарубежных сервисов.'
    Info 'Перебои со светом: поставь роутер и оптический терминал (ONT) на ИБП или повербанк с выходом 12 В - тогда интернет переживёт отключения.'
}

# ---------------------------------------------------------------- 4. СЛУЖБЫ
Step 'Системные службы сети'
$svcList = @(
    @{ N = 'Dhcp';                D = 'DHCP-клиент';               C = $true  },
    @{ N = 'Dnscache';            D = 'DNS-клиент';                C = $true  },
    @{ N = 'nsi';                 D = 'Служба интерфейса сети';    C = $true  },
    @{ N = 'NlaSvc';              D = 'Определение сети (NLA)';    C = $true  },
    @{ N = 'netprofm';            D = 'Список сетей';              C = $true  },
    @{ N = 'BFE';                 D = 'Модуль фильтрации (BFE)';   C = $true  },
    @{ N = 'Wcmsvc';              D = 'Диспетчер подключений';     C = $true  },
    @{ N = 'WinHttpAutoProxySvc'; D = 'WinHTTP авто-прокси';       C = $false },
    @{ N = 'W32Time';             D = 'Служба времени Windows';    C = $false },
    @{ N = 'netman';              D = 'Сетевые подключения';       C = $false }
)
if ($hasWifi) { $svcList += @{ N = 'WlanSvc'; D = 'Автонастройка WLAN'; C = $true } }
foreach ($sv in $svcList) {
    $sn = $sv.N; $sd = $sv.D; $sc = $sv.C
    AutoFix "Служба «$sd»" "Служба «$sd» остановлена или отключена - сеть работает нестабильно" {
        $x = Get-Service -Name $sn
        if (-not $x) { $false }
        elseif ($sc) { ($x.Status -ne 'Running') -or ($x.StartType -eq 'Disabled') }
        else { $x.StartType -eq 'Disabled' }
    } @(
        {
            SvcJournal $sn
            Set-Service -Name $sn -StartupType $(if ($sc) { 'Automatic' } else { 'Manual' })
            if ($sc) { Start-Service -Name $sn }
        },
        {
            # способ 2: поднимаем зависимости (отключённые службы, без которых эта не стартует)
            foreach ($dep in @((Get-Service -Name $sn).ServicesDependedOn)) {
                if ($dep.StartType -eq 'Disabled') { SvcJournal $dep.Name; Set-Service -Name $dep.Name -StartupType Manual }
                if ($dep.Status -ne 'Running') { Start-Service -Name $dep.Name }
            }
            if ($sc) { Start-Service -Name $sn }
        },
        {
            # способ 3: запись в реестр и sc.exe, если Set-Service отказал в доступе
            SvcJournal $sn
            $rk = "HKLM:\SYSTEM\CurrentControlSet\Services\$sn"
            if ((Get-ItemProperty $rk).Start -eq 4) { Set-ItemProperty $rk -Name Start -Value $(if ($sc) { 2 } else { 3 }) -Type DWord }
            if ($sc) { sc.exe start $sn | Out-Null }
        }
    ) "Служба «$sd» включена и запущена" 3
}

# ---------------------------------------------------------------- 5. IP-КОНФИГУРАЦИЯ
Step 'IP-конфигурация: адрес, шлюз, сетевой стек'
AutoFixNV 'Сетевой стек TCP/IP' 'Сетевой стек повреждён: localhost не отвечает' {
    (PingTest '127.0.0.1' 2).Loss -gt 0
} {
    netsh int ip reset | Out-Null
    netsh winsock reset | Out-Null
} 'Сетевой стек сброшен к заводскому состоянию (полностью вступит в силу после перезагрузки)'
foreach ($a in $ads) {
    $idx = $a.ifIndex; $nm = $a.Name
    AutoFix "IP-адрес на '$nm'" "На '$nm' нет нормального IP-адреса (пусто или самоназначенный 169.254.x.x) - нет связи с роутером" {
        $ipx = (Get-NetIPAddress -InterfaceIndex $idx -AddressFamily IPv4 | Select-Object -First 1).IPAddress
        (-not $ipx) -or ($ipx -like '169.254.*')
    } @(
        { ipconfig /release "$nm" | Out-Null; ipconfig /renew "$nm" | Out-Null },
        { Restart-NetAdapter -Name $nm -Confirm:$false; Start-Sleep -Seconds 6; ipconfig /renew "$nm" | Out-Null },
        { Set-NetIPInterface -InterfaceIndex $idx -Dhcp Enabled; ipconfig /renew "$nm" | Out-Null }
    ) "На '$nm' получен корректный IP-адрес от роутера (DHCP)" 8
}
AutoFix 'Шлюз по умолчанию' 'Не задан шлюз по умолчанию - трафик некуда отправлять' {
    -not (Get-NetRoute -DestinationPrefix '0.0.0.0/0')
} {
    ipconfig /renew | Out-Null
    Start-Sleep -Seconds 6
} 'Шлюз получен через DHCP'
# шлюз берём у рабочего физического адаптера с лучшим приоритетом (а не у первого попавшегося, например виртуального)
$adIdx = @($ads | ForEach-Object { $_.ifIndex })
$gwCfg = Get-NetIPConfiguration | Where-Object { $_.IPv4DefaultGateway -and ($adIdx -contains $_.InterfaceIndex) } | Sort-Object { [int](Get-NetIPInterface -InterfaceIndex $_.InterfaceIndex -AddressFamily IPv4).InterfaceMetric } | Select-Object -First 1
if (-not $gwCfg) { $gwCfg = Get-NetIPConfiguration | Where-Object { $_.IPv4DefaultGateway } | Select-Object -First 1 }
$gw = $null
if ($gwCfg) { $gw = "$(@($gwCfg.IPv4DefaultGateway)[0].NextHop)" }
# ---------------------------------------------------------------- 6. ДИАГНОСТИКА ДО
Step 'Диагностика ДО: пинг, потери, скорость, порты'
$targets = @()
if ($gw) { $targets += $gw }
$targets += '1.1.1.1', '8.8.8.8'
$before = @{}
foreach ($t in $targets) {
    Busy "Пингую $t ..."
    $r = PingTest $t
    $before[$t] = $r
    BusyEnd
    $msg = ("Ping {0,-15} потери: {1,3}%  |  средний: {2,4} мс  |  джиттер: {3,3} мс" -f $t, $r.Loss, $r.Avg, $r.Jitter)
    if ($r.Loss -gt 2 -or $r.Avg -gt $global:pingWarn -or $r.Avg -lt 0) { Warn $msg } else { Ok $msg }
}
if ($gw -and $before[$gw].Loss -gt 2 -and $before['1.1.1.1'].Loss -le 2) { Info 'Роутер теряет пакеты ICMP, но интернет доходит - это нормально для многих роутеров.' }
if ($gw -and $before[$gw].Loss -le 2 -and $before['1.1.1.1'].Loss -gt 2) { Warn 'До роутера всё ок, но дальше потери: проблема на стороне провайдера.' }
if ($gw -and $before[$gw].Loss -gt 2 -and $before['1.1.1.1'].Loss -gt 2) { Warn 'Потери уже до роутера: проблема в Wi-Fi/кабеле/роутере.' }

AutoFix 'Связь с интернетом по IP' 'Нет связи с интернетом: пакеты не доходят до 1.1.1.1 и 8.8.8.8' {
    ((PingTest '1.1.1.1' 4).Loss -ge 75) -and ((PingTest '8.8.8.8' 4).Loss -ge 75)
} @(
    { ipconfig /renew | Out-Null },
    {
        # способ 2: переподключение Wi-Fi к текущему профилю
        $wi = netsh wlan show interfaces | Out-String
        $pf = [regex]::Match($wi, '(?m)^\s*(Profile|Профиль)\s*:\s*(.+?)\s*$').Groups[2].Value
        if ($pf) { netsh wlan disconnect | Out-Null; Start-Sleep -Seconds 2; netsh wlan connect name="$pf" | Out-Null; Spin 'Переподключаю Wi-Fi...' 6 }
        else { ipconfig /flushdns | Out-Null }
    },
    {
        foreach ($x in $ads) { Restart-NetAdapter -Name $x.Name -Confirm:$false }
        Spin 'Перезапускаю адаптеры...' 12
        [void](VpnWait 30)
        ipconfig /renew | Out-Null
    },
    {
        # способ 4: пересоздаём маршруты (убираем устаревшие шлюзы и заново берём DHCP)
        Get-NetRoute -DestinationPrefix '0.0.0.0/0' | Where-Object { $ads.ifIndex -contains $_.ifIndex } | Remove-NetRoute -Confirm:$false
        foreach ($x in $ads) { ipconfig /release "$($x.Name)" | Out-Null; ipconfig /renew "$($x.Name)" | Out-Null }
        Spin 'Получаю маршруты заново...' 8
    }
) 'Связь восстановлена' 6

if ((TcpTest '1.1.1.1' 443 2500) -or (TcpTest '1.1.1.1' 80 2500)) {
    Pass 'Порты 80/443 доступны'
} elseif ($before['1.1.1.1'].Loss -le 50) {
    Advice 'Порты 80/443 недоступны, хотя пинг проходит' 'Что-то режет веб-трафик: проверь антивирус/фаервол, роутер (родительский контроль) и провайдера.'
}

# --- Кто грузит канал (до замера скорости: фоновая нагрузка занижает результат)
$bgHeavy = $false
$nl = NetLoad 6
if (-not $nl) { $nl = [pscustomobject]@{ Rx = 0; Tx = 0; Procs = @(); Etw = $false } }
$bgRx = $nl.Rx; $bgTx = $nl.Tx
if ($bgRx -gt 3 -or $bgTx -gt 1.5) {
    $bgHeavy = $true
    Warn ("Фоновая нагрузка на канал: ↓ {0} / ↑ {1} Мбит/с: замер скорости будет занижен" -f $bgRx, $bgTx)
    NetCulprits $nl
} else {
    Pass ("Фоновая нагрузка на канал минимальна (↓ {0} / ↑ {1} Мбит/с)" -f $bgRx, $bgTx)
}
Busy 'Измеряю скорость загрузки (около 7 секунд)...'
$speedBefore = SpeedTest 7
BusyEnd
if ($speedBefore -gt 0) {
    Ok "Скорость загрузки: $speedBefore Мбит/с"
    # Линк Wi-Fi или порта (433, 1000 Мбит/с) - это потолок локального соединения, а не скорость интернета.
    # Сравнивать с ним имеет смысл только в одном случае: скорость упёрлась в этот потолок. Иначе узкое место - тариф или сеть оператора.
    $lnkAd = @($ads | Where-Object { $_.ifIndex -eq $gwCfg.InterfaceIndex }) | Select-Object -First 1
    if (-not $lnkAd) { $lnkAd = $ads | Sort-Object Speed -Descending | Select-Object -First 1 }
    $lnkMb = 0; if ($lnkAd) { $lnkMb = [double]$lnkAd.Speed / 1e6 }
    $lnkWifi = [bool]($lnkAd -and ($lnkAd.PhysicalMediaType -match '802\.11|Native'))
    $lnkRatio = $(if ($lnkWifi) { 0.5 } else { 0.8 })   # реальная скорость Wi-Fi обычно вдвое ниже линка, у кабеля - около 90%
    if ($prof.Mobile) {
        $mg = 'отличная (похоже на 5G)'
        if ($speedBefore -lt 3) { $mg = 'очень низкая: слабый сигнал сети или перегруженная сота' }
        elseif ($speedBefore -lt 10) { $mg = 'низкая для 4G' }
        elseif ($speedBefore -lt 40) { $mg = 'обычная для 4G в городе' }
        elseif ($speedBefore -lt 100) { $mg = 'хорошая (LTE-A или 5G)' }
        Info ('Мобильная сеть: {0} Мбит/с - {1} (ориентир). Потолок задаёт оператор: вышка, нагрузка, время суток. Линк Wi-Fi или кабеля с этим не сравниваю.' -f $speedBefore, $mg)
        if ($speedBefore -lt 10) { Info 'Настройки ПК скорость 4G не поднимут. Помогает положение телефона/модема (у окна, выше), смена оператора или тарифа, USB вместо Wi-Fi.' }
    }
    elseif ((-not $vpn.Full) -and $lnkMb -gt 0 -and $speedBefore -ge ($lnkMb * $lnkRatio)) {
        Warn ('Скорость ({0} Мбит/с) упирается в локальное соединение (линк {1} Мбит/с): узкое место Wi-Fi или порт, а не тариф.' -f $speedBefore, [int]$lnkMb)
    }
} else {
    $why = if (@($global:speedErr).Count) { ' Причина: ' + (@($global:speedErr)[0]) } else { '' }
    Warn ('Тест скорости не удался: не открылся ни один из 8 тестовых серверов (Cloudflare, Tele2, OVH, Hetzner, Яндекс и др.).' + $why)
    Info 'Скорость в отчёте будет «н/д». Если сайты при этом открываются, мешает фильтрация/прокси для больших загрузок; сами исправления это не блокирует.'
}

$wl = netsh wlan show interfaces | Out-String
if ($wl -match 'SSID') {
    $sig  = [regex]::Match($wl, '(?m)^\s*(Signal|Сигнал)\s*:\s*(\d+)%').Groups[2].Value
    $chan = [regex]::Match($wl, '(?m)^\s*(Channel|Канал)\s*:\s*(\d+)').Groups[2].Value
    $rate = [regex]::Match($wl, '(?m)^\s*(Receive rate|Скорость приёма|Скорость приема)[^:]*:\s*([\d\.,]+)').Groups[2].Value
    Info "Wi-Fi: сигнал $sig%  |  канал $chan  |  скорость приёма $rate Мбит/с"
}
# --- Базовый тест стабильности ДО (пинг роутера и интернета, DNS, TCP за 25 секунд) ---
$stabBefore = StabTest 25 $gw
StabPrint 'ДО' $stabBefore
# ---------------------------------------------------------------- 7. DNS
Step 'DNS: проверка, исправление и подбор самого быстрого'
$inDomain = $false
try { $inDomain = [bool](Get-CimInstance Win32_ComputerSystem).PartOfDomain } catch {}
if ($inDomain) { Info 'ПК в домене организации: DNS-серверы не меняю (домену нужны свои).' }
# публичные DNS (в т.ч. поставленные прошлым запуском) не считаем «DNS провайдера»
$pubDns = @('1.1.1.1', '1.0.0.1', '8.8.8.8', '8.8.4.4', '9.9.9.9', '149.112.112.112', '77.88.8.8', '77.88.8.1', '208.67.222.222', '208.67.220.220')
$gwAd = @($ads | Where-Object { $_.ifIndex -eq $gwCfg.InterfaceIndex }) | Select-Object -First 1
if (-not $gwAd) { $gwAd = $ads[0] }
$provDns = @((Get-DnsClientServerAddress -InterfaceIndex $gwAd.ifIndex -AddressFamily IPv4).ServerAddresses | Where-Object { $pubDns -notcontains $_ } | Select-Object -First 2)
foreach ($a in $ads) {
    $idx = $a.ifIndex; $nm = $a.Name
    AutoFix "DNS-серверы на '$nm'" "На '$nm' не заданы DNS-серверы" {
        (@((Get-DnsClientServerAddress -InterfaceIndex $idx -AddressFamily IPv4).ServerAddresses).Count -eq 0)
    } {
        DnsSet $a @('1.1.1.1', '8.8.8.8')
    } "Для '$nm' заданы DNS 1.1.1.1 и 8.8.8.8"
}
if ($inDomain) {
    if (-not (Resolve-DnsName 'google.com' -DnsOnly -Type A)) { Advice 'DNS не разрешает имена (ПК в домене)' 'Проверь DNS-серверы домена у администратора или на роутере. Автоматически не меняю, чтобы не сломать доступ к ресурсам организации.' }
    else { Pass 'Разрешение доменных имён: в норме' }
} else {
    AutoFix 'Разрешение доменных имён' 'DNS не разрешает имена - в браузере ошибка ERR_NAME_NOT_RESOLVED' {
        -not (Resolve-DnsName 'google.com' -DnsOnly -Type A)
    } @(
        { ipconfig /flushdns | Out-Null; Clear-DnsClientCache },
        { foreach ($x in $ads) { DnsSet $x @('1.1.1.1', '8.8.8.8') }; ipconfig /flushdns | Out-Null },
        { foreach ($x in $ads) { DnsSet $x @('9.9.9.9', '77.88.8.8') }; ipconfig /flushdns | Out-Null }
    ) 'Разрешение имён восстановлено' 3
}

$hij = { [bool](Resolve-DnsName ('nx-' + [guid]::NewGuid().ToString('N') + '.com') -DnsOnly -Type A -QuickTimeout) }
$hijack = & $hij
if ($hijack) { Problem 'DNS подменяет несуществующие домены на свою страницу (редиректы, рекламные заглушки, сбои сайтов)' }
else { Pass 'DNS не подменяет ответы: в норме' }

# Кандидаты: только нейтральные DNS без фильтрации рекламы (AdGuard и подобные могут ломать сайты)
$dnsList = [ordered]@{
    'Cloudflare' = @('1.1.1.1', '1.0.0.1')
    'Google'     = @('8.8.8.8', '8.8.4.4')
    'Quad9'      = @('9.9.9.9', '149.112.112.112')
    'Yandex'     = @('77.88.8.8', '77.88.8.1')
    'OpenDNS'    = @('208.67.222.222', '208.67.220.220')
}
if ($provDns.Count -and -not $hijack) { $dnsList['Текущий (провайдер)'] = $provDns }  # провайдерский DNS выбирается, только если не подменяет адреса
$domains = 'google.com', 'youtube.com', 'wikipedia.org', 'github.com', 'microsoft.com', 'cloudflare.com', 'amazon.com', 'yandex.ru'
$results = @()
foreach ($name in $dnsList.Keys) {
    Busy "Тестирую DNS: $name"
    $srvs = @($dnsList[$name])
    $fail = 0; $times = @(); $colds = @()
    # проход 1: прогрев кэша сервера и подсчёт ошибок; проход 2: честный замер скорости
    foreach ($d in $domains) { if (-not (DnsQ $d $srvs[0])) { $fail++ } }
    # DNS, который отдаёт пустые или локальные адреса для обычных сайтов (подмена, заглушки), получает тяжёлый штраф
    $spoof = 0
    foreach ($d in 'www.google.com', 'www.microsoft.com', 'www.wikipedia.org', 'www.amazon.com', 'github.com') {
        $x = @(DnsQ $d $srvs[0] | Where-Object { $_.Type -eq 'A' })
        if (-not $x.Count -or @($x | Where-Object { IsBogon $_.IPAddress }).Count) { $spoof++ }
    }
    foreach ($d in $domains) {
        $x = $null
        $ms = (Measure-Command { $x = Resolve-DnsName $d -Server $srvs[0] -DnsOnly -Type A -QuickTimeout }).TotalMilliseconds
        if ($x) { $times += $ms }
    }
    # «холодные» запросы: случайные имена, которых нет в кэше сервера
    foreach ($z in 1..3) {
        $rd = 'ykyc' + [guid]::NewGuid().ToString('N').Substring(0, 10) + '.com'
        $colds += (Measure-Command { [void](Resolve-DnsName $rd -Server $srvs[0] -DnsOnly -Type A -QuickTimeout) }).TotalMilliseconds
    }
    # запасной сервер тоже должен отвечать
    $secBad = 0
    if ($srvs.Count -gt 1 -and -not (DnsQ 'google.com' $srvs[1])) { $secBad = 1 }
    $avg  = if ($times.Count) { [int]($times | Measure-Object -Average).Average } else { 9999 }
    $cavg = if ($colds.Count) { [int]($colds | Measure-Object -Average).Average } else { 9999 }
    $score = if ($avg -ge 9999) { 99999 } else { [int]($avg * 0.6 + $cavg * 0.4) + $fail * 1000 + $spoof * 1500 + $secBad * 60 }
    $results += [pscustomobject]@{ Name = $name; Servers = $srvs; Avg = $avg; Cold = $cavg; Fail = $fail; Spoof = $spoof; Score = $score }
}
BusyEnd
foreach ($r in $results) {
    $ix = [array]::IndexOf(@($prof.DnsPrefer), $r.Name)
    if ($ix -ge 0 -and $r.Fail -eq 0 -and $r.Spoof -eq 0 -and $r.Score -lt 99999) { $r.Score = [int]($r.Score * (0.88 + 0.04 * $ix)) }
}
$sorted = @($results | Sort-Object Score)
for ($i = 0; $i -lt $sorted.Count; $i++) {
    $r = $sorted[$i]
    $len = [math]::Max(1, [int](30 * (1 - [math]::Min($r.Avg, 300) / 300)))
    $col = if ($r.Fail -gt 0 -or $r.Spoof -gt 0 -or $r.Avg -ge 9999) { 'Red' } elseif ($i -eq 0) { 'Green' } else { 'Green' }
    $ms  = if ($r.Avg -ge 9999) { '  нет' } else { ('{0,4}' -f $r.Avg) }
    $mark = if ($i -eq 0) { '  ◄ ЛУЧШИЙ' } else { '' }
    $line = ("{0,-22} {1} {2} мс  холодный {3,4} мс  ошибок: {4}  подмен: {6}{5}" -f $r.Name, (Bar ($len * 100 / 30) 30), $ms, $r.Cold, $r.Fail, $mark, $r.Spoof)
    Write-Host ('   ' + $line) -ForegroundColor $col
    Add-Content $log $line -Encoding UTF8
}
$curRes = $sorted | Where-Object { $_.Name -like 'Текущий*' } | Select-Object -First 1
$best = $sorted[0]
# Не меняем DNS ради копеек: текущий остаётся, если не хуже лучшего более чем на 12 пунктов или на 15%.
# При почти равных результатах предпочитаем DNS с шифрованием (DoH).
if ($curRes -and $best.Name -ne $curRes.Name -and $curRes.Fail -eq 0 -and $curRes.Spoof -eq 0 -and (($curRes.Score - $best.Score) -lt 12 -or $curRes.Score -lt ($best.Score * 1.15))) {
    $best = $curRes
} else {
    $tie = $sorted | Where-Object { (@('Cloudflare', 'Google', 'Quad9') -contains $_.Name) -and $_.Fail -eq 0 -and $_.Spoof -eq 0 -and ($_.Score - $sorted[0].Score) -le 8 } | Select-Object -First 1
    if ($tie) { $best = $tie }
}
$mixNote = ''
if ($global:crimea -and $best.Name -notlike 'Текущий*' -and $best.Avg -lt 9999) {
    # вторым сервером берём DNS другого провайдера: сбой одного не оставит ПК без разрешения имён
    $alt = $sorted | Where-Object { $_.Name -ne $best.Name -and $_.Name -notlike 'Текущий*' -and $_.Fail -eq 0 -and $_.Spoof -eq 0 -and $_.Avg -lt 9999 -and $_.Avg -le ($best.Avg + 60) } | Select-Object -First 1
    if ($alt) {
        $best = [pscustomobject]@{ Name = $best.Name; Servers = @($best.Servers[0], $alt.Servers[0]); Avg = $best.Avg; Cold = $best.Cold; Fail = $best.Fail; Spoof = $best.Spoof; Score = $best.Score }
        $mixNote = " + запасной $($alt.Name)"
    }
}
$dnsUsed = 'не менялся'
$canApply = (-not $inDomain) -and ($best.Avg -lt 9999) -and (-not $vpn.Full)
if ($vpn.Full) { Info 'VPN активен: DNS физических адаптеров не меняю. Запросы идут через туннель, и DNS выбирает сам VPN (так нет утечек и конфликтов).' }
if ($best.Avg -ge 9999) { Warn 'Ни один из проверенных DNS не ответил - DNS не меняю.' }
if ($best.Name -notlike 'Текущий*' -and $canApply) {
    foreach ($a in $ads) { DnsSet $a $best.Servers }
    ipconfig /flushdns | Out-Null
    $dnsUsed = $best.Name + $mixNote
    if ($hijack) {
        if (-not (& $hij)) { Fixed "DNS заменён на $($best.Name): подмена ответов прекратилась" }
        else { FixFail 'Подмена DNS продолжается (возможно, перехват на уровне провайдера)'; [void]$global:manual.Add(@('Провайдер перехватывает DNS-запросы', 'Включи DoH в браузере (Chrome/Edge/Firefox → Безопасный DNS) или используй VPN.')) }
    }
    if ($curRes) { Opt "DNS ускорен: $($curRes.Avg) мс → $($best.Avg) мс ($($best.Name)$mixNote)" } else { Opt "Выбран DNS: $($best.Name) ($($best.Avg) мс)" }
    if ([Environment]::OSVersion.Version.Build -ge 22000) {
        $doh = @{ 'Cloudflare' = 'https://cloudflare-dns.com/dns-query'; 'Google' = 'https://dns.google/dns-query'; 'Quad9' = 'https://dns.quad9.net/dns-query'; 'Yandex' = 'https://common.dns.yandex.net/dns-query' }
        $dohN = 0
        foreach ($s in $best.Servers) {
            $tpl = $null
            foreach ($dn in $doh.Keys) { if (@($dnsList[$dn]) -contains $s) { $tpl = $doh[$dn] } }
            if (-not $tpl) { continue }
            if ($global:crimea -and -not (TcpTest $s 443 2000)) { Dbg "DoH: $s по 443 недоступен, шифрование не включаю"; continue }
            J @{ T = 'doh'; S = $s }
            netsh dns add encryption server=$s dohtemplate=$tpl autoupgrade=yes udpfallback=yes | Out-Null
            $dohN++
        }
        if ($dohN -gt 0) { Opt 'Включено шифрование DNS (DoH): провайдер не сможет подменять запросы' }
    }
} elseif ($best.Name -like 'Текущий*') {
    $dnsUsed = 'провайдера (оставлен)'
    Pass "DNS провайдера достаточно быстр ($($best.Avg) мс): оставляю"
} else {
    Info 'DNS оставлен без изменений.'
}
# ---------------------------------------------------------------- 8. ПРОКСИ И HOSTS
Step 'Прокси, переменные окружения, файл hosts'
$ps = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings'
$ie = Get-ItemProperty $ps
if (($ie.ProxyEnable -eq 1) -and (ProxyAlive $ie.ProxyServer)) { Info "Системный прокси $($ie.ProxyServer) включён и отвечает (VPN/прокси-клиент): не трогаю." }
AutoFix 'Системный прокси' "Системный прокси ($($ie.ProxyServer)) мёртв - сайты не открываются (ERR_PROXY_CONNECTION_FAILED)" {
    $q = Get-ItemProperty $ps
    ($q.ProxyEnable -eq 1) -and -not (ProxyAlive $q.ProxyServer)
} {
    RegSet $ps 'ProxyEnable' 0
} 'Мёртвый прокси отключён - сайты открываются напрямую (адрес прокси сохранён: включить обратно можно в Параметры → Сеть → Прокси)'
AutoFix 'PAC-скрипт автонастройки прокси' 'Задан скрипт автонастройки прокси, но он недоступен - сайты не открываются' {
    $u = (Get-ItemProperty $ps).AutoConfigURL
    $u -and -not (UrlReachable $u)
} {
    RegDel $ps 'AutoConfigURL'
} 'Недоступный PAC-скрипт убран'
AutoFix 'WinHTTP-прокси' 'Системный WinHTTP-прокси указывает в никуда (ломает обновления и часть программ)' {
    $m = [regex]::Match((netsh winhttp show proxy | Out-String), '([\w\.\-]+):(\d{2,5})')
    $m.Success -and -not (TcpTest $m.Groups[1].Value ([int]$m.Groups[2].Value) 1500)
} {
    netsh winhttp reset proxy
} 'WinHTTP-прокси сброшен'
$anyEnv = $false
foreach ($ev in 'HTTP_PROXY', 'HTTPS_PROXY', 'ALL_PROXY') {
    $val = [Environment]::GetEnvironmentVariable($ev, 'User')
    if ($val) {
        $anyEnv = $true
        AutoFix "Переменная $ev" "Переменная окружения $ev=$val указывает на недоступный прокси" {
            $v = [Environment]::GetEnvironmentVariable($ev, 'User')
            $v -and -not (ProxyAlive $v)
        } {
            J @{ T = 'env'; N = $ev; V = [Environment]::GetEnvironmentVariable($ev, 'User') }
            [Environment]::SetEnvironmentVariable($ev, $null, 'User')
        } "Переменная $ev удалена"
    }
}
if (-not $anyEnv) { Pass 'Переменные окружения прокси: не заданы' }

$hp = "$env:SystemRoot\System32\drivers\etc\hosts"
# Блокировкой считается только перенаправление самих основных доменов (не трекеров и не телеметрии:
# такие записи пользователь мог добавить осознанно).
$hostRx = '^(www\.)?(google\.com|youtube\.com|gstatic\.com|discord\.com|discordapp\.com|github\.com|microsoft\.com|windowsupdate\.com|update\.microsoft\.com|login\.live\.com|live\.com|cloudflare\.com|yandex\.ru|yandex\.com|ya\.ru|vk\.com|telegram\.org|t\.me|steampowered\.com|steamcommunity\.com|wikipedia\.org|twitch\.tv|amazon\.com|apple\.com|facebook\.com|instagram\.com)$'
function HostsBlocked($line) {
    if (-not $line -or $line -match '^\s*#' -or -not $line.Trim()) { return $false }
    $tok = @(($line -replace '#.*$', '').Trim() -split '\s+')
    if ($tok.Count -lt 2) { return $false }
    if (@('127.0.0.1', '0.0.0.0', '::1', '::') -notcontains $tok[0]) { return $false }
    return [bool]($tok[1..($tok.Count - 1)] | Where-Object { $_ -match $hostRx })
}
function HostsFix($line) {
    $tok = @(($line -replace '#.*$', '').Trim() -split '\s+')
    $keep = @($tok[1..($tok.Count - 1)] | Where-Object { $_ -notmatch $hostRx })
    if ($keep.Count -eq 0) { return ('# [YKYC отключено] ' + $line.Trim()) }
    return ($tok[0] + ' ' + ($keep -join ' '))
}
AutoFix 'Файл hosts' 'В файле hosts основные сайты перенаправлены на 127.0.0.1/0.0.0.0 - поэтому они не открываются' {
    [bool](Get-Content $hp | Where-Object { HostsBlocked $_ })
} {
    $hb = Join-Path $work ("hosts_backup_{0}.txt" -f $stamp)
    Copy-Item $hp $hb -Force
    J @{ T = 'hosts'; B = $hb }
    (Get-Item $hp).Attributes = 'Normal'
    $new = @(Get-Content $hp | ForEach-Object { if (HostsBlocked $_) { HostsFix $_ } else { $_ } })
    [IO.File]::WriteAllLines($hp, $new, (New-Object Text.UTF8Encoding $false))
    ipconfig /flushdns | Out-Null
} 'Блокирующие записи в hosts закомментированы (не удалены), копия файла сохранена'
$cust = @(Get-Content $hp | Where-Object { $_ -and $_ -notmatch '^\s*#' })
if ($cust.Count -gt 0) { Info "В hosts осталось $($cust.Count) пользовательских записей (не блокирующих)." }

# ---------------------------------------------------------------- 9. ВРЕМЯ И TLS
Step 'Время, сертификаты и TLS (ошибки SSL в браузере)'
$skew = TimeSkew
if ($skew -ne $null) { Info ("Расхождение системных часов с интернетом: {0} сек" -f [int]$skew) } else { Info 'Не удалось сверить часы по HTTP.' }
$ntpPeers = if ($global:crimea) { 'ru.pool.ntp.org,ntp1.vniiftri.ru,time.cloudflare.com' } else { 'time.windows.com,time.cloudflare.com' }
AutoFix 'Системное время' 'Часы компьютера неверны - из-за этого ошибки сертификатов (ERR_CERT_DATE_INVALID)' {
    $s = TimeSkew
    ($s -ne $null) -and ($s -gt 90)
} {
    Set-Service -Name w32time -StartupType Automatic
    Start-Service w32time
    w32tm /config /syncfromflags:manual /manualpeerlist:"$ntpPeers" /update | Out-Null
    w32tm /resync /force | Out-Null
    Start-Sleep -Seconds 3
} 'Время синхронизировано с интернетом'
AutoFix 'TLS 1.2 в настройках Windows (WinINET)' 'TLS 1.2 отключён в настройках интернета - сайты дают ошибку SSL / ERR_SSL_VERSION_OR_CIPHER_MISMATCH' {
    $v = (Get-ItemProperty $ps).SecureProtocols
    ($v -ne $null) -and (($v -band 0x800) -eq 0)
} {
    $spv = (Get-ItemProperty $ps).SecureProtocols
    RegSet $ps 'SecureProtocols' ([int]($spv -bor 0x800))   # добавляем только бит TLS 1.2, остальные настройки не трогаем
} 'TLS 1.2 включён в настройках интернета'
$sch = 'HKLM:\SYSTEM\CurrentControlSet\Control\SecurityProviders\SCHANNEL\Protocols\TLS 1.2\Client'
AutoFix 'TLS 1.2 клиент (SCHANNEL)' 'TLS 1.2 клиент отключён в реестре Windows - многие HTTPS-сайты не открываются' {
    $q = Get-ItemProperty -Path $sch
    $q -and (($q.Enabled -eq 0) -or ($q.DisabledByDefault -eq 1))
} {
    RegSet $sch 'Enabled' 1
    RegSet $sch 'DisabledByDefault' 0
} 'TLS 1.2 клиент включён'

# ---------------------------------------------------------------- 10. IPv6
Step 'IPv6: зависания при открытии сайтов'
$v6 = @(Get-NetIPAddress -AddressFamily IPv6 | Where-Object { $_.IPAddress -match '^[23]' -and $_.PrefixOrigin -ne 'WellKnown' })   # только глобальные адреса (ULA fd../fc.. и link-local не считаем)
$dc = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip6\Parameters').DisabledComponents
if ($v6.Count -eq 0) {
    Pass 'IPv6: провайдер не выдаёт глобальный адрес, проблем нет'
} elseif (Test6) {
    Pass 'IPv6: работает корректно'
} elseif (($null -ne $dc) -and ((([int]$dc -band 32) -ne 0) -or ([int]$dc -eq 255))) {
    Advice 'IPv6 не работает, хотя приоритет IPv4 уже выставлен' 'Проверь настройки IPv6 на роутере или отключи IPv6 в свойствах адаптера.'
} else {
    AutoFixNV 'IPv6' 'IPv6 включён, но не работает: сайты долго открываются или виснут (браузер ждёт таймаут IPv6)' {
        $true
    } {
        $tp = 'HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip6\Parameters'
        RegSet $tp 'DisabledComponents' ([int]([int]$dc -bor 32))   # чужие биты настроек IPv6 сохраняются
    } 'Приоритет переключён на IPv4: задержки из-за IPv6 исчезнут (после перезагрузки)'
}

# ---------------------------------------------------------------- 11. NCSI
Step 'Индикатор подключения Windows ("Нет интернета")'
$nla = 'HKLM:\SYSTEM\CurrentControlSet\Services\NlaSvc\Parameters\Internet'
AutoFix 'Проверка подключения (NCSI)' 'Проверка подключения NCSI отключена - Windows может показывать "Нет интернета" при рабочем соединении' {
    (Get-ItemProperty $nla).EnableActiveProbing -eq 0
} {
    RegSet $nla 'EnableActiveProbing' 1
    Restart-Service NlaSvc -Force
} 'NCSI включён, статус подключения обновится'
$nc = try { (Invoke-WebRequest 'http://www.msftconnecttest.com/connecttest.txt' -UseBasicParsing -TimeoutSec 8).Content } catch { $null }
if ($null -eq $nc) { Info 'Контрольная HTTP-страница Microsoft не загрузилась.' }
elseif ("$nc".Trim() -eq 'Microsoft Connect Test') { Pass 'HTTP-трафик не подменяется провайдером: в норме' }
else { Advice 'Провайдер или роутер подменяет HTTP-ответы (captive portal, реклама)' 'Открой любой http-сайт и пройди авторизацию на странице провайдера; проверь роутер.' }

# ---------------------------------------------------------------- 12. MTU
Step 'MTU: подбор оптимального размера пакета'
$tcpp = 'HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters'
AutoFixNV 'Path MTU Discovery' 'Определение MTU по маршруту отключено в реестре - крупные пакеты теряются, часть сайтов зависает' {
    (Get-ItemProperty $tcpp).EnablePMTUDiscovery -eq 0
} {
    RegSet $tcpp 'EnablePMTUDiscovery' 1
} 'Path MTU Discovery включён (вступит в силу после перезагрузки)'
# Автоподстройка без тестов: PMTUD включён всегда, а «чёрные дыры» (когда сеть или VPN режут крупные пакеты молча) Windows обходит сама
if (RegSet $tcpp 'EnablePMTUDiscovery' 1) { $global:needReboot = $true }
if (RegSet $tcpp 'EnablePMTUBHDetect' 1) { Opt 'Включено обнаружение «чёрных дыр» MTU: если провайдер или VPN молча режут крупные пакеты, Windows сама снижает размер пакета (автоподстройка без тестов; вступит в силу после перезагрузки)'; $global:needReboot = $true }
$mtuAds = if ($withGw.Count) { @($withGw) } else { @($ads) }
$mtu = 'не определён'
$mt = $null
$pg = New-Object Net.NetworkInformation.Ping
foreach ($tg in '1.1.1.1', '8.8.8.8') {
    try { if ($pg.Send($tg, 1500).Status -eq 'Success') { $mt = $tg; break } } catch {}
}
if ($mt) {
    $po = New-Object Net.NetworkInformation.PingOptions(64, $true)
    # проба: пакет с запретом фрагментации, дважды (одиночная потеря не должна занижать MTU)
    $probe = {
        param($sz)
        foreach ($try in 1, 2) {
            $bf = New-Object byte[] $sz
            try { if ($pg.Send($mt, 1500, $bf, $po).Status -eq 'Success') { return $true } } catch {}
        }
        return $false
    }
    # бинарный поиск вместо перебора с шагом 4: около 7 проб вместо десятков
    $pl = 0
    Busy 'Проверяю размер пакета: 1472'
    if (& $probe 1472) { $pl = 1472 }
    elseif (& $probe 1200) {
        $lo = 1200; $hi = 1472
        while (($hi - $lo) -gt 4) {
            $mid = [int](($lo + $hi) / 2)
            Busy "Проверяю размер пакета: $mid"
            if (& $probe $mid) { $lo = $mid } else { $hi = $mid }
        }
        $pl = $lo
    }
    BusyEnd
    if ($pl -gt 0) {
        $mtu = [math]::Max(1280, $pl + 28)
        Info "Максимальный MTU до интернета: $mtu"
        if ($global:vpnFull) { Info 'VPN активен: MTU адаптеров не фиксирую (иначе заниженное значение останется после отключения VPN). Подстройкой занимаются VPN-клиент и Path MTU Discovery.'; $mtuAds = @() }
        foreach ($a in $mtuAds) {
            $idx = $a.ifIndex; $nm = $a.Name
            AutoFix "MTU на '$nm'" "MTU на '$nm' больше допустимого ($mtu): пакеты режутся, часть сайтов не открывается" {
                (Get-NetIPInterface -InterfaceIndex $idx -AddressFamily IPv4).NlMtu -gt $mtu
            } {
                MtuSet $idx $nm $mtu
            } "MTU на '$nm' установлен в $mtu"
        }
    } else { Info 'Не удалось подобрать MTU (ICMP режется). Пропускаю.' }
} else { Info 'Нет ответа на ping: MTU не проверяю.' }

# ---------------------------------------------------------------- 13. ОЧИСТКА СТЕКА
Step 'Безопасная очистка сетевых кэшей'
ipconfig /flushdns | Out-Null;  Clear-DnsClientCache; arp -d * | Out-Null;            Ok 'Кэши DNS и ARP очищены'
$global:checks += 2
# ---------------------------------------------------------------- 14. ДОП. ПРОВЕРКИ
Step 'Дополнительные проверки: брандмауэр, драйверы, нагрузка'
AutoFix 'Исходящий трафик брандмауэра' 'Брандмауэр блокирует весь исходящий трафик по умолчанию - интернет не работает' {
    [bool](Get-NetFirewallProfile | Where-Object { $_.Enabled -eq 'True' -and $_.DefaultOutboundAction -eq 'Block' })
} {
    Get-NetFirewallProfile | Where-Object { $_.DefaultOutboundAction -eq 'Block' } | ForEach-Object {
        J @{ T = 'fw'; N = "$($_.Name)"; V = 'Block' }
        Set-NetFirewallProfile -Name $_.Name -DefaultOutboundAction Allow
    }
} 'Исходящий трафик разрешён (политика по умолчанию Allow)'

$doPol = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization'
$doCfg = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\DeliveryOptimization\Config'
AutoFix 'Раздача обновлений Windows' 'Windows раздаёт скачанные обновления другим компьютерам в интернете (Delivery Optimization): это съедает исходящий канал и даёт лаги' {
    $m = (Get-ItemProperty $doPol).DODownloadMode
    if ($null -eq $m) { $m = (Get-ItemProperty $doCfg).DODownloadMode }
    ($null -ne $m) -and ($m -eq 3)   # 3 = раздача в интернет; 2 (группа) и 1 (локальная сеть) в интернет не раздают
} {
    RegSet $doPol 'DODownloadMode' 1
} 'Раздача обновлений ограничена локальной сетью: в интернет Windows больше ничего не раздаёт (в Параметрах может появиться пометка «управляется организацией»)'

$drivers = @(Get-CimInstance Win32_PnPSignedDriver | Where-Object { $_.DeviceClass -eq 'NET' })
foreach ($pa in (Get-NetAdapter -Physical | Where-Object { $_.InterfaceDescription -notmatch 'Bluetooth' })) {
    $dv = $drivers | Where-Object { $_.DeviceID -eq $pa.PnPDeviceID } | Select-Object -First 1
    if ($dv -and $dv.DriverDate -and "$($dv.DriverProviderName)" -ne 'Microsoft') {   # у встроенных драйверов Microsoft дата всегда «старая», совета тут нет
        $age = ((Get-Date) - $dv.DriverDate).TotalDays / 365
        if ($age -ge 4) { Advice "Драйвер адаптера '$($pa.Name)' старый ($($dv.DriverDate.ToString('dd.MM.yyyy')))" 'Обнови драйвер сетевой карты/Wi-Fi с сайта производителя ноутбука или материнской платы.' }
        else { Pass "Драйвер адаптера '$($pa.Name)' свежий ($($dv.DriverDate.ToString('dd.MM.yyyy')))" }
    }
}

$top = Get-NetTCPConnection | Where-Object { $_.OwningProcess -gt 4 -and $_.State -ne 'TimeWait' } | Group-Object OwningProcess | Sort-Object Count -Descending | Select-Object -First 1
if ($top) {
    $pn = (Get-Process -Id ([int]$top.Name)).ProcessName
    if ($top.Count -gt 300) { Advice "Процесс '$pn' держит аномально много соединений ($($top.Count))" 'Это может быть торрент-клиент, майнер или вредоносная программа: он забивает канал и вызывает лаги. Проверь его.' }
    else { Pass "Нагрузка на сеть: самый активный процесс '$pn' ($($top.Count) соединений), норма" }
}
# ---------------------------------------------------------------- 15. ГЛУБОКОЕ АВТОИСПРАВЛЕНИЕ
Step 'Глубокое автоисправление: скрытые причины сбоев'
function InSubnet($a, $b, $p) {
    try {
        $x = [Net.IPAddress]::Parse($a).GetAddressBytes(); $y = [Net.IPAddress]::Parse($b).GetAddressBytes(); $bits = [int]$p
        for ($i = 0; $i -lt 4; $i++) {
            $m = if ($bits -ge 8) { 255 } elseif ($bits -le 0) { 0 } else { (255 -shl (8 - $bits)) -band 255 }
            $bits -= 8
            if (($x[$i] -band $m) -ne ($y[$i] -band $m)) { return $false }
        }
        return $true
    } catch { return $true }
}
function DnsReset($a) {
    $cur = @((Get-DnsClientServerAddress -InterfaceIndex $a.ifIndex -AddressFamily IPv4).ServerAddresses)
    if (-not $cur.Count) { $cur = @('1.1.1.1') }
    DnsSet $a $cur   # только чтобы записать прежнее состояние в журнал отката
    Set-DnsClientServerAddress -InterfaceIndex $a.ifIndex -ResetServerAddresses
}

# --- 1. Остатки «ускорителей интернета»: параметры, которые на деле режут скорость и рвут соединения ---
$junk = @(
    @{ P = $tcpp; N = 'TcpWindowSize';           D = 'фиксированное окно TCP (отключает автонастройку, режет скорость)'; Bad = { param($v) $true } },
    @{ P = $tcpp; N = 'GlobalMaxTcpWindowSize';  D = 'принудительный максимум окна TCP';                                  Bad = { param($v) $true } },
    @{ P = $tcpp; N = 'Tcp1323Opts';             D = 'отключено масштабирование окна TCP (потолок скорости ~5 Мбит/с на дальних серверах)'; Bad = { param($v) $v -eq 0 } },
    @{ P = $tcpp; N = 'SackOpts';                D = 'отключено избирательное подтверждение TCP (SACK) - тормоза при потерях'; Bad = { param($v) $v -eq 0 } },
    @{ P = $tcpp; N = 'DefaultTTL';              D = 'слишком маленький TTL - далёкие сайты не открываются';                Bad = { param($v) $v -lt 32 } },
    @{ P = $tcpp; N = 'EnablePMTUDiscovery';     D = 'отключено определение размера пакета - зависания на части сайтов';    Bad = { param($v) $v -eq 0 } },
    @{ P = $tcpp; N = 'DisableTaskOffload';      D = 'отключена аппаратная разгрузка сетевой карты - нагрузка на CPU и лаги'; Bad = { param($v) $v -eq 1 } },
    @{ P = $tcpp; N = 'DisableDHCPMediaSense'; D = 'отключено определение подключения кабеля: после перезагрузки роутера или отключения света сеть сама не возвращается'; Bad = { param($v) $v -eq 1 } },
    @{ P = $tcpp; N = 'TcpMaxDataRetransmissions'; D = 'слишком мало повторных передач - соединения рвутся при малейших потерях'; Bad = { param($v) $v -lt 3 } },
    @{ P = 'HKLM:\SYSTEM\CurrentControlSet\Services\Dnscache\Parameters'; N = 'MaxCacheTtl'; D = 'DNS-кэш почти отключён (лишние запросы и задержки)'; Bad = { param($v) $v -lt 60 } },
    @{ P = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Psched'; N = 'NonBestEffortLimit'; D = 'зарезервирована часть канала под QoS'; Bad = { param($v) $v -gt 0 } }
)
foreach ($a in $ads) {
    $ik = "HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces\$($a.InterfaceGuid)"
    $junk += @{ P = $ik; N = 'TcpWindowSize'; D = "фиксированное окно TCP на '$($a.Name)'"; Bad = { param($v) $true } }
    $junk += @{ P = $ik; N = 'MTU'; D = "принудительный MTU в реестре на '$($a.Name)'"; Bad = { param($v) ($v -lt 1400) -or ($v -gt 1500) } }
}
$junkN = 0
foreach ($it in $junk) {
    $o = Get-ItemProperty -Path $it.P -Name $it.N
    if (-not $o) { continue }
    $val = $o.($it.N)
    if ($null -eq $val -or -not (& $it.Bad $val)) { continue }
    $junkN++
    AutoFix "Твик $($it.N)" "Найден остаток «твика»: $($it.N) = $val - $($it.D)" {
        $x = Get-ItemProperty -Path $it.P -Name $it.N
        [bool]($x -and ($x.PSObject.Properties.Name -contains $it.N))
    } @(
        { [void](RegDel $it.P $it.N) },
        { Remove-ItemProperty -Path $it.P -Name $it.N -Force }
    ) "Параметр $($it.N) удалён - Windows использует свои оптимальные значения (вступит в силу после перезагрузки)" 1
    $global:needReboot = $true
}
if ($junkN -eq 0) { Pass 'Остатков сторонних «твиков» TCP/IP, режущих скорость, не найдено' }

# --- 2. Мёртвый локальный DNS (остаток AdGuard, dnscrypt, Acrylic и т.п. после удаления) ---
foreach ($a in $ads) {
    $nm = $a.Name; $ix = $a.ifIndex
    AutoFix "Локальный DNS на '$nm'" "На '$nm' указан DNS 127.0.0.1/::1, но на нём ничего не слушает (остаток удалённой программы) - сайты не открываются" {
        $sv = @((Get-DnsClientServerAddress -InterfaceIndex $ix).ServerAddresses)
        $lo = @($sv | Where-Object { @('127.0.0.1', '::1', '0.0.0.0') -contains $_ })
        ($lo.Count -gt 0) -and -not (Get-NetUDPEndpoint -LocalPort 53)
    } @(
        { DnsReset $a; ipconfig /renew "$nm" | Out-Null },
        { DnsSet $a @('1.1.1.1', '8.8.8.8') }
    ) "DNS на '$nm' исправлен" 4
}

# --- 3. Маршруты по умолчанию через отключённые адаптеры (остатки VPN, Wi-Fi, виртуальных сетей) ---
$deadRt = @(Get-NetRoute -DestinationPrefix '0.0.0.0/0' | Where-Object { $ad2 = Get-NetAdapter -InterfaceIndex $_.ifIndex; $ad2 -and $ad2.Status -ne 'Up' })
if ($deadRt.Count -eq 0) { Pass 'Маршруты по умолчанию: «мёртвых» нет' }
foreach ($rt in $deadRt) {
    $rix = $rt.ifIndex; $rnh = $rt.NextHop; $rmt = $rt.RouteMetric
    AutoFix "Мёртвый маршрут через интерфейс $rix" "Есть маршрут по умолчанию через отключённый адаптер (интерфейс $rix, шлюз $rnh) - часть трафика уходит в никуда" {
        [bool](Get-NetRoute -DestinationPrefix '0.0.0.0/0' -InterfaceIndex $rix -NextHop $rnh)
    } @(
        { J @{ T = 'route'; Idx = $rix; NH = $rnh; M = [int]$rmt }; Remove-NetRoute -DestinationPrefix '0.0.0.0/0' -InterfaceIndex $rix -NextHop $rnh -Confirm:$false },
        { route delete 0.0.0.0 mask 0.0.0.0 $rnh IF $rix | Out-Null }
    ) 'Мёртвый маршрут удалён' 2
}

# --- 4. Зависший ARP-кэш шлюза ---
if ($gw) {
    $gwIf = $gwCfg.InterfaceAlias
    if (-not $gwIf) { $gwIf = $ads[0].Name }
    AutoFix 'ARP-запись шлюза' 'Шлюз числится в таблице ARP как недоступный (зависший кэш или конфликт адресов) - связь с роутером нестабильна' {
        [void](PingTest $gw 2)
        @(Get-NetNeighbor -IPAddress $gw -AddressFamily IPv4 | Where-Object { @('Unreachable', 'Incomplete') -contains "$($_.State)" }).Count -gt 0
    } @(
        { arp -d * | Out-Null; netsh int ip delete arpcache | Out-Null },
        { Restart-NetAdapter -Name $gwIf -Confirm:$false; Start-Sleep -Seconds 7; ipconfig /renew "$gwIf" | Out-Null }
    ) 'ARP-запись шлюза обновлена, связь с роутером восстановлена' 4
}

# --- 5. Конфликт IP-адресов ---
AutoFix 'Конфликт IP-адресов' 'Обнаружен конфликт IP-адресов (Duplicate): другое устройство в сети использует такой же адрес' {
    @(Get-NetIPAddress -AddressFamily IPv4 | Where-Object { "$($_.AddressState)" -eq 'Duplicate' }).Count -gt 0
} @(
    { ipconfig /release | Out-Null; Start-Sleep -Seconds 2; ipconfig /renew | Out-Null },
    { foreach ($x in $ads) { Restart-NetAdapter -Name $x.Name -Confirm:$false }; Start-Sleep -Seconds 8; ipconfig /renew | Out-Null }
) 'Конфликт устранён: получен новый адрес' 8

# --- 6. Статический IP с шлюзом из другой подсети (после смены роутера) ---
foreach ($a in $ads) {
    $nm = $a.Name; $ix = $a.ifIndex
    AutoFix "Статический IP на '$nm'" "На '$nm' вручную задан IP, а шлюз находится в другой подсети - сеть не работает (типично после смены роутера или провайдера)" {
        $io = Get-NetIPAddress -InterfaceIndex $ix -AddressFamily IPv4 | Where-Object { "$($_.PrefixOrigin)" -eq 'Manual' } | Select-Object -First 1
        $g2 = (Get-NetIPConfiguration -InterfaceIndex $ix).IPv4DefaultGateway.NextHop
        [bool]($io -and $g2 -and -not (InSubnet $io.IPAddress $g2 $io.PrefixLength))
    } @(
        {
            $io = Get-NetIPAddress -InterfaceIndex $ix -AddressFamily IPv4 | Where-Object { "$($_.PrefixOrigin)" -eq 'Manual' } | Select-Object -First 1
            Dbg "прежняя статика на '$nm': $($io.IPAddress)/$($io.PrefixLength)"
            Remove-NetRoute -InterfaceIndex $ix -DestinationPrefix '0.0.0.0/0' -Confirm:$false
            Remove-NetIPAddress -InterfaceIndex $ix -AddressFamily IPv4 -Confirm:$false
            Set-NetIPInterface -InterfaceIndex $ix -Dhcp Enabled
            DnsReset $a
            ipconfig /renew "$nm" | Out-Null
        }
    ) "'$nm' переведён на автоматическое получение адреса (DHCP)" 8
}

# --- 7. Драйвер сетевого устройства в состоянии ошибки ---
$netErr = @(Get-PnpDevice -Class Net | Where-Object { "$($_.Status)" -eq 'Error' })
if ($netErr.Count -eq 0) { Pass 'Драйверы сетевых устройств: ошибок нет' }
foreach ($dv in $netErr) {
    $iid = $dv.InstanceId; $dn = $dv.FriendlyName
    AutoFix "Драйвер «$dn»" "Сетевое устройство «$dn» в состоянии ошибки (драйвер не загружен или завис)" {
        "$((Get-PnpDevice -InstanceId $iid).Status)" -eq 'Error'
    } @(
        { Disable-PnpDevice -InstanceId $iid -Confirm:$false; Start-Sleep -Seconds 2; Enable-PnpDevice -InstanceId $iid -Confirm:$false },
        { pnputil /restart-device "$iid" | Out-Null },
        { pnputil /scan-devices | Out-Null }
    ) "Устройство «$dn» перезапущено и работает" 6
}

# --- 9. Ожидающая перезагрузка и быстрый запуск ---
$pend = (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending') -or (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired')
if ($pend) { Advice 'Windows ожидает перезагрузку (недоустановлены обновления/драйверы)' 'Пока перезагрузка не выполнена, сетевые драйверы и службы могут работать нестабильно. Перезагрузи ПК (именно «Перезагрузка», а не «Завершение работы»).' }
else { Pass 'Отложенных перезагрузок нет' }
$upDays = 0; try { $upDays = ((Get-Date) - (Get-CimInstance Win32_OperatingSystem).LastBootUpTime).TotalDays } catch {}
$fastSt = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power').HiberbootEnabled
if ($fastSt -eq 1 -and $upDays -gt 7) { Advice ("Быстрый запуск включён, а ПК не перезагружался {0:N0} дн." -f $upDays) 'При быстром запуске «Завершение работы» не очищает драйверы и сетевой стек, ошибки копятся неделями. Раз в несколько дней делай «Перезагрузку».' }

# --- 10. Перегруженные соединения: утечки сокетов, раздачи, вредоносные программы ---
$tcpAll = @(Get-NetTCPConnection)
$twN = @($tcpAll | Where-Object { "$($_.State)" -eq 'TimeWait' }).Count
$top = @($tcpAll | Where-Object { @('Established', 'SynSent', 'CloseWait') -contains "$($_.State)" } | Group-Object OwningProcess | Sort-Object Count -Descending | Select-Object -First 3)
$hog = $null
if ($top.Count -and $top[0].Count -gt 1500) { $pn = (Get-Process -Id ([int]$top[0].Name)).ProcessName; $hog = "$pn ($($top[0].Count) соединений)" }
if ($hog) { Advice "Одна программа держит аномально много соединений: $hog" 'Это перегружает роутер и вызывает «залипание» интернета (торрент-клиент, утечка сокетов или вредоносная программа). Закрой или перезапусти её; если не знаешь, что это, проверь автозагрузку и антивирусом.' }
elseif ($twN -gt 15000) { Advice "Скопилось $twN закрытых TCP-соединений (TIME_WAIT) - порты на исходе" 'Перезагрузка очистит их; параметр TcpTimedWaitDelay уже уменьшен.' }
else { Pass 'Нагрузка на таблицу соединений нормальная' }
# ---------------------------------------------------------------- 16. TCP
Step 'Оптимизация TCP/IP (с проверкой результата и откатом)'
# --- Дальше идут только ОПТИМИЗАЦИИ. Ставлю контрольную точку: если после них связь станет хуже, откатятся только они (исправления выше останутся) ---
$global:tuneMark = $global:undo.Count
$stabPre = StabTest 15 $gw
StabPrint 'перед оптимизацией' $stabPre
AutoFix 'Автонастройка окна TCP' 'Автонастройка окна TCP отключена или ограничена - страдает скорость и открытие сайтов' {
    @('disabled', 'highlyrestricted', 'restricted') -contains (TcpGet)['autotuninglevel']
} {
    [void](TcpSet 'autotuninglevel' 'normal')
} 'Автонастройка окна TCP включена (normal)'
# Меняем только то, что отличается от целевого значения. RSC не трогаем: может конфликтовать с VPN/Hyper-V.
$tcpWant = [ordered]@{ heuristics = 'disabled'; ecncapability = 'disabled'; timestamps = 'disabled'; nonsackrttresiliency = 'disabled'; rss = 'enabled' }
# Таймер первой передачи: на обычной проводной/Wi-Fi линии стандартный лучше; мягкий нужен только мобильной сети и нестабильным каналам Крыма
if ($prof.Mobile -or $global:crimea) { $tcpWant['initialRto'] = $prof.Rto }
if ($global:crimea) { $tcpWant['maxsynretransmissions'] = '4' }
$tcpOld = @{}; $tcpChanged = @()
foreach ($k in $tcpWant.Keys) {
    $tcpOld[$k] = (TcpGet)[$k]
    if (TcpSet $k $tcpWant[$k]) { $tcpChanged += $k }
}
if ($tcpChanged.Count -gt 0) {
    if ($bgHeavy) { Info 'Идёт фоновая загрузка: проверку скорости с откатом пропускаю (результат был бы неточным).' }
    if ($prof.Mobile) { Info 'Мобильный интернет: проверку скорости после TCP пропускаю (скорость 4G скачет сильнее, чем эффект настроек, а тест тратит трафик). Итог оценит контрольный тест стабильности.' }
    if ($speedBefore -gt 0 -and -not $bgHeavy -and -not $prof.Mobile) {
        Busy 'Проверяю скорость после изменения TCP...'
        $spT = SpeedBest 5 ($speedBefore * $spK)
        if ($spT -gt 0 -and $spT -lt ($speedBefore * $spK)) { [void](WaitNet 20); $spT2 = SpeedBest 5 ($speedBefore * $spK); if ($spT2 -gt $spT) { $spT = $spT2 } }
        BusyEnd
        if ($spT -gt 0 -and $spT -lt ($speedBefore * $spK)) {
            foreach ($k in $tcpChanged) { [void](TcpSet $k $tcpOld[$k]) }
            Warn "После изменения TCP скорость упала ($speedBefore → $spT Мбит/с): параметры возвращены как были."
            $tcpChanged = @()
        }
    }
    if ($tcpChanged.Count -gt 0) { Opt ("TCP: изменено параметров - {0} ({1})" -f $tcpChanged.Count, ($tcpChanged -join ', ')) }
} else { Pass 'Параметры TCP уже оптимальны' }

$mm = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile'
$ntv = (Get-ItemProperty $mm).NetworkThrottlingIndex
if (($ntv -ne -1) -and ($ntv -ne 4294967295)) {
    if (RegSet $mm 'NetworkThrottlingIndex' 0xffffffff) { Opt 'Снят сетевой троттлинг Windows (он душил сеть при работе мультимедиа)' }
} else { Pass 'Сетевой троттлинг Windows уже снят' }

# QoS-резерв: по умолчанию Windows ничего не резервирует, поэтому трогаем ключ только если политика реально задала резерв
$ps2 = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Psched'
AutoFix 'Резерв полосы под QoS' 'Политика Windows резервирует часть канала под QoS - скорость урезана' {
    $q = (Get-ItemProperty $ps2).NonBestEffortLimit
    ($null -ne $q) -and ($q -gt 0)
} {
    RegSet $ps2 'NonBestEffortLimit' 0
} 'Резерв QoS снят'

# Энергосбережение проводных адаптеров (EEE / Green Ethernet): частая причина микро-обрывов линка
$eeeChanged = 0
foreach ($a in $ads) {
    if ($a.PhysicalMediaType -match '802\.11|Native') { continue }
    $nm = $a.Name
    foreach ($kw in '*EEE', 'EnableGreenEthernet', 'GreenEthernet', 'PowerSavingMode', 'ULPMode') {
        $pr = Get-NetAdapterAdvancedProperty -Name $nm -RegistryKeyword $kw
        if ($pr -and "$($pr.RegistryValue)" -eq '1') {
            J @{ T = 'adv'; Name = $nm; K = $kw; V = '1' }
            Set-NetAdapterAdvancedProperty -Name $nm -RegistryKeyword $kw -RegistryValue 0
            $eeeChanged++
            Opt "'$nm': отключено энергосбережение Ethernet ($kw) - меньше микро-обрывов линка"
        }
    }
}
if ($eeeChanged -gt 0) { Spin 'Адаптер применяет настройку...' 6; [void](VpnWait 30) }
# ---------------------------------------------------------------- 16б. СХЕМА ПИТАНИЯ YKYC NESTA GM
Step 'Схема питания YKYC NESTA GM: все параметры на максимум'
$isLaptop = $false
try {
    # тип корпуса надёжнее наличия «батареи» (ИБП по USB тоже виден как батарея)
    $chs = @((Get-CimInstance Win32_SystemEnclosure).ChassisTypes | ForEach-Object { [int]$_ })
    if ($chs.Count) { $isLaptop = [bool]($chs | Where-Object { @(8, 9, 10, 11, 12, 14, 18, 21, 30, 31, 32) -contains $_ }) }
    else { $isLaptop = [bool](Get-CimInstance Win32_Battery) }
} catch {}
if ($isLaptop) { Info 'Ноутбук: по твоему выбору стабильность важнее заряда. Максимум производительности выставляю и от сети, и от батареи (на батарее заряд будет уходить быстрее, нагрев выше).' }
$isLaptop = $false   # дальше все ветки работают в режиме «максимум везде»
function PwrSet($sub, $stg, $val, $label) {
    $q = powercfg /query SCHEME_CURRENT $sub $stg | Out-String
    $hx = @([regex]::Matches($q, '0x[0-9a-fA-F]{8}') | ForEach-Object { [Convert]::ToInt32($_.Value.Substring(2), 16) })
    if ($hx.Count -lt 2) { return }
    $ac = $hx[$hx.Count - 2]; $dc = $hx[$hx.Count - 1]
    # ноутбук: максимум только от сети, режим работы от батареи не трогаем
    if ($isLaptop) { if ($ac -eq $val) { Pass "${label}: от сети уже на максимуме"; return } }
    elseif ($ac -eq $val -and $dc -eq $val) { Pass "${label}: уже на максимуме"; return }
    J @{ T = 'pcfg2'; Sub = $sub; Stg = $stg; AC = $ac; DC = $dc }
    powercfg /setacvalueindex SCHEME_CURRENT $sub $stg $val | Out-Null
    if (-not $isLaptop) { powercfg /setdcvalueindex SCHEME_CURRENT $sub $stg $val | Out-Null }
    $global:pwrCh++
    Dbg "питание: $label ($ac/$dc -> $val)"
}
$gmName = 'YKYC NESTA GM'
$ultG = 'e9a42b02-d5df-448d-aa00-03f14749eb61'; $hiG = '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c'
$rxG = '[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}'
$curG = [regex]::Match((powercfg /getactivescheme | Out-String), $rxG).Value
$gmG = ''
foreach ($ln in @((powercfg /list | Out-String) -split "`n")) { if ($ln -like "*$gmName*") { $gmG = [regex]::Match($ln, $rxG).Value; break } }
$planOk = $false
if (-not $curG) { Info 'Не удалось определить текущую схему питания: пропускаю.' }
elseif ($gmG) {
    if ($curG -ne $gmG) { powercfg /setactive $gmG | Out-Null; J @{ T = 'plan'; G = $curG; N = '' } }
    $planOk = ((powercfg /getactivescheme | Out-String) -match $gmG)
}
else {
    # создаём свою схему на основе скрытой «Максимальной производительности» (запасные основы: Высокая, текущая)
    foreach ($baseG in @($ultG, $hiG, $curG)) {
        $newG = [regex]::Match((powercfg /duplicatescheme $baseG | Out-String), $rxG).Value
        if (-not $newG) { continue }
        powercfg /changename $newG $gmName 'Максимальная производительность: все параметры на максимум (YKYC NESTA)' | Out-Null
        powercfg /setactive $newG | Out-Null
        if ((powercfg /getactivescheme | Out-String) -match $newG) { J @{ T = 'plan'; G = $curG; N = $newG }; $gmG = $newG; $planOk = $true; break }
        powercfg /setactive $curG | Out-Null
        powercfg /delete $newG | Out-Null
    }
}
if (-not $planOk) { Info 'Создать схему питания не удалось (Modern Standby или ограничение политики): оставляю текущую.' }
else {
    Ok "Активна схема питания «${gmName}»"
    $global:pwrCh = 0
    $pmax = @(
        @('SUB_PROCESSOR', 'PROCTHROTTLEMIN', 100, 'Процессор: минимальное состояние 100%'),
        @('SUB_PROCESSOR', 'PROCTHROTTLEMAX', 100, 'Процессор: максимальное состояние 100%'),
        @('SUB_PROCESSOR', 'CPMINCORES', 100, 'Парковка ядер отключена'),
        @('SUB_PROCESSOR', 'CPMAXCORES', 100, 'Все ядра доступны'),
        @('SUB_PROCESSOR', 'PERFBOOSTMODE', 2, 'Turbo Boost: агрессивный режим'),
        @('SUB_PROCESSOR', 'PERFBOOSTPOL', 100, 'Политика повышения частоты: максимум'),
        @('SUB_PROCESSOR', 'PERFEPP', 0, 'Энергопредпочтение процессора: производительность'),
        @('SUB_PROCESSOR', 'SYSCOOLPOL', 1, 'Охлаждение: активное'),
        @('SUB_SLEEP', 'STANDBYIDLE', 0, 'Автоматический сон отключён (сон рвёт соединения)'),
        @('SUB_SLEEP', 'HIBERNATEIDLE', 0, 'Гибернация по простою отключена'),
        @('SUB_PCIEXPRESS', 'ASPM', 0, 'PCIe ASPM отключён'),
        @('SUB_DISK', 'DISKIDLE', 0, 'Диск не отключается по простою'),
        @('19cbb8fa-5279-450e-9fac-8a3d5fedd0c1', '12bbebe6-58d6-4636-95bb-3217ef867c1a', 0, 'Wi-Fi: максимальная производительность'),
        @('2a737441-1930-4402-8d77-b2bebba308a3', '48e6b7a6-50f5-4782-a5d4-53bb8f07e226', 0, 'USB: выборочная приостановка отключена'),
        @('2a737441-1930-4402-8d77-b2bebba308a3', 'd4e98f31-5ffe-4ce1-be31-1b38b384c009', 0, 'USB 3: LPM отключён'),
        @('44f3beca-a7c0-460e-9df2-bb8b99e0cba6', '3619c3f2-afb2-4afc-b0e9-e7fef372de36', 2, 'Intel Graphics: максимальная производительность'),
        @('e276e160-7cb0-43c6-b20b-73f5dce39954', 'a1662ab2-9d34-4e53-ba8b-2639b9e20857', 3, 'Переключаемая графика: максимальная производительность')
    )
    foreach ($x in $pmax) { PwrSet $x[0] $x[1] $x[2] $x[3] }
    powercfg /setactive SCHEME_CURRENT | Out-Null
    if ($global:pwrCh -gt 0) { Opt ("Схема «{0}»: на максимум выведено параметров - {1} {2}" -f $gmName, $global:pwrCh, $(if ($isLaptop) { '(только от сети: на батарее прежние значения)' } else { '(и от сети, и от батареи)' })) }
    else { Pass 'Все параметры схемы питания уже на максимуме' }
    if ($isLaptop) { Info 'Ноутбук: максимум выставлен только для работы от сети, на батарее остаются прежние значения - заряд не тратится зря.' }
}
$ptk = 'HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerThrottling'
if ($isLaptop) { Info 'Ноутбук: Power Throttling не отключаю (он экономит заряд и снижает нагрев).' }
elseif (RegSet $ptk 'PowerThrottlingOff' 1) { Opt 'Отключён Power Throttling: Windows больше не душит частоту процессора для фоновых процессов (вступит в силу после перезагрузки)'; $global:needReboot = $true }
else { Pass 'Power Throttling уже отключён' }
# ---------------------------------------------------------------- 17. ЭНЕРГОСБЕРЕЖЕНИЕ
Step 'Энергосбережение адаптеров (обрывы и лаги после простоя)'
foreach ($pa in (Get-NetAdapter -Physical | Where-Object { $_.InterfaceDescription -notmatch 'Bluetooth' })) {
    $pid2 = $pa.PnPDeviceID.ToUpper(); $nm = $pa.Name
    AutoFix "Энергосбережение '$nm'" "Windows может отключать адаптер '$nm' для экономии энергии - обрывы Wi-Fi и лаги после простоя" {
        [bool](Get-CimInstance -Namespace root\wmi -ClassName MSPower_DeviceEnable | Where-Object { $_.InstanceName.ToUpper() -like "*$pid2*" -and $_.Enable })
    } {
        Get-CimInstance -Namespace root\wmi -ClassName MSPower_DeviceEnable | Where-Object { $_.InstanceName.ToUpper() -like "*$pid2*" } | ForEach-Object {
            J @{ T = 'pwr'; I = $_.InstanceName }
            $_.Enable = $false
            Set-CimInstance -InputObject $_
        }
    } "Адаптеру '$nm' запрещено засыпать"
}
if ($hasWifi) {
    $pc = powercfg /query SCHEME_CURRENT 19cbb8fa-5279-450e-9fac-8a3d5fedd0c1 12bbebe6-58d6-4636-95bb-3217ef867c1a | Out-String
    $hx = @([regex]::Matches($pc, '0x[0-9a-fA-F]{8}') | ForEach-Object { [Convert]::ToInt32($_.Value.Substring(2), 16) })
    if ($hx.Count -ge 2) {
        $acV = $hx[$hx.Count - 2]; $dcV = $hx[$hx.Count - 1]
        if ($acV -ne 0 -or $dcV -ne 0) {
            J @{ T = 'pcfg'; AC = $acV; DC = $dcV }
            powercfg /setacvalueindex SCHEME_CURRENT 19cbb8fa-5279-450e-9fac-8a3d5fedd0c1 12bbebe6-58d6-4636-95bb-3217ef867c1a 0 | Out-Null
            powercfg /setdcvalueindex SCHEME_CURRENT 19cbb8fa-5279-450e-9fac-8a3d5fedd0c1 12bbebe6-58d6-4636-95bb-3217ef867c1a 0 | Out-Null
            powercfg /setactive SCHEME_CURRENT | Out-Null
            Opt 'Wi-Fi переведён в режим максимальной производительности (на ноутбуке от батареи расход чуть выше)'
        } else { Pass 'Wi-Fi уже в режиме максимальной производительности' }
    }
} else { Pass 'Wi-Fi-адаптера нет: схему питания не трогаю' }
# ---------------------------------------------------------------- 17b. ETHERNET: ГЛУБОКАЯ НАСТРОЙКА АДАПТЕРА
Step 'Ethernet: глубокая настройка адаптера (применение проверяется чтением обратно)'
function EthRead($nm, $k) {
    $pp = Get-NetAdapterAdvancedProperty -Name $nm -RegistryKeyword $k
    if ($pp) { return "$(@($pp.RegistryValue)[0])" }
    return $null
}
function EthClassKey($ad) {
    $base = 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e972-e325-11ce-bfc1-08002be10318}'
    foreach ($ck in @(Get-ChildItem $base)) {
        if ($ck.PSChildName -notmatch '^\d{4}$') { continue }
        $id = "$((Get-ItemProperty -Path $ck.PSPath).NetCfgInstanceId)"
        if ($id -and ($id -ieq "$($ad.InterfaceGuid)")) { return $ck.PSPath }
    }
    return $null
}
# Применяет параметр и ПРОВЕРЯЕТ: ok = принял драйвер; reg = записано напрямую в реестр адаптера; fail = не применилось
function EthApply($ad, $k, $v) {
    $nm = $ad.Name
    Set-NetAdapterAdvancedProperty -Name $nm -RegistryKeyword $k -RegistryValue "$v" -NoRestart
    if ((EthRead $nm $k) -eq "$v") { return 'ok' }
    $ck = EthClassKey $ad
    if ($ck) {
        Set-ItemProperty -Path $ck -Name $k -Value "$v" -Type String -Force
        $ip = Get-ItemProperty -Path $ck
        $pv = $ip.PSObject.Properties[$k]
        if ($pv -and "$($pv.Value)" -eq "$v") { return 'reg' }
    }
    return 'fail'
}
function EthDisp($pp, $v) {
    $rvs = @($pp.ValidRegistryValues | ForEach-Object { "$_" }); $dvs = @($pp.ValidDisplayValues)
    $ix = [array]::IndexOf($rvs, "$v")
    if ($ix -ge 0 -and $dvs.Count -gt $ix) { return "$($dvs[$ix])" }
    return "$v"
}
function EthMaxNum($pp, $cap) {
    $cands = @()
    foreach ($rv in @($pp.ValidRegistryValues)) { $nn = 0; if ([int]::TryParse("$rv", [ref]$nn) -and $nn -le $cap) { $cands += $nn } }
    if ($cands.Count -gt 0) { return [int](($cands | Measure-Object -Maximum).Maximum) }
    $mx = 0; $mn = 0; $st = 1
    try { $mx = [int]$pp.NumericParameterMaxValue } catch {}
    try { $mn = [int]$pp.NumericParameterMinValue } catch {}
    try { $st = [int]$pp.NumericParameterStepValue } catch {}
    if ($mx -le 0) { return 0 }
    $tg = [math]::Min($mx, $cap)
    if ($st -gt 1) { $tg = $tg - (($tg - $mn) % $st) }
    return $tg
}
$eth = @($ads | Where-Object { $_.PhysicalMediaType -notmatch '802\.11|Native' -and "$($_.InterfaceDescription) $($_.Name)" -notmatch 'RNDIS|Remote NDIS|WWAN|Mobile|Cellular|Tether|iPhone|Android|Modem' })
if ($eth.Count -eq 0) { Pass 'Проводного (Ethernet) адаптера в работе нет: шаг пропускаю' }
else {
    $eRxOff = '^(\*FlowControl|FlowControl|\*WakeOnMagicPacket|\*WakeOnPattern|S5WakeOnLan|WakeOnLink|S5WakeOnLink|WakeFromS5|ShutdownWakeOnLan|\*PMARPOffload|\*PMNSOffload|\*RscIPv4|\*RscIPv6|AdaptiveIFS|ITR|\*InterruptModeration|\*EEE|EEELinkAdvertisement|AdvancedEEE|EnableEEE|EnableGreenEthernet|GreenEthernet|\*GreenEthernet|GigaLite|PowerSavingMode|ULPMode|ReduceSpeedOnPowerDown|EnablePME|AutoPowerSaveModeEnabled|NicAutoPowerSaver|EnableSavePowerNow|SavePowerNowEnabled|DeviceSleepOnDisconnect|\*SelectiveSuspend|EnableSelectiveSuspend|EnableDynamicPowerGating|EnableConnectedPowerGating|PowerDownPll)$'
    $ePlan = @()
    foreach ($a in $eth) {
        $nm = $a.Name
        $dr = Get-NetAdapter -Name $nm | Select-Object -First 1
        Info ("'{0}': {1}, линк {2}, {3}" -f $nm, $a.InterfaceDescription, $a.LinkSpeed, $(if ($dr.FullDuplex) { 'полный дуплекс' } else { 'ПОЛУДУПЛЕКС (проблема: проверь кабель и порт)' }))
        foreach ($pp in @(Get-NetAdapterAdvancedProperty -Name $nm -AllProperties)) {
            $k = "$($pp.RegistryKeyword)"
            if (-not $k) { continue }
            $cur = "$(@($pp.RegistryValue)[0])"
            $new = $null
            if ($k -match $eRxOff) {
                $pk = AdvPick $pp '^(Disabled|Off|Disable|Отключ|Выкл|Нет)'
                if ($pk) { $new = $pk[1] }
            }
            elseif ($k -eq '*RSS') {
                $pk = AdvPick $pp '^(Enabled|On|Enable|Включ)'
                if ($pk) { $new = $pk[1] }
            }
            elseif ($k -match '^\*(IPChecksumOffloadIPv4|TCPChecksumOffloadIPv4|TCPChecksumOffloadIPv6)$') {
                if (@($pp.ValidRegistryValues | ForEach-Object { "$_" }) -contains '3') { $new = '3' }
            }
            elseif ($k -eq '*SpeedDuplex') {
                if (@($pp.ValidRegistryValues | ForEach-Object { "$_" }) -contains '0') { $new = '0' }
            }
            elseif ($k -match '^\*(ReceiveBuffers|TransmitBuffers)$') {
                $tg = EthMaxNum $pp 2048
                $c0 = 0; [void][int]::TryParse($cur, [ref]$c0)
                if ($tg -gt 0 -and $c0 -gt 0 -and $c0 -lt $tg) { $new = "$tg" }
            }
            elseif ($k -eq '*NumRssQueues') {
                $tg = EthMaxNum $pp 4
                $c0 = 0; [void][int]::TryParse($cur, [ref]$c0)
                if ($tg -gt 0 -and $c0 -gt 0 -and $c0 -lt $tg) { $new = "$tg" }
            }
            elseif ($k -eq '*JumboPacket') {
                $c0 = 0; [void][int]::TryParse($cur, [ref]$c0)
                if ($c0 -gt 1514) { Info ("'{0}': включены jumbo-кадры ({1}). Для интернета они не нужны и могут давать потери, но в локальной сети (NAS) могут быть нужны, поэтому не трогаю." -f $nm, $c0) }
            }
            if ($null -ne $new -and "$new" -ne $cur) {
                $ePlan += [pscustomobject]@{ N = $nm; K = $k; Old = $cur; New = "$new"; A = $a; Name = "$($pp.DisplayName)"; OldD = "$($pp.DisplayValue)"; NewD = (EthDisp $pp $new) }
            }
        }
    }
    if ($ePlan.Count -eq 0) { Pass 'Параметры Ethernet-адаптера в драйвере уже оптимальны' }
    else {
        Info ('Параметров Ethernet-адаптера для настройки: {0}. Применяю, проверяю чтением обратно и замером, при ухудшении откатываю.' -f $ePlan.Count)
        $eB = StabTest 15 $gw
        $eNames = @($ePlan | ForEach-Object { $_.N } | Select-Object -Unique)
        foreach ($x in $ePlan) { J @{ T = 'adv'; Name = $x.N; K = $x.K; V = $x.Old } }
        $eReg = 0
        foreach ($x in $ePlan) {
            $r = EthApply $x.A $x.K $x.New
            if ($r -eq 'reg') { $eReg++ }
            Dbg ("Ethernet: {0} на '{1}' -> {2}: {3}" -f $x.K, $x.N, $x.New, $r)
        }
        foreach ($n in $eNames) { Restart-NetAdapter -Name $n -Confirm:$false }
        Spin 'Адаптер применяет настройки...' 6
        $eLink = $true
        foreach ($n in $eNames) { if (-not (WaitLink $n $null 60)) { $eLink = [bool](WaitLink $n $null 30) } }
        # Повторная проверка ПОСЛЕ перезапуска: драйвер мог сбросить параметр; что не применилось, применяю заново
        $eRe = 0
        foreach ($x in $ePlan) {
            if ((EthRead $x.N $x.K) -ne "$($x.New)") { $eRe++; [void](EthApply $x.A $x.K $x.New) }
        }
        if ($eRe -gt 0) {
            Info ("После перезапуска {0} парам. адаптер сбросил: применяю повторно." -f $eRe)
            foreach ($n in $eNames) { Restart-NetAdapter -Name $n -Confirm:$false }
            Spin 'Адаптер применяет настройки...' 6
            foreach ($n in $eNames) { if (-not (WaitLink $n $null 60)) { $eLink = [bool](WaitLink $n $null 30) } }
        }
        $eOk = @($ePlan | Where-Object { (EthRead $_.N $_.K) -eq "$($_.New)" })
        $eA = $null
        if ($eLink) { $eA = StabTest 15 $gw }
        $eKeep = [bool]($eLink -and $eA -and (StabKeep $eA $eB))
        $eAll = @($eA)
        for ($rc = 0; $rc -lt 2 -and (-not $eKeep) -and $eLink; $rc++) {
            # решение по одному шумному замеру не принимаю: короткий обрыв у провайдера не повод откатывать настройки
            [void](WaitNet 30); Spin 'Жду стабилизации связи...' 5
            $eN = StabTest 15 $gw
            if ($eN) { $eAll += $eN; $eA = $eN }
            $eKeep = [bool]($eN -and ((StabKeep $eN $eB) -or (StabKeep (StabAvg $eAll) $eB)))
        }
        if ($eKeep) {
            foreach ($x in $ePlan) {
                $isOk = [bool](@($eOk | Where-Object { $_.N -eq $x.N -and $_.K -eq $x.K }).Count)
                if ($isOk) { Ok ("{0}: {1} → {2}  [проверено]" -f $x.Name, $x.OldD, $x.NewD) }
                else { Warn ("{0}: драйвер не принял значение «{1}» (параметр остался «{2}»)" -f $x.Name, $x.NewD, (EthRead $x.N $x.K)) }
            }
            Opt ('Ethernet-адаптер настроен: подтверждено {0} из {1} параметров (напрямую через реестр: {2}). Потери {3}% → {4}%, джиттер {5} → {6} мс' -f $eOk.Count, $ePlan.Count, $eReg, $eB.Loss, $eA.Loss, $eB.Jitter, $eA.Jitter)
        }
        else {
            foreach ($x in $ePlan) { [void](EthApply $x.A $x.K $x.Old) }
            foreach ($n in $eNames) { Restart-NetAdapter -Name $n -Confirm:$false }
            Spin 'Возвращаю прежние настройки адаптера...' 6
            foreach ($n in $eNames) { [void](WaitLink $n $null 45) }
            Info 'Настройки Ethernet-адаптера три раза подряд ухудшили замер: возвращены как были.'
        }
    }
    # --- Управление питанием адаптера (Windows-уровень): не засыпает, не «просыпается» по пакетам, без выгрузки ARP/NS ---
    foreach ($a in $eth) {
        $nm = $a.Name; $pmCh = 0
        $pm = Get-NetAdapterPowerManagement -Name $nm
        if ($pm) {
            foreach ($k in 'AllowComputerToTurnOffDevice', 'SelectiveSuspend', 'WakeOnMagicPacket', 'WakeOnPattern', 'D0PacketCoalescing', 'DeviceSleepOnDisconnect', 'ArpOffload', 'NSOffload') {
                if ("$($pm.$k)" -ne 'Enabled') { continue }
                J @{ T = 'npm'; Name = $nm; K = $k; V = 'Enabled' }
                $hh = @{ Name = $nm; NoRestart = $true }; $hh[$k] = 'Disabled'
                Set-NetAdapterPowerManagement @hh
                $chk = "$((Get-NetAdapterPowerManagement -Name $nm).$k)"
                if ($chk -ne 'Disabled') { Warn "Управление питанием '$nm': параметр $k не отключился (драйвер не поддерживает)" } else { $pmCh++ }
            }
        }
        if ($pmCh -gt 0) { Opt "'$nm': питание адаптера: запрещено засыпание, пробуждение по пакетам и выгрузка ARP/NS ($pmCh парам., проверено)" }
        else { Pass "'$nm': управление питанием адаптера уже оптимально" }
        # --- Реестр интерфейса: TCP без задержки подтверждений (мгновенные ACK, меньше лагов в играх и звонках) ---
        $ik = "HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces\$($a.InterfaceGuid)"
        $rc2 = 0
        foreach ($rp in @(@('TcpAckFrequency', 1), @('TCPNoDelay', 1), @('TcpDelAckTicks', 0))) {
            if (RegSet $ik $rp[0] $rp[1]) { $rc2++ }
            $ipv = Get-ItemProperty -Path $ik -Name $rp[0]
            if ("$($ipv.($rp[0]))" -ne "$($rp[1])") { Warn "'$nm': $($rp[0]) не записался" }
        }
        if ($rc2 -gt 0) { Opt "'$nm': TCP-подтверждения без задержки (TcpAckFrequency=1, TCPNoDelay=1, TcpDelAckTicks=0), записано и проверено"; $global:needReboot = $true }
        else { Pass "'$nm': TCP-подтверждения без задержки уже настроены" }
        # --- Состояние линка ---
        $fin = Get-NetAdapter -Name $nm | Select-Object -First 1
        $sdp = Get-NetAdapterAdvancedProperty -Name $nm -RegistryKeyword '*SpeedDuplex'
        $cap = (@($sdp.ValidDisplayValues) -join ' ') -match '1\.0 Gbps|1 Gbps|2\.5 Gbps|5 Gbps|10 Gbps|1000'
        if ($fin.Speed -gt 0 -and $fin.Speed -le 100000000 -and $cap) { Advice "'$nm': линк только $($fin.LinkSpeed), а карта умеет гигабит" 'Проверь кабель (нужен Cat5e и выше, все 4 пары), разъёмы и порт роутера: это самая частая причина потолка в 100 Мбит/с.' }
        else { Ok ("'{0}': итоговый линк {1}, {2}" -f $nm, $fin.LinkSpeed, $(if ($fin.FullDuplex) { 'полный дуплекс' } else { 'ПОЛУДУПЛЕКС' })) }
    }
}
# ---------------------------------------------------------------- 18. WI-FI: МАКСИМАЛЬНАЯ ОПТИМИЗАЦИЯ
Step 'Wi-Fi: оптимизация (канал, драйвер, питание, приоритет WMM)'
$wifiBefore = $null; $wifiAfter = $null; $wpf = $null
$wa = @($ads | Where-Object { $_.PhysicalMediaType -match '802\.11|Native' }) | Select-Object -First 1
$w = $null
if ($wa) { $w = WifiNow }
if (-not $wa) {
    Info 'Интернет идёт по кабелю: Wi-Fi-оптимизацию пропускаю.'
}
elseif (-not $w) {
    Info 'Wi-Fi-адаптер активен, но служба WLAN не отдала данные подключения: шаг пропускаю.'
}
else {
    $wifiBefore = $w
    $wnm = $wa.Name; $wpf = $w.Profile
    Info ('Сеть «{0}»  |  {1}  |  {2} ГГц, канал {3}' -f $w.Ssid, $w.Radio, $w.Band, $w.Channel)
    if ($prof.Mobile) { Info ('Сигнал {0}%  |  защита: {1}, {2}' -f $w.Signal, $w.Auth, $w.Cipher) }
    else { Info ('Сигнал {0}%  |  линк: приём {1} / передача {2} Мбит/с  |  защита: {3}, {4}' -f $w.Signal, $w.Rx, $w.Tx, $w.Auth, $w.Cipher) }
    if ($global:hotspot) {
        Info 'Интернет раздаёт телефон: скорость определяет сотовая сеть, а не Wi-Fi. Линк не сравниваю, настройки роутера (канал, ширина, шифрование) пропускаю.'
        Info 'Совет: подключи телефон USB-кабелем (режим модема): без потерь и скачков пинга Wi-Fi, и телефон заряжается.'
    }

    # --- 1. Сигнал: важнее любых настроек Windows ---
    if ($w.Signal -lt 70 -and $global:hotspot) {
        Advice ('Слабый сигнал от телефона ({0}%)' -f $w.Signal) 'Положи телефон ближе к ПК (1–2 м, без преград) и туда, где лучше ловит 4G; надёжнее всего USB-кабель (режим модема).'
    }
    elseif ($w.Signal -lt 50) {
        Advice ('Слабый сигнал Wi-Fi ({0}%): главная причина обрывов и низкой скорости' -f $w.Signal) 'Подойди ближе к роутеру или убери преграды (стены, зеркала, аквариумы, микроволновка). USB-адаптер вынеси на удлинителе. Поможет репитер/mesh или кабель.'
    }
    elseif ($w.Signal -lt 70) {
        Warn ('Сигнал средний ({0}%): скорость и пинг могут «плавать», комфортно от 70%.' -f $w.Signal)
    }
    else { Pass ('Уровень сигнала Wi-Fi: {0}%' -f $w.Signal) }

    # --- 1б. Радиоканал до роутера: пинг роутера показывает чистое качество Wi-Fi, без провайдера ---
    if ($gw -and $before -and $before.ContainsKey($gw) -and (-not $prof.Mobile)) {
        $gwB = $before[$gw]
        if ($gwB.Avg -ge 0) {
            if ($gwB.Avg -gt 15 -or $gwB.Jitter -gt 8) {
                Advice ('Wi-Fi до роутера: задержка {0} мс, джиттер {1} мс (норма: до 5 мс и до 3 мс)' -f $gwB.Avg, $gwB.Jitter) 'Это радиоканал, а не провайдер: помехи от соседних сетей и микроволновки, слабый сигнал, 2.4 ГГц вместо 5 ГГц или большое расстояние до роутера. Для игр и голоса надёжнее кабель или 5 ГГц рядом с роутером.'
            }
            else { Pass ('Радиоканал до роутера чистый: задержка {0} мс, джиттер {1} мс' -f $gwB.Avg, $gwB.Jitter) }
        }
    }

    # --- 2. Безопасность и режим: устаревшее шифрование и режимы режут скорость ---
    if (-not $global:hotspot) {
    if (($w.Auth -match 'Open|Открыт') -and ($w.Auth -notmatch 'Enhanced')) {
        Advice 'Сеть Wi-Fi без пароля (Open)' 'Любой сосед может подключиться и забирать скорость. Включи WPA2/WPA3 в настройках роутера.'
    }
    elseif ($w.Cipher -match 'TKIP|WEP') {
        Advice ('Сеть использует устаревшее шифрование ({0}): оно ограничивает скорость (часто до 54 Мбит/с)' -f $w.Cipher) 'В роутере выбери WPA2-AES (CCMP) или WPA2/WPA3 и заново подключи устройства.'
    }
    else { Pass ('Шифрование Wi-Fi современное ({0})' -f $w.Cipher) }
    if ($w.Radio -match '802\.11(a|b|g)\s*$') {
        Advice ('Подключение идёт в устаревшем режиме {0}: скорость ограничена' -f $w.Radio) 'В роутере включи режимы 802.11n/ac/ax (смешанный Auto) и ширину канала 40 МГц (2.4 ГГц) или 80 МГц (5 ГГц).'
    }
    elseif ((-not $prof.Mobile) -and $w.Band -eq '5' -and $w.Signal -ge 75 -and $w.Rx -gt 0 -and $w.Rx -lt 150 -and (($speedBefore -le 0) -or ($speedBefore -ge ($w.Rx * 0.4)))) {   # совет только если линк реально ограничивает скорость
        Advice ('Линк только {0} Мбит/с при хорошем сигнале на 5 ГГц' -f $w.Rx) 'В роутере для 5 ГГц поставь ширину канала 80 МГц и режим 802.11ac/ax (WPA2/WPA3-AES): сейчас, вероятно, включено 20 МГц.'
    }
    }

    # --- 3. Эфир вокруг: диапазон, соседние сети, загруженность канала ---
    $nets = @()
    if (-not $global:hotspot) { $nets = @(WifiScan) }
    $sib = @($nets | Where-Object { $_.Ssid -eq $w.Ssid })
    $sibBands = @($sib | ForEach-Object { $_.Band } | Select-Object -Unique)
    $b5 = $sib | Where-Object { $_.Band -eq '5' -or $_.Band -eq '6' } | Sort-Object Signal -Descending | Select-Object -First 1
    $preferNeeded = ($w.Band -eq '2.4') -and $b5 -and ($b5.Signal -ge 35)
    if ($global:hotspot) {
        if ($w.Band -eq '2.4') { Advice 'Телефон раздаёт Wi-Fi на 2.4 ГГц: диапазон забит помехами' 'В настройках точки доступа телефона выбери 5 ГГц (если поддерживает) или подключи по USB (режим модема).' }
        else { Pass 'Раздача идёт в диапазоне 5 ГГц' }
    }
    elseif ($nets.Count -eq 0) {
        Info 'Список окружающих сетей получить не удалось: анализ каналов пропускаю.'
    }
    else {
        Info ('Вокруг видно точек доступа: {0}; твоя сеть вещает {1} (диапазоны: {2})' -f $nets.Count, $sib.Count, ($sibBands -join ' / '))
        if ($w.Band -eq '2.4' -or $w.Band -eq '5') {
            $cands = @(36, 40, 44, 48, 149, 153, 157, 161)
            if ($w.Band -eq '2.4') { $cands = @(1, 6, 11) }
            $curScore = WifiChanScore $nets $w.Band $w.Channel $w.Ssid
            $bestC = $w.Channel; $bestS = $curScore
            foreach ($c in $cands) {
                $sc = WifiChanScore $nets $w.Band $c $w.Ssid
                if ($sc -lt $bestS) { $bestS = $sc; $bestC = $c }
            }
            Info ('Загруженность канала {0}: индекс {1} (0 - пусто, выше 80 - тесно); свободнее всего канал {2} (индекс {3})' -f $w.Channel, $curScore, $bestC, $bestS)
            if ($curScore -gt 80 -and $bestC -ne $w.Channel -and $curScore -gt ($bestS * 1.5 + 30)) {
                Advice ('Канал {0} перегружен соседними сетями (индекс {1}), свободнее канал {2} (индекс {3})' -f $w.Channel, $curScore, $bestC, $bestS) ('В настройках роутера (обычно 192.168.0.1 или 192.168.1.1, раздел Wi-Fi) выбери канал {0}. Ширина канала: 2.4 ГГц - 20 МГц, 5 ГГц - 80 МГц (при плотных соседях 40 МГц).' -f $bestC)
            }
            elseif ($w.Band -eq '2.4' -and (@(1, 6, 11) -notcontains $w.Channel)) {
                Advice ('Роутер работает на канале {0} в диапазоне 2.4 ГГц: он перекрывает соседние каналы и мешает всем вокруг' -f $w.Channel) ('Поставь в роутере канал 1, 6 или 11 (сейчас лучший по загруженности - {0}).' -f $bestC)
            }
            else { Pass 'Канал не перегружен соседними сетями' }
        }
        if ($w.Band -eq '2.4') {
            if ($preferNeeded) {
                Info ('Твоя сеть доступна и на 5 ГГц (сигнал {0}%): попробую настроить драйвер на предпочтение 5 ГГц.' -f $b5.Signal)
            }
            else {
                Advice 'ПК подключён по 2.4 ГГц: диапазон забит соседями, Bluetooth и микроволновкой, скорость ниже' 'Если роутер двухдиапазонный и стоит рядом, включи в нём 5 ГГц и подключись к этой сети. 2.4 ГГц оставь для дальних комнат.'
            }
        }
    }

    # --- 4. Профиль Wi-Fi: автоподключение, чтобы после сна и обрыва интернет возвращался сам ---
    if ($wpf) {
        AutoFix ("Автоподключение к Wi-Fi '{0}'" -f $wpf) ("Профиль Wi-Fi '{0}' не подключается автоматически: после сна или обрыва интернет сам не вернётся" -f $wpf) {
            $pp = netsh wlan show profile name="$wpf" | Out-String
            $mm = [regex]::Match($pp, '(?m)^\s*(Connection mode|Режим подключения)\s*:\s*(.+)$')
            $mm.Success -and ($mm.Groups[2].Value -notmatch 'automatically|автоматически')
        } {
            netsh wlan set profileparameter name="$wpf" connectionmode=auto | Out-Null
        } ("Автоподключение к '{0}' включено" -f $wpf)
    }

    # --- 5. USB Wi-Fi-адаптер: выборочная приостановка USB отключает его «для экономии» и рвёт связь ---
    if ("$($wa.PnPDeviceID)" -match '^USB\\') {
        $usbS = '2a737441-1930-4402-8d77-b2bebba308a3'; $usbU = '48e6b7a6-50f5-4782-a5d4-53bb8f07e226'
        $pq = powercfg /query SCHEME_CURRENT $usbS $usbU | Out-String
        $hx2 = @([regex]::Matches($pq, '0x[0-9a-fA-F]{8}') | ForEach-Object { [Convert]::ToInt32($_.Value.Substring(2), 16) })
        if ($hx2.Count -ge 2) {
            $ac2 = $hx2[$hx2.Count - 2]; $dc2 = $hx2[$hx2.Count - 1]
            if ($ac2 -ne 0 -or $dc2 -ne 0) {
                J @{ T = 'pcfg2'; Sub = $usbS; Stg = $usbU; AC = $ac2; DC = $dc2 }
                powercfg /setacvalueindex SCHEME_CURRENT $usbS $usbU 0 | Out-Null
                powercfg /setdcvalueindex SCHEME_CURRENT $usbS $usbU 0 | Out-Null
                powercfg /setactive SCHEME_CURRENT | Out-Null
                Opt 'USB-адаптер Wi-Fi: отключена выборочная приостановка USB (частая причина внезапных отключений Wi-Fi)'
            }
            else { Pass 'Выборочная приостановка USB уже отключена' }
        }
    }

    # --- 6. Драйвер адаптера: параметры меньшей задержки и большей скорости, с замером и автооткатом ---
    $singleAp = ($sib.Count -le 1)
    $wrules = @(
        @{ Rx = 'ThroughputBooster|Throughput\s*Boost|Throughput\s*Enhanc'; Val = '^(Enabled|On|Включ)'; D = 'ускоритель пропускной способности (Throughput Booster) включён'; Use = $true },
        @{ Rx = 'U-?APSD'; Val = '^(Disabled|Off|Отключ)'; D = 'U-APSD выключен (меньше задержка в играх и звонках)'; Use = $true },
        @{ Rx = 'PacketCoalescing|Packet\s*Coalescing'; Val = '^(Disabled|Off|Отключ)'; D = 'Packet Coalescing выключен (пакеты не копятся в ожидании)'; Use = $true },
        @{ Rx = 'MIMOPowerSave|MIMO\s*Power'; Val = '^(No SMPS|Disabled|Off|Отключ)'; D = 'MIMO Power Save выключен (все антенны всегда активны)'; Use = $true },
        @{ Rx = 'TransmitPower|Transmit\s*Power|TxPower'; Val = 'Highest|Maximum|Максим'; D = 'мощность передачи - максимум'; Use = $true },
        @{ Rx = 'Roam.*(Aggress|Sensitiv)'; Val = 'Lowest|Минимал'; D = 'агрессивность роуминга - минимум (точка одна, переходить некуда: нет лишних сканирований и провалов)'; Use = $singleAp },
        @{ Rx = '^\*?WMM\s+(WMM|Wi-?Fi\s*Multimedia)$'; Val = '^(Enabled|On|Включ)'; D = 'WMM включён (без него 802.11n/ac режут скорость до 54 Мбит/с и ломают приоритеты трафика)'; Use = $true },
        @{ Rx = 'Channel\s*Width.*5|ChannelWidth.*5'; Val = '^(Auto|Авто)'; D = 'ширина канала 5 ГГц - Авто (не зажата до 20 МГц: полная скорость линка)'; Use = [bool](($w.Band -eq '5') -or ($w.Band -eq '6')) },
        @{ Rx = 'WoWLAN.*Disconn|Sleep.*WoWLAN'; Val = '^(Disabled|Off|Отключ)'; D = 'сон при потере сети (WoWLAN) выключен: адаптер не засыпает при коротком обрыве'; Use = $true },
        @{ Rx = 'PreferredBand|Preferred\s*Band'; Val = '5\s*G|Prefer.*5|5\s*ГГц'; D = 'предпочтительный диапазон - 5 ГГц'; Use = [bool]$preferNeeded }
    )
    $wProps = @(Get-NetAdapterAdvancedProperty -Name $wnm)
    $wPlan = @()
    foreach ($ru in $wrules) {
        if (-not $ru.Use) { continue }
        $rx = $ru.Rx
        $p = $wProps | Where-Object { "$($_.RegistryKeyword) $($_.DisplayName)" -match $rx } | Select-Object -First 1
        if (-not $p) { continue }
        $pk = AdvPick $p $ru.Val
        if (-not $pk) { continue }
        $curV = "$(@($p.RegistryValue)[0])"
        if ($curV -eq $pk[1]) { continue }
        $wPlan += [pscustomobject]@{ K = "$($p.RegistryKeyword)"; Old = $curV; New = $pk[1]; D = $ru.D }
    }
    $prefApplied = $false
    if ($wPlan.Count -eq 0) {
        Pass 'Параметры драйвера Wi-Fi уже оптимальны (или драйвер не позволяет их менять)'
    }
    else {
        Info ('Драйвер Wi-Fi: настроек для оптимизации - {0}. Применяю с контрольным тестом и автооткатом:' -f $wPlan.Count)
        foreach ($x in $wPlan) { Info ('   • {0}' -f $x.D) }
        $wB = WifiSample $gw 2 10
        $wSp0 = -1
        if ($speedBefore -gt 0 -and -not $bgHeavy -and -not $prof.Mobile) { $wSp0 = SpeedTest 5 }
        foreach ($x in $wPlan) {
            J @{ T = 'adv'; Name = $wnm; K = $x.K; V = $x.Old }
            Set-NetAdapterAdvancedProperty -Name $wnm -RegistryKeyword $x.K -RegistryValue $x.New
        }
        Restart-NetAdapter -Name $wnm -Confirm:$false
        $linkOk = WaitLink $wnm $wpf 60
        if (-not $linkOk) { $linkOk = WaitLink $wnm $wpf 30 }
        $wA = $null; $wSp1 = -1
        if ($linkOk) {
            $wA = WifiSample $gw 2 10
            if ($wSp0 -gt 0) { $wSp1 = SpeedTest 5 }
        }
        $good = $linkOk -and $wA -and (WifiKeep $wA $wB) -and -not ($wSp0 -gt 0 -and $wSp1 -gt 0 -and $wSp1 -lt ($wSp0 * $(if ($vpn.Full) { 0.5 } else { 0.8 })))
        if ((-not $good) -and $linkOk) {
            Info 'Первый замер хуже исходного: жду стабилизации и перепроверяю (короткий сбой связи не повод откатывать настройки)...'
            [void](WaitNet 30); Spin 'Жду стабилизации связи...' 5
            $wA = WifiSample $gw 2 10
            if ($wSp0 -gt 0) { $wSp1 = SpeedBest 5 ($wSp0 * 0.8) }
            $good = [bool]($wA -and (WifiKeep $wA $wB) -and -not ($wSp0 -gt 0 -and $wSp1 -gt 0 -and $wSp1 -lt ($wSp0 * $(if ($vpn.Full) { 0.5 } else { 0.8 }))))
        }
        if ($good) {
            Opt ('Драйвер Wi-Fi настроен ({0} парам.): потери {1}% → {2}%, джиттер {3} → {4} мс, задержка {5} → {6} мс' -f $wPlan.Count, $wB.Loss, $wA.Loss, $wB.Jitter, $wA.Jitter, $wB.Avg, $wA.Avg)
            if ($wB.GwLoss -ge 0 -and $wA.GwLoss -ge 0) { Info ('До роутера (радиоканал): потери {0}% → {1}%, джиттер {2} → {3} мс, ответ {4} → {5} мс' -f $wB.GwLoss, $wA.GwLoss, $wB.GwJitter, $wA.GwJitter, $wB.GwAvg, $wA.GwAvg) }
            if ($wSp0 -gt 0 -and $wSp1 -gt 0) { Info ('Скорость: {0} → {1} Мбит/с' -f $wSp0, $wSp1) }
            if (@($wPlan | Where-Object { $_.K -match 'Band' }).Count -gt 0) { $prefApplied = $true }
        }
        else {
            foreach ($x in $wPlan) { Set-NetAdapterAdvancedProperty -Name $wnm -RegistryKeyword $x.K -RegistryValue $x.Old }
            Restart-NetAdapter -Name $wnm -Confirm:$false
            [void](WaitLink $wnm $wpf 45)
            Info 'Настройки драйвера не улучшили связь (или ухудшили её): возвращены как были.'
        }
    }
    # --- 7. Приоритет WMM: метка DSCP для голоса Discord и пакетов Roblox (Windows переводит её в приоритет Wi-Fi) ---
    if ((-not $global:hotspot) -and (-not $prof.Mobile) -and (-not $inDomain)) {
        $qosNew = 0
        foreach ($qp in @(@('YKYC-Discord', 'Discord.exe', 46), @('YKYC-Roblox', 'RobloxPlayerBeta.exe', 34))) {
            if (-not (Get-NetQosPolicy -Name $qp[0])) {
                New-NetQosPolicy -Name $qp[0] -AppPathNameMatchCondition $qp[1] -DSCPAction $qp[2] -NetworkProfile All | Out-Null
                if (Get-NetQosPolicy -Name $qp[0]) { J @{ T = 'qos'; N = $qp[0] }; $qosNew++ }
            }
        }
        if ($qosNew -gt 0) {
            [void](RegSet 'HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\QoS' 'Do not use NLA' '1' 'String')
            Opt ('Wi-Fi QoS: голос Discord и пакеты Roblox помечены повышенным приоритетом WMM (правил: {0}). Меньше джиттер, когда в сети кто-то качает или смотрит видео. Работает, если WMM включён в роутере (почти везде так)' -f $qosNew)
            $global:needReboot = $true
        }
        else { Pass 'Приоритет WMM для Discord и Roblox уже настроен' }
    }
    if ($preferNeeded -and -not $prefApplied) {
        Advice ('ПК держится на 2.4 ГГц, хотя твоя сеть доступна и на 5 ГГц (сигнал {0}%)' -f $b5.Signal) 'Если у диапазонов одно имя сети, дай им разные имена в роутере (например, MyWiFi и MyWiFi_5G) и подключись к 5 ГГц вручную: он быстрее и стабильнее.'
    }
}
# ---------------------------------------------------------------- 19. СКРЫТЫЕ НАСТРОЙКИ
Step 'Скрытые настройки ПК: питание, драйверы, реестр, планировщик, USB, службы'
function PwrOff($sub, $stg, $label) {
    $q = powercfg /query SCHEME_CURRENT $sub $stg | Out-String
    $hx = @([regex]::Matches($q, '0x[0-9a-fA-F]{8}') | ForEach-Object { [Convert]::ToInt32($_.Value.Substring(2), 16) })
    if ($hx.Count -lt 2) { return }
    $ac = $hx[$hx.Count - 2]; $dc = $hx[$hx.Count - 1]
    if ($isLaptop) { if ($ac -eq 0) { Pass "${label}: от сети уже отключено"; return } }
    elseif ($ac -eq 0 -and $dc -eq 0) { Pass "${label}: уже отключено"; return }
    J @{ T = 'pcfg2'; Sub = $sub; Stg = $stg; AC = $ac; DC = $dc }
    powercfg /setacvalueindex SCHEME_CURRENT $sub $stg 0 | Out-Null
    if (-not $isLaptop) { powercfg /setdcvalueindex SCHEME_CURRENT $sub $stg 0 | Out-Null }   # на ноутбуке батарею не трогаем
    powercfg /setactive SCHEME_CURRENT | Out-Null
    Opt $label
}
# --- 1. Скрытые параметры питания Windows (в схеме питания их не показывают) ---
PwrOff '501a4d13-42af-4429-9fd1-a8218c268e20' 'ee12f906-d277-404b-b6da-e5fa1a576df5' 'PCIe: управление питанием линии (ASPM) отключено: сетевая карта не «засыпает» между пакетами'
PwrOff '2a737441-1930-4402-8d77-b2bebba308a3' '48e6b7a6-50f5-4782-a5d4-53bb8f07e226' 'USB: выборочная приостановка отключена для всех портов'

# --- 2. Скрытые свойства драйверов адаптеров (энергосбережение; модерация прерываний - в игровом режиме ниже) ---
$hRx = 'GreenEthernet|\*EEE|AdvancedEEE|PowerSaving|ULPMode|SelectiveSuspend|ReduceSpeedOnPowerDown|EnablePME|AutoPowerSave|NicAutoPowerSaver|SipsEnabled|WakeOnLink|DeviceSleepOnDisconnect|EnableDynamicPowerGating|EnableConnectedPowerGating|EnableSavePowerNow|PowerDownPll'
$hPlan = @()
foreach ($a in $ads) {
    $nm = $a.Name
    foreach ($p in @(Get-NetAdapterAdvancedProperty -Name $nm -AllProperties | Where-Object { "$($_.RegistryKeyword)" -match $hRx })) {
        $pk = AdvPick $p '^(Disabled|Off|Отключ|Выкл)'
        if (-not $pk) { continue }
        $curV = "$(@($p.RegistryValue)[0])"
        if ($curV -eq $pk[1]) { continue }
        $hPlan += [pscustomobject]@{ N = $nm; K = "$($p.RegistryKeyword)"; Old = $curV; New = $pk[1] }
    }
}
if ($hPlan.Count -eq 0) { Pass 'Скрытые параметры драйверов адаптеров уже оптимальны' }
else {
    Info ('Скрытых параметров драйверов для настройки: {0}. Применяю с замером и автооткатом.' -f $hPlan.Count)
    $hB = StabTest 12 $gw
    foreach ($x in $hPlan) {
        J @{ T = 'adv'; Name = $x.N; K = $x.K; V = $x.Old }
        Set-NetAdapterAdvancedProperty -Name $x.N -RegistryKeyword $x.K -RegistryValue $x.New
    }
    foreach ($n in @($hPlan | ForEach-Object { $_.N } | Select-Object -Unique)) { Restart-NetAdapter -Name $n -Confirm:$false }
$hLink = WaitLink $ads[0].Name $wpf 60
if (-not $hLink) { $hLink = WaitLink $ads[0].Name $wpf 30 }
$hA = $null
if ($hLink) { $hA = StabTest 12 $gw }
$hKeep = [bool]($hLink -and $hA -and (StabKeep $hA $hB))
if ((-not $hKeep) -and $hLink) {
    # перепроверка: решение принимается по второму замеру и по среднему двух, а не по одному шумному
    [void](WaitNet 30); Spin 'Жду стабилизации связи...' 5
    $hA2 = StabTest 15 $gw
    $hKeep = [bool]($hA2 -and ((StabKeep $hA2 $hB) -or (StabKeep (StabAvg @($hA, $hA2)) $hB)))
    if ($hKeep) { $hA = $hA2 }
}
if ($hKeep) {
        Opt ('Скрытые параметры драйверов настроены ({0}): потери {1}% → {2}%, джиттер {3} → {4} мс' -f $hPlan.Count, $hB.Loss, $hA.Loss, $hB.Jitter, $hA.Jitter)
    }
    else {
        foreach ($x in $hPlan) { Set-NetAdapterAdvancedProperty -Name $x.N -RegistryKeyword $x.K -RegistryValue $x.Old }
        foreach ($n in @($hPlan | ForEach-Object { $_.N } | Select-Object -Unique)) { Restart-NetAdapter -Name $n -Confirm:$false }
        [void](WaitLink $ads[0].Name $wpf 45)
        Info 'Скрытые параметры драйверов не помогли: возвращены как были.'
    }
}

# --- 2б. Игровой режим сетевой карты: модерация прерываний и группировка пакетов (по выбору) ---
# Сетевая карта копит пакеты и будит процессор пачками: нагрузка ниже, но каждый пакет ждёт лишние 0,1–1 мс, и пинг «рвётся».
# Без модерации задержка ниже и ровнее, процессор работает чуть больше. Решает пользователь, ответ запоминается.
$gmFile = Join-Path $work 'gamemode.txt'
$gmAns = "$(Get-Content $gmFile -Raw)".Trim()
if ($env:YKYC_GAMEMODE) { $gmAns = "$env:YKYC_GAMEMODE".Trim() }
if ($gmAns -notin 'on', 'off') {
    Write-Host ''
    Write-Host '   Игровой режим сетевой карты: ниже и ровнее пинг в играх и голосе Discord.' -ForegroundColor Green
    Write-Host '   Цена: процессор нагружается чуть сильнее, ноутбук от батареи садится немного быстрее.' -ForegroundColor DarkGreen
    $gmIn = "$(Read-Host '   Включить? 1 = да, 2 = нет, Enter = спросить в следующий раз')".Trim()
    if ($gmIn -eq '1') { $gmAns = 'on' } elseif ($gmIn -eq '2') { $gmAns = 'off' }
    if ($gmAns -in 'on', 'off') { Set-Content -Path $gmFile -Value $gmAns -Encoding ASCII }
}
$global:gameMode = $null
if ($gmAns -eq 'on') {
    # модерация прерываний (стандартная и Intel ITR), частота прерываний, группировка пакетов (Packet Coalescing)
    $gmRx = '^\*?(InterruptModeration|InterruptModerationRate|ITR|PacketCoalescing)$'
    $gmPlan = @()
    foreach ($a in $ads) {
        foreach ($p in @(Get-NetAdapterAdvancedProperty -Name $a.Name -AllProperties | Where-Object { "$($_.RegistryKeyword)" -match $gmRx })) {
            $pk = AdvPick $p '^(Disabled|Off|Отключ|Выкл)'
            if (-not $pk) { continue }
            $curV = "$(@($p.RegistryValue)[0])"
            if ($curV -eq $pk[1]) { continue }
            $gmPlan += [pscustomobject]@{ N = $a.Name; K = "$($p.RegistryKeyword)"; D = "$($p.DisplayName)"; Old = $curV; New = $pk[1] }
        }
    }
    if ($gmPlan.Count -eq 0) {
        Pass 'Игровой режим сетевой карты: модерация прерываний уже выключена (или драйвер её не поддерживает)'
        $global:gameMode = 'включён'
    }
    else {
        Info ('Игровой режим: выключаю {0}. Замеряю пинг и UDP до и после.' -f (($gmPlan | ForEach-Object { $_.D } | Select-Object -Unique) -join ', '))
        $gB = StabTest 15 $gw
        $gU = UdpStun 'stun.l.google.com' 19302 30
        foreach ($x in $gmPlan) {
            J @{ T = 'adv'; Name = $x.N; K = $x.K; V = $x.Old }
            Set-NetAdapterAdvancedProperty -Name $x.N -RegistryKeyword $x.K -RegistryValue $x.New
        }
        foreach ($n in @($gmPlan | ForEach-Object { $_.N } | Select-Object -Unique)) { Restart-NetAdapter -Name $n -Confirm:$false }
        $gLink = WaitLink $ads[0].Name $wpf 60
        if (-not $gLink) { $gLink = WaitLink $ads[0].Name $wpf 30 }
        $gA = $null; $gU2 = $null
        if ($gLink) { Spin 'Жду стабилизации связи...' 3; $gA = StabTest 15 $gw; $gU2 = UdpStun 'stun.l.google.com' 19302 30 }
        # оставляю, если связь не стала хуже ни по TCP/ICMP, ни по потерям UDP
        $gOk = { param($s, $u) [bool]($s -and $u -and (StabKeep $s $gB) -and ($u.Loss -le ($gU.Loss + 3))) }
        $gKeep = & $gOk $gA $gU2
        if ((-not $gKeep) -and $gLink) {
            [void](WaitNet 30); Spin 'Жду стабилизации связи...' 5
            $gA2 = StabTest 15 $gw
            $gU3 = UdpStun 'stun.l.google.com' 19302 30
            if (& $gOk $gA2 $gU3) { $gKeep = $true; $gA = $gA2; $gU2 = $gU3 }
        }
        if ($gKeep) {
            Opt ('Игровой режим сетевой карты включён: пинг {0} → {1} мс, джиттер {2} → {3} мс, джиттер UDP {4} → {5} мс' -f $gB.Avg, $gA.Avg, $gB.Jitter, $gA.Jitter, $gU.Jitter, $gU2.Jitter)
            $global:gameMode = 'включён'
        }
        else {
            foreach ($x in $gmPlan) { Set-NetAdapterAdvancedProperty -Name $x.N -RegistryKeyword $x.K -RegistryValue $x.Old }
            foreach ($n in @($gmPlan | ForEach-Object { $_.N } | Select-Object -Unique)) { Restart-NetAdapter -Name $n -Confirm:$false }
            [void](WaitLink $ads[0].Name $wpf 45)
            Info 'Игровой режим на этом адаптере сделал связь хуже: возвращено как было.'
            $global:gameMode = 'не подошёл адаптеру (откат)'
        }
    }
}
elseif ($gmAns -eq 'off') {
    Info "Игровой режим сетевой карты выключен по твоему выбору. Чтобы выбрать заново, удали файл $gmFile"
    $global:gameMode = 'выключен'
}

# --- 3. Скрытые параметры реестра TCP/IP и планировщика ---
$tcpp2 = 'HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters'
if (RegSet $tcpp2 'TcpTimedWaitDelay' 30) { Opt 'TCP: закрытые соединения освобождают порты за 30 с вместо 120 (меньше «залипаний» при частых подключениях)'; $global:needReboot = $true }
if ($global:crimea -and (RegSet $tcpp2 'KeepAliveTime' 300000)) { Opt 'Крым: обрыв «мёртвых» соединений после пропадания связи определяется за 5 минут вместо 2 часов (вступит в силу после перезагрузки)'; $global:needReboot = $true }
if (RegSet $mm 'SystemResponsiveness' 10) { Opt 'Планировщик: фоновым задачам отдаётся меньше процессорного времени, чем сетевым играм и звонкам' }

# --- 4. Лишние сетевые механизмы, дающие задержки и фоновый шум ---
# В домашней (частной) сети LLMNR и NetBIOS нужны для имён принтеров, NAS и общих папок: там их не отключаю
$netCats = @(Get-NetConnectionProfile | Where-Object { @($ads | ForEach-Object { $_.ifIndex }) -contains $_.InterfaceIndex } | ForEach-Object { "$($_.NetworkCategory)" })
$hasPrivate = ($netCats -contains 'Private')
if ((-not $inDomain) -and (-not $hasPrivate)) {
    if (RegSet 'HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\DNSClient' 'EnableMulticast' 0) { Opt 'LLMNR отключён: меньше широковещательных запросов имён и задержек при открытии сайтов' }
    foreach ($a in $ads) {
        $nk = "HKLM:\SYSTEM\CurrentControlSet\Services\NetBT\Parameters\Interfaces\Tcpip_$($a.InterfaceGuid)"
        if ((Test-Path $nk) -and (RegSet $nk 'NetbiosOptions' 2)) { Opt "'$($a.Name)': NetBIOS поверх TCP/IP отключён (лишний широковещательный трафик)" }
    }
}
elseif ($hasPrivate -and -not $inDomain) { Info 'Сеть помечена как частная: LLMNR и NetBIOS оставляю (имена устройств в локальной сети).' }
$tr = Get-NetTeredoConfiguration
if ($tr -and "$($tr.Type)" -ne 'Disabled') {
    J @{ T = 'teredo' }
    Set-NetTeredoConfiguration -Type Disabled
    Opt 'Teredo (скрытый IPv6-туннель) отключён: нет лишних адаптеров и пакетов'
}

# --- 5. Ещё скрытые параметры питания: USB 3 Link Power Management (засыпание USB-линка между передачами) ---
PwrOff '2a737441-1930-4402-8d77-b2bebba308a3' 'd4e98f31-5ffe-4ce1-be31-1b38b384c009' 'USB 3: управление питанием линка (LPM) отключено: USB-адаптеры и устройства не «засыпают» между передачами'

# --- 6. Задержка подтверждений TCP (TcpAckFrequency): ACK на каждый пакет, меньше задержка в играх и звонках ---
$nagleN = 0
if ($prof.Mobile) {
    Info 'Мобильное подключение: задержку ACK не трогаю (узкий исходящий канал, лишние ACK ухудшают загрузку).'
}
else {
    foreach ($a in $ads) {
        $ik2 = "HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces\$($a.InterfaceGuid)"
        if (RegSet $ik2 'TcpAckFrequency' 1) { $nagleN++; Opt "'$($a.Name)': отключена задержка ACK: подтверждения уходят сразу (меньше пинг в играх и звонках, вступит в силу после перезагрузки)"; $global:needReboot = $true }
    }
    if ($nagleN -eq 0) { Pass 'Задержка ACK уже отключена' }
}


# --- 8. Приоритет игр и звонков в планировщике мультимедиа (MMCSS, профиль Games) ---
$gpk = "$mm\Tasks\Games"
$gN = 0
if (RegSet $gpk 'GPU Priority' 8) { $gN++ }
if (RegSet $gpk 'Priority' 6) { $gN++ }
if (RegSet $gpk 'Scheduling Category' 'High' 'String') { $gN++ }
if (RegSet $gpk 'SFIO Priority' 'High' 'String') { $gN++ }
if ($gN -gt 0) { Opt 'Планировщик MMCSS: профиль Games получил высокий приоритет процессора и ввода-вывода (игры, стримы, звонки)' }
else { Pass 'Профиль Games в MMCSS уже оптимален' }

# --- 9. Фоновая запись игр (Xbox Game DVR) жрёт процессор и диск ---
$gdN = 0
if (RegSet 'HKCU:\System\GameConfigStore' 'GameDVR_Enabled' 0) { $gdN++ }
if (RegSet 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\GameDVR' 'AppCaptureEnabled' 0) { $gdN++ }
if ($gdN -gt 0) { Opt 'Фоновая запись игр Xbox Game DVR отключена (запись клипов через Win+Alt+R перестанет работать; вернуть можно откатом)' }
else { Pass 'Фоновая запись игр уже отключена' }

# --- 10. Управление питанием USB-устройств и хабов (галочка «разрешить отключение этого устройства») ---
if ($isLaptop) { Info 'Ноутбук: питание USB-устройств не трогаю (экономия заряда); USB-адаптер сети обработан отдельно.' }
else {
    $usbOff = 0
    foreach ($du in @(Get-CimInstance -Namespace root\wmi -ClassName MSPower_DeviceEnable | Where-Object { $_.Enable -and ("$($_.InstanceName)" -match '^USB\\') })) {
        J @{ T = 'pwr'; I = $du.InstanceName }
        $du.Enable = $false
        Set-CimInstance -InputObject $du
        $usbOff++
    }
    if ($usbOff -gt 0) { Opt "USB: запрещено отключать питание у $usbOff устройств и хабов «для экономии» (пропадания адаптеров, лаги мыши и гарнитуры)" }
    else { Pass 'Отключение питания USB-устройств уже запрещено' }
}
# ---------------------------------------------------------------- 20. СТАБИЛЬНОСТЬ: ТОНКАЯ НАСТРОЙКА
Step 'Стабильность: тонкая настройка и контрольный тест UDP'
$ref0 = '1.1.1.1'
$jT = 15; $sT = 85   # у мобильной сети джиттер 15-40 мс обычен: считать её «нестабильной» по домашним меркам нельзя
if ($prof.Mobile) { $jT = 40; $sT = 70 }
$unstable = ($before[$ref0].Loss -gt 1) -or ($before[$ref0].Jitter -gt $jT) -or ($stabBefore.Score -lt $sT)
if ($unstable) { Warn "Канал нестабилен (потери $($before[$ref0].Loss)%, джиттер $($before[$ref0].Jitter) мс, оценка $($stabBefore.Score)/100): включаю проверочные меры с автооткатом." }
else { Pass 'Канал стабилен: рискованные проверочные меры не нужны' }
# --- 2. Безопасные системные настройки (вступят в силу после перезагрузки) ---
$dcp = 'HKLM:\SYSTEM\CurrentControlSet\Services\Dnscache\Parameters'
if (RegSet $dcp 'MaxNegativeCacheTtl' 5) { Opt 'DNS: неудачные ответы больше не кэшируются на 15 минут (раньше один сбой DNS «залипал» и сайт не открывался до очистки кэша)'; $global:needReboot = $true }
ipconfig /flushdns | Out-Null

# --- 3. Буферы приёма на проводных адаптерах (только при потерях): меньше дропов при всплесках трафика ---
$bufChanged = 0
foreach ($a in $ads) {
    if (-not $unstable -or $a.PhysicalMediaType -match '802\.11|Native') { continue }
    $nm = $a.Name
    $p = Get-NetAdapterAdvancedProperty -Name $nm -RegistryKeyword '*ReceiveBuffers'
    if ($p) {
        $cur = 0; [void][int]::TryParse("$(@($p.RegistryValue)[0])", [ref]$cur)
        $max = 0; try { $max = [int]$p.NumericParameterMaxValue } catch {}
        if ($cur -gt 0 -and $cur -lt 512 -and $max -ge 512) {
            J @{ T = 'adv'; Name = $nm; K = '*ReceiveBuffers'; V = "$cur" }
            Set-NetAdapterAdvancedProperty -Name $nm -RegistryKeyword '*ReceiveBuffers' -RegistryValue 512
            $bufChanged++
            Opt "'$nm': буферы приёма увеличены $cur → 512"
        }
    }
}
if ($bufChanged -gt 0) { Spin 'Адаптер применяет настройку...' 6; [void](VpnWait 30) }

# --- 4. Проверочная мера: выгрузка сегментации (LSO) при нестабильном канале ---
if ($unstable) {
    foreach ($a in $ads) {
        $nm = $a.Name
        $on = @(('*LsoV2IPv4', '*LsoV2IPv6') | Where-Object { $pr = Get-NetAdapterAdvancedProperty -Name $nm -RegistryKeyword $_; $pr -and "$(@($pr.RegistryValue)[0])" -eq '1' })
        if ($on.Count -eq 0) { continue }
        $base = PingTest $ref0 20
        foreach ($k in $on) { J @{ T = 'adv'; Name = $nm; K = $k; V = '1' }; Set-NetAdapterAdvancedProperty -Name $nm -RegistryKeyword $k -RegistryValue 0 }
        Spin 'Адаптер применяет настройку...' 6; [void](VpnWait 30)
        $new = PingTest $ref0 20
        $sp2 = if ($speedBefore -gt 0 -and -not $bgHeavy -and -not $prof.Mobile) { SpeedTest 5 } else { -1 }
        $better = ($new.Loss -lt $base.Loss) -or (($new.Loss -le $base.Loss) -and ($new.Jitter -lt $base.Jitter * 0.8))
        $slow = ($sp2 -gt 0 -and $sp2 -lt $speedBefore * $spK)
        if (-not ($better -and -not $slow)) {
            # перепроверка: короткий обрыв связи при замере не должен выглядеть как «настройка не помогла»
            [void](WaitNet 30); Spin 'Жду стабилизации связи...' 5
            $new = PingTest $ref0 20
            $sp2 = if ($speedBefore -gt 0 -and -not $bgHeavy -and -not $prof.Mobile) { SpeedBest 5 ($speedBefore * $spK) } else { -1 }
            $better = ($new.Loss -lt $base.Loss) -or (($new.Loss -le $base.Loss) -and ($new.Jitter -lt $base.Jitter * 0.8))
            $slow = ($sp2 -gt 0 -and $sp2 -lt $speedBefore * $spK)
        }
        if ($better -and -not $slow) { Opt "'$nm': отключена выгрузка сегментации LSO - потери $($base.Loss)% → $($new.Loss)%, джиттер $($base.Jitter) → $($new.Jitter) мс" }
        else {
            foreach ($k in $on) { Set-NetAdapterAdvancedProperty -Name $nm -RegistryKeyword $k -RegistryValue 1 }
            Spin 'Адаптер применяет настройку...' 6; [void](VpnWait 30)
            Info "'$nm': отключение LSO не дало улучшения - возвращено как было."
        }
    }
}
# --- 5. UDP на уровне Windows: буфер приёма сокетов, быстрая отправка датаграмм, диапазон портов ---
# Настройки AFD (сокетный слой Windows) только повышаем, никогда не снижаем то, что уже выставлено выше.
$afd = 'HKLM:\SYSTEM\CurrentControlSet\Services\AFD\Parameters'
$afdN = 0
foreach ($af in @(@('DefaultReceiveWindow', 65536), @('FastSendDatagramThreshold', 1500))) {
    $afCur = (Get-ItemProperty -Path $afd -Name $af[0]).($af[0])
    if (($null -ne $afCur) -and ([int64]$afCur -ge $af[1])) { continue }
    if (RegSet $afd $af[0] $af[1]) { $afdN++ }
}
if ($afdN -gt 0) {
    Opt 'UDP в Windows: буфер приёма сокетов 64 КБ и быстрая отправка датаграмм до 1500 байт: меньше потерь при всплесках видео и голоса (эффект небольшой, вступит после перезагрузки)'
    $global:needReboot = $true
}
else { Pass 'Параметры UDP-сокетов Windows уже не ниже рекомендуемых' }
# Узкий диапазон динамических UDP-портов (след «оптимизаторов» и некоторых программ) - Discord и Roblox открывают много UDP-сокетов
$dpN = 0
foreach ($dpr in 'ipv4', 'ipv6') {
    $dpo = netsh int $dpr show dynamicport udp | Out-String
    $dpn = @([regex]::Matches($dpo, '\d+') | ForEach-Object { [int64]$_.Value })
    if ($dpn.Count -ge 2) {
        $dpSt = [int]$dpn[$dpn.Count - 2]; $dpCt = [int]$dpn[$dpn.Count - 1]
        if ($dpCt -gt 0 -and $dpCt -lt 16384) {
            J @{ T = 'dynport'; Pr = $dpr; St = $dpSt; Ct = $dpCt }
            netsh int $dpr set dynamicport udp start=49152 num=16384 | Out-Null
            $dpN++
            Opt ("UDP ({0}): диапазон динамических портов был урезан ({1} портов с {2}): возвращён стандартный 49152–65535" -f $dpr, $dpCt, $dpSt)
        }
    }
}
if ($dpN -eq 0) { Pass 'Диапазон динамических UDP-портов стандартный' }

# --- Реальное качество UDP-канала: так идут голосовые и видеозвонки, онлайн-игры и QUIC в браузере ---
$udp = $null
foreach ($sv in @(@('stun.l.google.com', 19302), @('stun.cloudflare.com', 3478))) {
    Busy "Проверяю UDP до $($sv[0]) (20 пакетов)..."
    $r = UdpStun $sv[0] $sv[1] 20
    BusyEnd
    if ($r.Loss -lt 100) { $udp = $r; break }
}
if (-not $udp) {
    Advice 'UDP до внешних STUN-серверов не проходит: звонки, видеосвязь и онлайн-игры будут рваться' 'Проверь, что UDP не заблокирован в брандмауэре/антивирусе и на роутере (отключи SIP ALG и фильтры UDP). Если не поможет, UDP режет провайдер.'
}
else {
    if ($udp.Loss -gt 2 -or $udp.Jitter -gt $(if ($prof.Mobile) { 40 } else { 20 })) {
        # одиночный замер UDP шумит: перепроверяем, прежде чем трогать настройки адаптера
        Start-Sleep -Seconds 2
        $u2 = UdpStun $udp.Srv $(if ($udp.Srv -match 'google') { 19302 } else { 3478 }) 20
        if (($u2.Loss -lt $udp.Loss) -or (($u2.Loss -eq $udp.Loss) -and ($u2.Jitter -lt $udp.Jitter))) { $udp = $u2 }
    }
    Info ("UDP: потери {0}%, ответ {1} мс, джиттер {2} мс (сервер {3})" -f $udp.Loss, $udp.Avg, $udp.Jitter, $udp.Srv)
    if ($udp.Loss -gt 2 -or $udp.Jitter -gt $(if ($prof.Mobile) { 40 } else { 20 })) {
        Problem "UDP-канал нестабилен (потери $($udp.Loss)%, джиттер $($udp.Jitter) мс): звонки, игры и видео будут лагать"
        foreach ($a in $ads) {
            $nm = $a.Name
            $on = @(('*UsoIPv4', '*UsoIPv6', '*UDPChecksumOffloadIPv4', '*UDPChecksumOffloadIPv6') | Where-Object { $pr = Get-NetAdapterAdvancedProperty -Name $nm -RegistryKeyword $_; $pr -and "$(@($pr.RegistryValue)[0])" -eq '1' })
            if ($on.Count -eq 0) { continue }
            foreach ($k in $on) { J @{ T = 'adv'; Name = $nm; K = $k; V = '1' }; Set-NetAdapterAdvancedProperty -Name $nm -RegistryKeyword $k -RegistryValue 0 }
            Spin 'Адаптер применяет настройку...' 6; [void](VpnWait 30)
            $n2 = UdpStun $udp.Srv $(if ($udp.Srv -match 'google') { 19302 } else { 3478 }) 20
            if (-not (($n2.Loss -lt $udp.Loss) -or (($n2.Loss -le $udp.Loss) -and ($n2.Jitter -lt $udp.Jitter * 0.8)))) {
                [void](WaitNet 20); Start-Sleep -Seconds 2
                $n3 = UdpStun $udp.Srv $(if ($udp.Srv -match 'google') { 19302 } else { 3478 }) 20
                if (($n3.Loss -lt $n2.Loss) -or (($n3.Loss -eq $n2.Loss) -and ($n3.Jitter -lt $n2.Jitter))) { $n2 = $n3 }
            }
            if (($n2.Loss -lt $udp.Loss) -or (($n2.Loss -le $udp.Loss) -and ($n2.Jitter -lt $udp.Jitter * 0.8))) {
                Opt "'$nm': отключена разгрузка UDP в сетевой карте: потери $($udp.Loss)% → $($n2.Loss)%, джиттер $($udp.Jitter) → $($n2.Jitter) мс"
                $udp = $n2
            }
            else {
                foreach ($k in $on) { Set-NetAdapterAdvancedProperty -Name $nm -RegistryKeyword $k -RegistryValue 1 }
                Spin 'Адаптер применяет настройку...' 6; [void](VpnWait 30)
                Info "'$nm': отключение разгрузки UDP не помогло, возвращено как было."
            }
        }
        if ($udp.Loss -le 2 -and $udp.Jitter -le 20) { Fixed 'UDP-канал стабилизирован' }
        else {
            FixFail 'UDP по-прежнему нестабилен'
            [void]$global:manual.Add(@('UDP-канал нестабилен: звонки и игры лагают', 'Если по Wi-Fi, подключись по кабелю или к 5 ГГц; закрой раздачи и загрузки (торренты, облака, обновления). Троттлинг UDP со стороны провайдера с ПК не лечится.'))
        }
    }
    else { Pass 'UDP-канал стабилен' }
}
# ---------------------------------------------------------------- 20б. VPN
Step 'VPN: туннель, MTU, DNS, службы, защита от утечек'
$vpn = VpnScan
$vpnInfo = 'не обнаружен'
$vpnTypes = @($vpn.Cons | ForEach-Object { "$($_.TunnelType)" })
if ($vpn.List.Count) {
    $vpnInfo = ((($vpn.List | ForEach-Object { $_.Name }) -join ', ') + $(if ($vpn.Full) { ' · весь трафик' } else { ' · раздельный' }))
}

# --- 1. Службы встроенного VPN Windows (если они отключены, подключение не поднимется) ---
if ($vpn.Cons.Count -gt 0) {
    $svcV = @(, @('RasMan', 'Диспетчер подключений удалённого доступа'))
    if (@($vpnTypes -match 'Ikev2|L2tp|Automatic').Count) { $svcV += , @('IKEEXT', 'Модули ключей IPsec (IKE)') }
    if (@($vpnTypes -match 'L2tp|Automatic').Count) { $svcV += , @('PolicyAgent', 'Агент политики IPsec') }
    if (@($vpnTypes -match 'Sstp|Automatic').Count) { $svcV += , @('SstpSvc', 'Служба SSTP') }
    foreach ($vs in $svcV) {
        $sn = $vs[0]; $sd = $vs[1]
        AutoFix "Служба VPN «$sd»" "Служба «$sd» отключена - встроенный VPN Windows не подключится" {
            "$((Get-Service -Name $sn).StartType)" -eq 'Disabled'
        } @(
            { SvcJournal $sn; Set-Service -Name $sn -StartupType Manual },
            { SvcJournal $sn; Set-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Services\$sn" -Name Start -Value 3 -Type DWord }
        ) "Служба «$sd» включена (запуск по требованию)" 2
    }
}

# --- 2. L2TP/IPsec за NAT роутера (типичная причина «зависания» на проверке учётных данных) ---
if (@($vpnTypes -match 'L2tp').Count -and $gw -and (IsBogon $gw)) {
    if (RegSet 'HKLM:\SYSTEM\CurrentControlSet\Services\PolicyAgent' 'AssumeUDPEncapsulationContextOnSendRule' 2) {
        Opt 'L2TP/IPsec: разрешена работа за NAT роутера (рекомендация Microsoft для клиента за NAT; вступит в силу после перезагрузки)'
        $global:needReboot = $true
    } else { Pass 'L2TP/IPsec за NAT: уже разрешён' }
}

if ($vpn.List.Count -eq 0) {
    Info 'Активного VPN нет. Если пользуешься VPN, подключи его и запусти скрипт ещё раз: настрою MTU, приоритет маршрута и защиту от утечек под него.'
}
else {
    foreach ($v in $vpn.List) { Info ('VPN: {0}  |  {1}' -f $v.Name, $v.Desc) }
    $vIdx = @($vpn.List | ForEach-Object { $_.ifIndex })

    # --- 3. Связь через туннель ---
    if ($vpn.Full) {
        if ((TcpTest '1.1.1.1' 443 2500) -or (TcpTest '8.8.8.8' 443 2500)) { Pass 'Интернет через VPN работает' }
        else {
            Advice 'VPN подключён, но интернет через него не работает' 'Смени сервер или протокол в VPN-клиенте (UDP → TCP 443, другой порт), включи обфускацию, если провайдер режет VPN; проверь время на ПК и MTU туннеля.'
        }
    }

    # --- 4. Маршрут по умолчанию через VPN, но трафик идёт мимо (приоритет физического адаптера выше) ---
    $vDef = @(Get-NetRoute -DestinationPrefix '0.0.0.0/0' -AddressFamily IPv4 | Where-Object { $vIdx -contains $_.ifIndex })
    if ($vDef.Count -gt 0) {
        $vTop = $vpn.List | Where-Object { $_.ifIndex -eq $vDef[0].ifIndex } | Select-Object -First 1
        AutoFix 'Приоритет VPN-маршрута' 'Маршрут по умолчанию через VPN есть, но трафик идёт мимо него (у физического адаптера приоритет выше): защита VPN не работает' {
            $dr = @(Get-NetRoute -DestinationPrefix '0.0.0.0/0' -AddressFamily IPv4 | Sort-Object { $_.RouteMetric + $_.InterfaceMetric })
            ($dr.Count -ge 2) -and ($vIdx -notcontains $dr[0].ifIndex)
        } {
            MetricSet $vTop 1
        } 'Приоритет VPN-интерфейса повышен: весь трафик снова идёт через туннель (прежнее значение сохранено в журнале)'
    }

    # --- 5. MTU туннеля: реальный замер (весь трафик через VPN) или расчёт для WireGuard-подобных ---
    $vpg = New-Object Net.NetworkInformation.Ping
    $vpo = New-Object Net.NetworkInformation.PingOptions(64, $true)
    $vProbe = {
        param($h, $sz)
        foreach ($q in 1, 2) {
            try { if ($vpg.Send($h, 1500, (New-Object byte[] $sz), $vpo).Status -eq 'Success') { return $true } } catch {}
        }
        return $false
    }
    foreach ($v in $vpn.List) {
        $vi = $v.ifIndex; $vn = $v.Name
        $cur = (Get-NetIPInterface -InterfaceIndex $vi -AddressFamily IPv4).NlMtu
        if (-not $cur) { continue }
        $newM = 0
        if ($vpn.Full) {
            $vh = $null
            foreach ($tg in '1.1.1.1', '8.8.8.8') { if (& $vProbe $tg 32) { $vh = $tg; break } }
            if ($vh) {
                Busy "Проверяю MTU туннеля '$vn' ..."
                $pl = 0; $hiP = $cur - 28
                if ($hiP -gt 1000) {
                    if (& $vProbe $vh $hiP) { $pl = $hiP }
                    elseif (& $vProbe $vh 1000) {
                        $lo = 1000; $hi = $hiP
                        while (($hi - $lo) -gt 4) { $mid = [int](($lo + $hi) / 2); if (& $vProbe $vh $mid) { $lo = $mid } else { $hi = $mid } }
                        $pl = $lo
                    }
                }
                BusyEnd
                if ($pl -gt 0) {
                    Info ("MTU туннеля '{0}': сейчас {1}, реально проходит {2}" -f $vn, $cur, ($pl + 28))
                    if (($pl + 28) -lt $cur) { $newM = [math]::Max(1280, $pl + 28) }
                    else { Pass "MTU туннеля '$vn': $cur, пакеты проходят" }
                }
                else { Info "MTU туннеля '$vn' измерить не удалось (ICMP через VPN режется)." }
            }
            else { Info "Через VPN не отвечает ping: MTU туннеля '$vn' не измеряю." }
        }
        if ($newM -eq 0 -and $v.Desc -match 'Wintun|WireGuard|NordLynx|WARP|Tailscale|Amnezia|WireSock') {
            # у WireGuard-подобных туннелей накладные расходы известны: 80 байт (IPv4)
            $pm = 1500; if ($mtu -is [int]) { $pm = [int]$mtu }
            $wgT = $pm - 80
            if ($wgT -ge 1280 -and $cur -gt $wgT) { $newM = $wgT }
        }
        if ($newM -gt 0 -and $newM -lt $cur) { VpnMtuFix $vi $vn $newM }
    }

    if ($vpn.Full) {
        # --- 5б. Туннели за NAT замирают после простоя: быстрее определяем «мёртвые» соединения (в режиме «Крым» это уже сделано) ---
        if (-not $global:crimea) {
            if (RegSet $tcpp2 'KeepAliveTime' 300000) { Opt 'VPN: «мёртвые» соединения определяются за 5 минут вместо 2 часов (вступит в силу после перезагрузки)'; $global:needReboot = $true }
        }
        # --- 6. DNS-утечки: Windows по умолчанию шлёт запросы на все адаптеры сразу ---
        if (-not $inDomain) {
            if (RegSet 'HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\DNSClient' 'DisableSmartNameResolution' 1) {
                Opt 'DNS при VPN: запросы идут только через основной интерфейс (туннель), а не на все адаптеры сразу: меньше утечек и «медленных» сайтов'
            } else { Pass 'Умное разрешение имён по всем адаптерам уже отключено' }
        } else { Info 'ПК в домене: политику DNS при VPN не меняю.' }

        # --- 7. IPv6 мимо туннеля раскрывает реальный адрес ---
        $v6g = @(Get-NetIPAddress -AddressFamily IPv6 | Where-Object { $_.IPAddress -match '^[23]' -and $_.PrefixOrigin -ne 'WellKnown' -and (@($ads | ForEach-Object { $_.ifIndex }) -contains $_.InterfaceIndex) })
        $v6vpn = @(Get-NetRoute -AddressFamily IPv6 -DestinationPrefix '::/0' | Where-Object { $vIdx -contains $_.ifIndex }).Count
        if ($v6g.Count -gt 0 -and $v6vpn -eq 0 -and (Test6)) {
            Advice 'IPv6 идёт мимо VPN: сайты видят твой реальный адрес' 'Отключи IPv6 в свойствах физического адаптера (убери галочку «IP версии 6 (TCP/IPv6)») или включи в VPN-клиенте защиту от утечек IPv6 / Kill Switch.'
        } else { Pass 'IPv6 не обходит VPN' }
    }
    else {
        Info 'Раздельный туннель: маршруты VPN сторонних клиентов не трогаю, чтобы не сломать доступ к сетям и ресурсам.'
    }
}
# --- 8. Автоподстройка MTU при каждом подключении VPN и запуске zapret (задача планировщика) ---
# Туннель пересоздаётся при каждом переподключении, и MTU, выставленный выше, слетает. Задача ловит подключение
# (новая сеть, встроенный VPN Windows, служба zapret, загрузка драйвера WinDivert) и делает короткий замер заново.
# Изменения задачи временные (до перезагрузки или переподключения адаптера) и перед каждым замером возвращаются назад,
# поэтому MTU подстраивается в обе стороны: и при смене сервера VPN, и при переходе с мобильной сети на домашнюю.
$mwTask = 'YKYC NESTA MTU'
$mwDir = Join-Path $env:ProgramData 'YKYC_NESTA'
$mwPs = Join-Path $mwDir 'mtu_watch.ps1'
$mwCode = @'
# YKYC NESTA: короткий замер MTU при подключении VPN / запуске zapret. Запускается планировщиком от имени SYSTEM.
$ErrorActionPreference = 'SilentlyContinue'
$dir = Split-Path -Parent $MyInvocation.MyCommand.Path
$logF = Join-Path $dir 'mtu_watch.log'
$lastF = Join-Path $dir 'last_run.txt'
$stF = Join-Path $dir 'mtu_state.json'
function L($m) { Add-Content -Path $logF -Value ('{0:yyyy-MM-dd HH:mm:ss}  {1}' -f (Get-Date), $m) -Encoding UTF8 }
if ((Test-Path $logF) -and ((Get-Item $logF).Length -gt 200KB)) { $tl = Get-Content $logF -Tail 300 -Encoding UTF8; Set-Content $logF $tl -Encoding UTF8 }
# события приходят пачкой (адаптер, профиль сети, служба): замер не чаще раза в 40 секунд
try { if (((Get-Date) - [datetime]::FromBinary([long]("$(Get-Content $lastF -Raw)".Trim()))).TotalSeconds -lt 40) { exit 0 } } catch {}
Set-Content $lastF ((Get-Date).ToBinary())
$vpnRx = '%%VPNRX%%'
$wgRx = 'Wintun|WireGuard|NordLynx|WARP|Tailscale|Amnezia|WireSock'

function Tcp($h, $p, $ms) {
    $c = New-Object Net.Sockets.TcpClient
    try { $a = $c.BeginConnect($h, $p, $null, $null); if ($a.AsyncWaitHandle.WaitOne($ms) -and $c.Connected) { return $true } } catch {} finally { $c.Close() }
    return $false
}
$pg = New-Object Net.NetworkInformation.Ping
$po = New-Object Net.NetworkInformation.PingOptions(64, $true)   # запрет фрагментации
function Probe($h, $sz) {
    foreach ($q in 1, 2) { try { if ($pg.Send($h, 1200, (New-Object byte[] $sz), $po).Status -eq 'Success') { return $true } } catch {} }
    return $false
}
# Наибольший пакет, который проходит по текущему маршруту (0 = измерить не удалось). ICMP и UDP идут одним путём,
# поэтому найденный размер верен и для UDP (голос Discord, QUIC/YouTube, игры).
function PathMtu($cur) {
    $h = $null
    foreach ($t in '1.1.1.1', '8.8.8.8', '77.88.8.8') { if (Probe $t 32) { $h = $t; break } }
    if (-not $h) { return 0 }
    $hiP = $cur - 28
    if ($hiP -le 1000) { return 0 }
    if (Probe $h $hiP) { return $cur }
    if (-not (Probe $h 1000)) { return 0 }
    $lo = 1000; $hi = $hiP
    while (($hi - $lo) -gt 2) { $mid = [int](($lo + $hi) / 2); if (Probe $h $mid) { $lo = $mid } else { $hi = $mid } }
    return [math]::Max(1280, $lo + 28)
}
$state = New-Object System.Collections.ArrayList
function SetMtu($idx, $v, $why) {
    $i4 = Get-NetIPInterface -InterfaceIndex $idx -AddressFamily IPv4
    if (-not $i4 -or $v -ge $i4.NlMtu) { return }
    $i6 = Get-NetIPInterface -InterfaceIndex $idx -AddressFamily IPv6
    [void]$state.Add([pscustomobject]@{ A = $i4.InterfaceAlias; V4 = [int]$i4.NlMtu; V6 = [int]$i6.NlMtu })
    Set-NetIPInterface -InterfaceIndex $idx -AddressFamily IPv4 -NlMtuBytes $v -PolicyStore ActiveStore
    if ((Get-NetIPInterface -InterfaceIndex $idx -AddressFamily IPv4).NlMtu -ne $v) { netsh interface ipv4 set subinterface "$($i4.InterfaceAlias)" mtu=$v store=active | Out-Null }
    if ($i6 -and $i6.NlMtu -gt $v) { Set-NetIPInterface -InterfaceIndex $idx -AddressFamily IPv6 -NlMtuBytes $v -PolicyStore ActiveStore }
    L ("'{0}': MTU {1} -> {2} ({3})" -f $i4.InterfaceAlias, $i4.NlMtu, $v, $why)
}

# 1. Возвращаю то, что задача меняла в прошлый раз: иначе заниженный MTU не дал бы измерить путь заново
try {
    $sj = Get-Content $stF -Raw -Encoding UTF8 | ConvertFrom-Json
    foreach ($s in $sj) {
        if (-not $s.A) { continue }
        $i4 = Get-NetIPInterface -InterfaceAlias $s.A -AddressFamily IPv4
        if ($i4 -and $s.V4 -and $i4.NlMtu -lt $s.V4) { Set-NetIPInterface -InterfaceAlias $s.A -AddressFamily IPv4 -NlMtuBytes ([int]$s.V4) -PolicyStore ActiveStore }
        $i6 = Get-NetIPInterface -InterfaceAlias $s.A -AddressFamily IPv6
        if ($i6 -and $s.V6 -and $i6.NlMtu -lt $s.V6) { Set-NetIPInterface -InterfaceAlias $s.A -AddressFamily IPv6 -NlMtuBytes ([int]$s.V6) -PolicyStore ActiveStore }
    }
} catch {}
Remove-Item $stF -Force

# 2. Жду, пока соединение поднимется (VPN после события ещё несколько секунд согласует ключи)
$up = $false
for ($i = 0; $i -lt 12; $i++) { if ((Tcp '1.1.1.1' 443 1500) -or (Tcp '8.8.8.8' 443 1500)) { $up = $true; break }; Start-Sleep -Seconds 2 }
if (-not $up) { L 'Нет интернета после подключения: замер пропущен'; exit 0 }

# 3. Что активно: VPN (сторонние клиенты и встроенный VPN Windows) и zapret
$vl = @()
foreach ($x in @(Get-NetAdapter | Where-Object { $_.Status -eq 'Up' -and ("$($_.InterfaceDescription) $($_.Name)" -match $vpnRx) })) {
    $vl += [pscustomobject]@{ Name = $x.Name; Idx = $x.ifIndex; Desc = "$($x.InterfaceDescription)" }
}
foreach ($vc in @(@(Get-VpnConnection -AllUserConnection) | Where-Object { $_ -and "$($_.ConnectionStatus)" -eq 'Connected' })) {
    $ni = Get-NetIPInterface -InterfaceAlias $vc.Name -AddressFamily IPv4 | Select-Object -First 1
    if ($ni -and -not ($vl | Where-Object { $_.Idx -eq $ni.ifIndex })) { $vl += [pscustomobject]@{ Name = $vc.Name; Idx = $ni.ifIndex; Desc = "Windows VPN ($($vc.TunnelType))" } }
}
$vIdx = @($vl | ForEach-Object { $_.Idx })
$zap = [bool](Get-Process -Name winws) -or ("$((Get-Service -Name zapret).Status)" -eq 'Running')
$what = @()
if ($vl.Count) { $what += 'VPN ' + (($vl | ForEach-Object { $_.Name }) -join ', ') }
if ($zap) { $what += 'zapret' }
if (-not $what.Count) { $what += 'новое подключение' }
L ('Замер: ' + ($what -join ' + '))

# куда реально уходит трафик в интернет
$eg = (Find-NetRoute -RemoteIPAddress '1.1.1.1' | Where-Object { $_.InterfaceIndex } | Select-Object -First 1).InterfaceIndex
$tun = $vl | Where-Object { $_.Idx -eq $eg } | Select-Object -First 1
$pr = @(Get-NetRoute -AddressFamily IPv4 -DestinationPrefix '0.0.0.0/0' | Where-Object { $vIdx -notcontains $_.ifIndex } |
    Sort-Object { $_.RouteMetric + (Get-NetIPInterface -InterfaceIndex $_.ifIndex -AddressFamily IPv4).InterfaceMetric }) | Select-Object -First 1
$physMtu = 1500
if ($pr) { $pm = (Get-NetIPInterface -InterfaceIndex $pr.ifIndex -AddressFamily IPv4).NlMtu; if ($pm) { $physMtu = [int]$pm } }

if ($tun) {
    # 4а. Весь трафик через VPN: меряю сам туннель
    $cur = [int](Get-NetIPInterface -InterfaceIndex $tun.Idx -AddressFamily IPv4).NlMtu
    $m = PathMtu $cur
    if ($m -gt 0 -and $m -lt $cur) { SetMtu $tun.Idx $m 'замер через туннель' }
    elseif ($m -gt 0) { L "'$($tun.Name)': MTU $cur, пакеты проходят" }
    elseif ($tun.Desc -match $wgRx -and ($physMtu - 80) -ge 1280) { SetMtu $tun.Idx ($physMtu - 80) 'ICMP режется, расчёт для WireGuard-туннеля' }
    else { L "'$($tun.Name)': ICMP через туннель режется, MTU не измерен" }
}
else {
    # 4б. Полного VPN нет: меряю путь через физический адаптер. Сюда же идёт UDP, который обрабатывает zapret.
    if ($pr) {
        $cur = [int](Get-NetIPInterface -InterfaceIndex $pr.ifIndex -AddressFamily IPv4).NlMtu
        $m = PathMtu $cur
        if ($m -gt 0 -and $m -lt $cur) { SetMtu $pr.ifIndex $m 'замер пути до интернета'; $physMtu = $m }
        elseif ($m -gt 0) { L "Физический адаптер: MTU $cur, пакеты проходят" }
        else { L 'ICMP режется: путь не измерен' }
    }
}
# 5. Раздельный туннель: трафик в интернет идёт мимо, мерить через него нечем. Для WireGuard-подобных расход известен (80 байт)
foreach ($v in @($vl | Where-Object { $_.Idx -ne $eg -and $_.Desc -match $wgRx })) {
    if (($physMtu - 80) -ge 1280) { SetMtu $v.Idx ($physMtu - 80) 'раздельный WireGuard-туннель, расчёт' }
}
if ($state.Count) { ConvertTo-Json -InputObject @($state) | Set-Content -Path $stF -Encoding UTF8 }
'@
$global:autoMtu = $null
$mwHad = [bool](Get-ScheduledTask -TaskName $mwTask)
try {
    New-Item -ItemType Directory -Path $mwDir -Force | Out-Null
    # задача работает от SYSTEM: менять скрипт могут только администраторы, иначе любой пользователь мог бы его подменить
    icacls "$mwDir" /inheritance:r /grant:r '*S-1-5-18:(OI)(CI)F' '*S-1-5-32-544:(OI)(CI)F' '*S-1-5-32-545:(OI)(CI)RX' | Out-Null
    [IO.File]::WriteAllText($mwPs, $mwCode.Replace('%%VPNRX%%', $global:vpnRx.Replace("'", "''")), (New-Object Text.UTF8Encoding $true))
    $mwX = { param($s) [Security.SecurityElement]::Escape($s) }
    $mwSub = {
        param($path, $sel)
        "<EventTrigger><Enabled>true</Enabled><Subscription>" + (& $mwX "<QueryList><Query Id=`"0`" Path=`"$path`"><Select Path=`"$path`">$sel</Select></Query></QueryList>") + "</Subscription><Delay>PT8S</Delay></EventTrigger>"
    }
    $mwTrig = (& $mwSub 'Microsoft-Windows-NetworkProfile/Operational' '*[System[(EventID=10000)]]') +
        (& $mwSub 'Application' "*[System[Provider[@Name='RasClient'] and (EventID=20225)]]") +
        (& $mwSub 'System' "*[System[Provider[@Name='Service Control Manager'] and (EventID=7036)]] and *[EventData[Data[@Name='param1']='zapret']]") +
        (& $mwSub 'System' "*[System[Provider[@Name='Service Control Manager'] and (EventID=7045)]] and *[EventData[Data[@Name='ServiceName']='WinDivert']]")
    $mwArgs = & $mwX "-NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$mwPs`""
    $mwXml = @"
<?xml version="1.0" encoding="UTF-16"?>
<Task version="1.2" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <RegistrationInfo><Author>YKYC NESTA</Author><Description>Короткий замер MTU при подключении VPN и запуске zapret/WinDivert. Удаляется командой YKYC_NESTA.bat undo.</Description></RegistrationInfo>
  <Triggers>$mwTrig</Triggers>
  <Principals><Principal id="Author"><UserId>S-1-5-18</UserId><RunLevel>HighestAvailable</RunLevel></Principal></Principals>
  <Settings>
    <MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy>
    <DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>
    <StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>
    <AllowHardTerminate>true</AllowHardTerminate>
    <StartWhenAvailable>false</StartWhenAvailable>
    <RunOnlyIfNetworkAvailable>false</RunOnlyIfNetworkAvailable>
    <IdleSettings><StopOnIdleEnd>false</StopOnIdleEnd><RestartOnIdle>false</RestartOnIdle></IdleSettings>
    <AllowStartOnDemand>true</AllowStartOnDemand>
    <Enabled>true</Enabled>
    <Hidden>false</Hidden>
    <ExecutionTimeLimit>PT3M</ExecutionTimeLimit>
    <Priority>7</Priority>
  </Settings>
  <Actions Context="Author"><Exec><Command>%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe</Command><Arguments>$mwArgs</Arguments></Exec></Actions>
</Task>
"@
    Register-ScheduledTask -TaskName $mwTask -Xml $mwXml -Force -ErrorAction Stop | Out-Null
    if (-not $mwHad) { J @{ T = 'mtutask'; N = $mwTask; D = $mwDir } }
    # пробный запуск прямо сейчас: сразу видно, что задача работает и что она намерила
    $mwLog = Join-Path $mwDir 'mtu_watch.log'
    $mwN0 = 0
    if (Test-Path $mwLog) { $mwN0 = @(Get-Content $mwLog -Encoding UTF8).Count }
    Remove-Item (Join-Path $mwDir 'last_run.txt') -Force -ErrorAction SilentlyContinue   # иначе пробный запуск попадёт под защиту от повторов
    Start-ScheduledTask -TaskName $mwTask
    Busy 'Пробный запуск автоподстройки MTU (до 30 с)...'
    $mwT = [Diagnostics.Stopwatch]::StartNew()
    Start-Sleep -Seconds 2
    while ($mwT.Elapsed.TotalSeconds -lt 45 -and "$((Get-ScheduledTask -TaskName $mwTask).State)" -eq 'Running') { Start-Sleep -Seconds 1 }
    BusyEnd
    $mwNew = @()
    if (Test-Path $mwLog) { $mwNew = @(Get-Content $mwLog -Encoding UTF8 | Select-Object -Skip $mwN0) }
    if ($mwNew.Count) {
        Opt 'Авто-MTU включён: при каждом подключении VPN, запуске zapret или WinDivert задача «YKYC NESTA MTU» делает короткий замер и подгоняет MTU туннеля или адаптера, в том числе для UDP (голос Discord, QUIC/YouTube, игры)'
        foreach ($ln in $mwNew) { Info ('авто-MTU: ' + ($ln -replace '^\S+ \S+\s+', '')) }
        $global:autoMtu = 'включён · замер при подключении VPN / zapret'
    }
    else {
        $mwRes = (Get-ScheduledTaskInfo -TaskName $mwTask).LastTaskResult
        Warn ("Задача «{0}» создана, но пробный запуск ничего не записал (код 0x{1:X}). Журнал: {2}" -f $mwTask, [int64]$mwRes, $mwLog)
        $global:autoMtu = 'задача есть, пробный запуск не сработал'
    }
    Info "Задача видна в Планировщике заданий → Библиотека → «$mwTask»; запустить вручную: schtasks /run /tn ""$mwTask"""
}
catch {
    Warn "Не удалось создать задачу автоподстройки MTU: $($_.Exception.Message)"
    $global:autoMtu = 'не включён (ошибка создания задачи)'
}
# ---------------------------------------------------------------- 20в. NAT
Step 'NAT: тип, двойной NAT, CGNAT и UPnP (игры, лобби, голос)'
function HttpText($url, $body = $null, $soap = $null, $ms = 3000) {
    try {
        $q = [Net.HttpWebRequest]::Create($url)
        $q.Timeout = $ms; $q.ReadWriteTimeout = $ms; $q.Proxy = $null
        if ($body) {
            $q.Method = 'POST'; $q.ContentType = 'text/xml; charset="utf-8"'
            if ($soap) { $q.Headers.Add('SOAPAction', $soap) }
            $b = [Text.Encoding]::UTF8.GetBytes($body); $q.ContentLength = $b.Length
            $rq = $q.GetRequestStream(); $rq.Write($b, 0, $b.Length); $rq.Close()
        }
        $rs = $q.GetResponse()
        $sr = New-Object IO.StreamReader($rs.GetResponseStream())
        $tx = $sr.ReadToEnd(); $rs.Close()
        return $tx
    } catch { return $null }
}
# priv = домашняя сеть (10/172.16/192.168), cgn = общий адрес провайдера (100.64/10), pub = настоящий интернет-адрес
function IpKind($ip) {
    if (-not $ip) { return '' }
    $o = @("$ip".Split('.') | ForEach-Object { [int]$_ })
    if ($o.Count -ne 4) { return '' }
    if ($o[0] -eq 10 -or ($o[0] -eq 172 -and $o[1] -ge 16 -and $o[1] -le 31) -or ($o[0] -eq 192 -and $o[1] -eq 168)) { return 'priv' }
    if ($o[0] -eq 100 -and $o[1] -ge 64 -and $o[1] -le 127) { return 'cgn' }
    return 'pub'
}
# Поиск роутера по UPnP (SSDP) и запрос его внешнего адреса
function IgdFind {
    $res = [pscustomobject]@{ Found = $false; Wan = $null; Name = '' }
    $locs = @()
    $u = New-Object Net.Sockets.UdpClient
    try {
        $u.Client.ReceiveTimeout = 1500
        $msg = [Text.Encoding]::ASCII.GetBytes("M-SEARCH * HTTP/1.1`r`nHOST: 239.255.255.250:1900`r`nMAN: `"ssdp:discover`"`r`nMX: 2`r`nST: urn:schemas-upnp-org:device:InternetGatewayDevice:1`r`n`r`n")
        $ep = New-Object Net.IPEndPoint([Net.IPAddress]::Parse('239.255.255.250'), 1900)
        [void]$u.Send($msg, $msg.Length, $ep); Start-Sleep -Milliseconds 200; [void]$u.Send($msg, $msg.Length, $ep)
        $t0 = Get-Date
        while (((Get-Date) - $t0).TotalSeconds -lt 3) {
            try {
                $from = New-Object Net.IPEndPoint([Net.IPAddress]::Any, 0)
                $tx = [Text.Encoding]::ASCII.GetString($u.Receive([ref]$from))
                if ($tx -match '(?im)^LOCATION:\s*(\S+)') { $locs += $Matches[1] }
            } catch { break }
        }
    } catch {} finally { $u.Close() }
    foreach ($loc in @($locs | Select-Object -Unique)) {
        $tx = HttpText $loc
        if (-not $tx) { continue }
        try { [xml]$d = $tx } catch { continue }
        $res.Found = $true
        $res.Name = "$($d.root.device.friendlyName)"
        $svc = @($d.SelectNodes("//*[local-name()='service']") | Where-Object { "$($_.serviceType)" -match 'WANIPConnection|WANPPPConnection' }) | Select-Object -First 1
        if (-not $svc) { continue }
        try { $ctrl = (New-Object Uri(([uri]$loc), "$($svc.controlURL)")).AbsoluteUri } catch { continue }
        $st = "$($svc.serviceType)"
        $body = "<?xml version=`"1.0`"?><s:Envelope xmlns:s=`"http://schemas.xmlsoap.org/soap/envelope/`" s:encodingStyle=`"http://schemas.xmlsoap.org/soap/encoding/`"><s:Body><u:GetExternalIPAddress xmlns:u=`"$st`"/></s:Body></s:Envelope>"
        $rx = HttpText $ctrl $body "`"$st#GetExternalIPAddress`""
        if ($rx -match '<NewExternalIPAddress>\s*([0-9\.]+)\s*<') { $res.Wan = $Matches[1]; break }
    }
    return $res
}
# STUN: какой адрес и порт видит сервер в интернете (XOR-MAPPED-ADDRESS / MAPPED-ADDRESS)
function StunMap($u, $srv, $port) {
    try { $ips = @([Net.Dns]::GetHostAddresses($srv) | Where-Object { "$($_.AddressFamily)" -eq 'InterNetwork' }) } catch { return $null }
    if (-not $ips.Count) { return $null }
    $ep = New-Object Net.IPEndPoint($ips[0], $port)
    $req = New-Object byte[] 20
    $req[1] = 1; $req[4] = 0x21; $req[5] = 0x12; $req[6] = 0xA4; $req[7] = 0x42
    $tid = New-Object byte[] 12; (New-Object Random).NextBytes($tid); [Array]::Copy($tid, 0, $req, 8, 12)
    for ($k = 0; $k -lt 3; $k++) {
        try {
            [void]$u.Send($req, $req.Length, $ep)
            $from = New-Object Net.IPEndPoint([Net.IPAddress]::Any, 0)
            $rs = $u.Receive([ref]$from)
            if ($rs.Length -lt 20 -or $rs[0] -ne 1 -or $rs[1] -ne 1) { continue }
            $i = 20
            while (($i + 4) -le $rs.Length) {
                $at = ([int]$rs[$i] -shl 8) -bor [int]$rs[$i + 1]
                $al = ([int]$rs[$i + 2] -shl 8) -bor [int]$rs[$i + 3]
                $v = $i + 4
                if (($at -eq 0x20 -or $at -eq 0x01) -and $al -ge 8 -and ($v + 8) -le $rs.Length -and $rs[$v + 1] -eq 1) {
                    $p = ([int]$rs[$v + 2] -shl 8) -bor [int]$rs[$v + 3]
                    $a = @([int]$rs[$v + 4], [int]$rs[$v + 5], [int]$rs[$v + 6], [int]$rs[$v + 7])
                    if ($at -eq 0x20) { $p = $p -bxor 0x2112; $a = @(($a[0] -bxor 0x21), ($a[1] -bxor 0x12), ($a[2] -bxor 0xA4), ($a[3] -bxor 0x42)) }
                    return [pscustomobject]@{ Ip = ($a -join '.'); Port = $p }
                }
                $i = $v + $al + ((4 - ($al % 4)) % 4)
            }
        } catch {}
    }
    return $null
}
# Первые узлы маршрута (кто стоит между ПК и интернетом)
function HopIps($n = 3) {
    $pg = New-Object Net.NetworkInformation.Ping
    $out = @()
    for ($t = 1; $t -le $n; $t++) {
        $ip = $null
        foreach ($q in 1, 2) {
            try {
                $r = $pg.Send('1.1.1.1', 1500, (New-Object byte[] 32), (New-Object Net.NetworkInformation.PingOptions($t, $true)))
                if ($r.Address -and ("$($r.Status)" -in 'TtlExpired', 'Success')) { $ip = "$($r.Address)"; break }
            } catch {}
        }
        $out += $ip
    }
    return $out
}

$global:natLine = $null; $global:natCol = 'Green'
if ($vpn.Full) {
    Info 'Весь трафик идёт через VPN: тип NAT задаёт VPN-сервер, а не твой роутер. Проверка пропущена.'
}
else {
    # --- 1. Служба Windows, через которую часть игр и программ находит роутер по UPnP ---
    AutoFix 'Служба «Обнаружение SSDP»' 'Служба «Обнаружение SSDP» отключена: часть игр и программ не может сама открыть порты на роутере (UPnP)' {
        "$((Get-Service -Name SSDPSRV).StartType)" -eq 'Disabled'
    } @(
        { SvcJournal 'SSDPSRV'; Set-Service -Name SSDPSRV -StartupType Manual },
        { SvcJournal 'SSDPSRV'; Set-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Services\SSDPSRV' -Name Start -Value 3 -Type DWord }
    ) 'Служба «Обнаружение SSDP» включена (запуск по требованию)' 2

    # --- 2. Замеры: роутер по UPnP, адрес в интернете, первые узлы маршрута, тип NAT по STUN ---
    Busy 'Ищу роутер по UPnP и определяю тип NAT...'
    $igd = IgdFind
    $pub = "$($isp.ip)"
    if ((IpKind $pub) -ne 'pub') { $pub = "$(HttpText 'https://api.ipify.org')".Trim() }
    $hops = @(HopIps 3)
    $su = New-Object Net.Sockets.UdpClient(0)
    $su.Client.ReceiveTimeout = 1500
    $m1 = StunMap $su 'stun.l.google.com' 19302
    $m2 = StunMap $su 'stun.cloudflare.com' 3478
    if (-not $m2) { $m2 = StunMap $su 'stun1.l.google.com' 19302 }
    $su.Close()
    BusyEnd
    $locIps = @(Get-NetIPAddress -AddressFamily IPv4 | ForEach-Object { "$($_.IPAddress)" })

    if ($pub) { Info "Твой адрес в интернете: $pub" }
    if ($igd.Wan) { Info ("Роутер по UPnP: {0} · его внешний адрес {1}" -f $(if ($igd.Name) { $igd.Name } else { 'найден' }), $igd.Wan) }
    elseif ($igd.Found) { Info "Роутер найден по UPnP ($($igd.Name)), но внешний адрес не сообщил" }
    $hopTxt = (@($hops | ForEach-Object { if ($_) { $_ } else { '*' } }) -join ' → ')
    Dbg "первые узлы маршрута: $hopTxt"

    # --- 3. Двойной NAT и CGNAT ---
    $dbl = $false; $cgn = $false; $white = $false
    if ($igd.Wan) {
        $wk = IpKind $igd.Wan
        if ($wk -eq 'priv') { $dbl = $true }
        elseif ($wk -eq 'cgn' -or ($pub -and $igd.Wan -ne $pub)) { $cgn = $true }
        elseif ($pub -and $igd.Wan -eq $pub) { $white = $true }
    }
    else {
        # UPnP молчит: сужу по маршруту. Адрес 100.64.x.x в первых узлах = CGNAT; второй домашний роутер 192.168.x.x подряд = роутер за роутером
        if (@($hops | Where-Object { (IpKind $_) -eq 'cgn' }).Count) { $cgn = $true }
        elseif ($hops.Count -ge 2 -and (IpKind $hops[0]) -eq 'priv' -and "$($hops[1])" -match '^192\.168\.') { $dbl = $true }
    }
    if ($dbl) {
        Advice ("Двойной NAT: твой роутер стоит за ещё одним роутером или модемом провайдера{0}" -f $(if ($igd.Wan) { " (внешний адрес роутера $($igd.Wan) - домашний)" } else { '' })) 'Переведи модем/роутер провайдера в режим моста (Bridge) или включи на нём DMZ на адрес своего роутера. Уйдут проблемы с лобби, голосом в играх и строгим NAT. Если оба роутера твои - второй переключи в режим точки доступа.'
    }
    elseif ($cgn) {
        if ($prof.Mobile -or $global:hotspot) {
            Info 'Мобильный интернет: провайдер даёт общий адрес на многих абонентов (CGNAT). Для 4G/5G это норма: входящие подключения и проброс портов невозможны, для Discord и обычных игр не критично.'
        }
        else {
            Advice 'CGNAT: провайдер даёт один адрес на многих абонентов - входящие подключения невозможны, проброс портов и хостинг лобби не работают' 'Закажи у провайдера белый (публичный) IP - обычно это недорогая услуга или бесплатно по заявке. Для Discord и большинства онлайн-игр CGNAT не критичен, страдают P2P-игры, хостинг серверов и торренты.'
        }
    }
    else { Pass $(if ($white) { 'Белый IP прямо на роутере: двойного NAT и CGNAT нет' } else { 'Признаков двойного NAT и CGNAT нет' }) }

    # --- 4. UPnP на роутере ---
    if ($igd.Found) { Pass 'UPnP на роутере работает: игры и программы могут сами открывать нужные порты' }
    elseif (-not $cgn -and -not $global:hotspot) {
        Advice 'Роутер не отвечает по UPnP: игры не могут сами открыть порты, тип NAT в играх будет строгим или умеренным' 'Включи UPnP в настройках роутера (обычно раздел «Сеть», «NAT» или «Дополнительно»). Если UPnP включать не хочешь - пробрось порты нужной игры вручную.'
    }

    # --- 5. Тип NAT по STUN: один и тот же локальный порт, два разных сервера ---
    $natT = 'не определён'; $natCol = 'Yellow'; $natS = 'тип NAT не определён'
    if (-not $m1 -and -not $m2) { $natT = 'UDP не проходит (STUN не отвечает)'; $natCol = 'Red'; $natS = 'UDP закрыт' }
    elseif ($m1 -and ($locIps -contains $m1.Ip)) { $natT = 'открытый (белый IP прямо на ПК)'; $natCol = 'Green'; $natS = 'открытый' }
    elseif ($m1 -and $m2) {
        if ($m1.Port -eq $m2.Port) { $natT = 'умеренный (cone): внешний порт постоянный'; $natCol = 'Green'; $natS = 'умеренный' }
        else { $natT = 'строгий (symmetric): внешний порт меняется для каждого сервера'; $natCol = 'Yellow'; $natS = 'строгий' }
    }
    Info "Тип NAT: $natT"
    if ($natT -like 'строгий*') {
        Advice 'Строгий NAT: P2P в играх (голос в лобби, хост, прямое подключение к другу) может не работать' 'Включи UPnP на роутере или пробрось порты игры. В некоторых роутерах есть настройка типа NAT (Full Cone / Endpoint Independent) - выбери её. Голос Discord идёт через его серверы, ему строгий NAT почти не мешает.'
    }
    elseif ($natT -like 'UDP не проходит*') {
        Advice 'UDP до серверов в интернете не проходит: голос в Discord и онлайн-игры работать не будут' 'Проверь брандмауэр и антивирус (временно отключи), перезагрузи роутер. Если не поможет - провайдер режет UDP: обратись в поддержку или используй VPN.'
    }
    $global:natLine = (@($natS, $(if ($dbl) { 'двойной NAT' } elseif ($cgn) { 'CGNAT' } elseif ($white) { 'белый IP' } else { $null }), $(if ($igd.Found) { 'UPnP есть' } elseif (-not $global:hotspot) { 'UPnP нет' } else { $null })) | Where-Object { $_ }) -join ' · '
    $global:natCol = if ($dbl -or $natCol -ne 'Green') { 'Yellow' } else { 'Green' }
    if ($natT -like 'UDP*') { $global:natCol = 'Red' }
}

# ---------------------------------------------------------------- 20г. YKYCLIFY BETA (ДВА КАНАЛА)
Step 'YKYCLIFY BETA: два канала (кабель + Wi-Fi) - основной, резерв, склеивание'
$global:dualLine = $null
# Замер канала в обход маршрутизации Windows: сокет привязывается к адресу адаптера, и пакеты идут только через его роутер
function ChanPing($srcIp, $n = 12) {
    $t = @(); $fail = 0
    for ($i = 0; $i -lt $n; $i++) {
        $dst = @('1.1.1.1', '8.8.8.8')[$i % 2]
        $s = New-Object Net.Sockets.Socket('InterNetwork', 'Stream', 'Tcp')
        try {
            $s.Bind((New-Object Net.IPEndPoint([Net.IPAddress]::Parse($srcIp), 0)))
            $sw = [Diagnostics.Stopwatch]::StartNew()
            $iar = $s.BeginConnect([Net.IPAddress]::Parse($dst), 443, $null, $null)
            if ($iar.AsyncWaitHandle.WaitOne(2000, $false) -and $s.Connected) { $t += $sw.Elapsed.TotalMilliseconds } else { $fail++ }
        } catch { $fail++ } finally { $s.Close() }
        Start-Sleep -Milliseconds 120
    }
    $r = [pscustomobject]@{ Avg = -1; Jit = 0; Loss = [int](100 * $fail / $n) }
    if ($t.Count) { $r.Avg = [int](($t | Measure-Object -Average).Average) }
    if ($t.Count -gt 1) { $d = 0; for ($q = 1; $q -lt $t.Count; $q++) { $d += [math]::Abs($t[$q] - $t[$q - 1]) }; $r.Jit = [int]($d / ($t.Count - 1)) }
    return $r
}
function ChanSpeed($srcIp, $sec = 5) {
    $cl = New-Object Net.Sockets.TcpClient((New-Object Net.IPEndPoint([Net.IPAddress]::Parse($srcIp), 0)))
    try {
        $dip = @([Net.Dns]::GetHostAddresses('speed.cloudflare.com') | Where-Object { "$($_.AddressFamily)" -eq 'InterNetwork' })[0]
        $iar = $cl.BeginConnect($dip, 443, $null, $null)
        if (-not $iar.AsyncWaitHandle.WaitOne(4000, $false)) { return -1 }
        $cl.EndConnect($iar)
        $cl.ReceiveTimeout = 4000
        $ssl = New-Object Net.Security.SslStream($cl.GetStream(), $false)
        $ssl.AuthenticateAsClient('speed.cloudflare.com', $null, [Security.Authentication.SslProtocols]3072, $false)
        $rq = [Text.Encoding]::ASCII.GetBytes("GET /__down?bytes=100000000 HTTP/1.1`r`nHost: speed.cloudflare.com`r`nUser-Agent: Mozilla/5.0`r`nConnection: close`r`n`r`n")
        $ssl.Write($rq, 0, $rq.Length); $ssl.Flush()
        $buf = New-Object byte[] 65536; $tot = 0
        $sw = [Diagnostics.Stopwatch]::StartNew()
        while ($sw.Elapsed.TotalSeconds -lt $sec) { $rd = $ssl.Read($buf, 0, $buf.Length); if ($rd -le 0) { break }; $tot += $rd }
        if ($sw.Elapsed.TotalSeconds -lt 0.5) { return -1 }
        return [math]::Round($tot * 8 / $sw.Elapsed.TotalSeconds / 1e6, 1)
    } catch { return -1 } finally { $cl.Close() }
}

$phys = @(Get-NetAdapter -Physical | Where-Object { "$($_.InterfaceDescription) $($_.Name)" -notmatch $global:vpnRx })
$hasEth = @($phys | Where-Object { "$($_.PhysicalMediaType)" -match '802\.3' }).Count -gt 0
$hasWifi = @($phys | Where-Object { "$($_.PhysicalMediaType)" -match '802\.11' }).Count -gt 0
if (-not ($hasEth -and $hasWifi)) {
    Info 'На ПК нет одновременно сетевой карты и Wi-Fi: второй канал подключить некуда. Шаг пропущен.'
}
else {
    Write-Host ''
    Write-Host '   YKYCLIFY BETA - два интернета сразу: кабель от одного роутера + Wi-Fi от другого.' -ForegroundColor Green
    Write-Host '   Лучший канал становится основным, второй - мгновенным резервом; с Speedify скорость складывается.' -ForegroundColor DarkGreen
    $ykAns = ''
    while ($ykAns -notin 'y', 'n') {
        $ykAns = "$(Read-Host '   Активировать YKYCLIFY BETA? (y/n)')".Trim().ToLower()
        if ($ykAns -in 'д', 'да', 'yes') { $ykAns = 'y' } elseif ($ykAns -in 'н', 'нет', 'no', '') { $ykAns = 'n' }
    }
}
if ($hasEth -and $hasWifi -and $ykAns -eq 'n') {
    # отказ: если YKYCLIFY был включён раньше, выключаю его резерв (приоритеты каналов и Speedify остаются, их возвращает undo)
    $ykOff = $false
    foreach ($tn in 'YKYCLIFY BETA', 'YKYC NESTA FAILOVER') {
        if (Get-ScheduledTask -TaskName $tn) { Stop-ScheduledTask -TaskName $tn; Unregister-ScheduledTask -TaskName $tn -Confirm:$false; $ykOff = $true }
    }
    $ykCf = Join-Path $env:ProgramData 'YKYC_NESTA\failover.json'
    if (Test-Path $ykCf) {
        $c = Get-Content $ykCf -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($c.P) { Set-NetIPInterface -InterfaceAlias $c.P -AddressFamily IPv4 -InterfaceMetric ([int]$c.PM) -PolicyStore ActiveStore }
        Remove-Item $ykCf -Force
        $ykOff = $true
    }
    if ($ykOff) { Opt 'YKYCLIFY BETA выключен: резерв канала остановлен' } else { Info 'YKYCLIFY BETA не активирован (по твоему выбору)' }
    $global:dualLine = 'выключен'
}
elseif ($hasEth -and $hasWifi) {
    # --- 1. Windows по умолчанию отключает Wi-Fi, когда подключён кабель: разрешаю оба подключения сразу ---
    $wcm = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WcmSvc\GroupPolicy'
    if (RegSet $wcm 'fMinimizeConnections' 0) {
        Restart-Service -Name WcmSvc -Force
        Spin 'Windows переподключает сети...' 8
        [void](WaitNet 25); [void](VpnWait 30)
        Opt 'Windows больше не отключает Wi-Fi при подключённом кабеле: оба канала работают одновременно'
    }
    else { Pass 'Windows держит кабель и Wi-Fi подключёнными одновременно' }

    # --- 2. Какие каналы сейчас живы ---
    $ch = @()
    foreach ($a in @(Get-NetAdapter -Physical | Where-Object { $_.Status -eq 'Up' -and "$($_.InterfaceDescription) $($_.Name)" -notmatch $global:vpnRx })) {
        $c = Get-NetIPConfiguration -InterfaceIndex $a.ifIndex
        $ip = @($c.IPv4Address | Where-Object { $_.IPAddress -notmatch '^169\.254\.' })[0].IPAddress
        if ($c.IPv4DefaultGateway -and $ip) { $ch += [pscustomobject]@{ A = $a; Name = $a.Name; Gw = "$(@($c.IPv4DefaultGateway)[0].NextHop)"; Ip = "$ip"; Wifi = ("$($a.PhysicalMediaType)" -match '802\.11') } }
    }
    $gwN = @($ch | ForEach-Object { $_.Gw } | Select-Object -Unique).Count
    if ($ch.Count -lt 2) {
        Info 'Сейчас подключён один канал. Для двух каналов: кабель - в первый роутер, Wi-Fi - ко второму (с галочкой «Подключаться автоматически»), затем запусти скрипт снова.'
        $global:dualLine = 'один канал'
    }
    elseif ($gwN -lt 2) {
        Info 'Кабель и Wi-Fi подключены к одному и тому же роутеру: скорость не сложится (потолок - тариф). Wi-Fi остаётся запасным на случай проблем с кабелем.'
        $global:dualLine = 'один роутер, Wi-Fi в запасе'
    }
    else {
        # --- 3. Замер каждого канала отдельно ---
        foreach ($x in $ch) {
            Busy "Замеряю канал '$($x.Name)' (пинг, джиттер, скорость)..."
            $pp = ChanPing $x.Ip
            $sp = if ($pp.Loss -lt 100) { ChanSpeed $x.Ip 5 } else { -1 }
            BusyEnd
            $x | Add-Member -NotePropertyName Avg -NotePropertyValue $pp.Avg
            $x | Add-Member -NotePropertyName Jit -NotePropertyValue $pp.Jit
            $x | Add-Member -NotePropertyName Loss -NotePropertyValue $pp.Loss
            $x | Add-Member -NotePropertyName Mbps -NotePropertyValue $sp
            # оценка для игр и голоса: пинг + двойной джиттер + штраф за потери
            $sc = if ($pp.Avg -lt 0) { 99999 } else { $pp.Avg + 2 * $pp.Jit + 15 * $pp.Loss }
            $x | Add-Member -NotePropertyName Score -NotePropertyValue $sc
            Info ("Канал '{0}' (роутер {1}): пинг {2} мс, джиттер {3} мс, потери {4}%, скорость {5}" -f $x.Name, $x.Gw, $pp.Avg, $pp.Jit, $pp.Loss, $(if ($sp -gt 0) { "$sp Мбит/с" } else { 'не измерена' }))
        }
        $ord = @($ch | Sort-Object Score)
        # пинг почти одинаковый, а второй канал заметно быстрее - основным делаю более быстрый
        if ($ord[1].Score -lt 99999 -and ($ord[1].Score - $ord[0].Score) -le [math]::Max(5, $ord[0].Score * 0.15) -and $ord[1].Mbps -gt [math]::Max(1, $ord[0].Mbps) * 1.3) { $ord = @($ord[1], $ord[0]) + @($ord | Select-Object -Skip 2) }
        $pri = $ord[0]; $sec2 = $ord[1]
        if ($pri.Score -ge 99999) {
            Problem 'Ни один из каналов не выходит в интернет'
            $global:dualLine = 'оба канала без интернета'
        }
        else {
            # --- 4. Основной канал: лучший для игр и Discord; второй - запасной ---
            $curTop = @(Get-NetRoute -DestinationPrefix '0.0.0.0/0' -AddressFamily IPv4 | Where-Object { @($ch | ForEach-Object { $_.A.ifIndex }) -contains $_.ifIndex } | Sort-Object { $_.RouteMetric + (Get-NetIPInterface -InterfaceIndex $_.ifIndex -AddressFamily IPv4).InterfaceMetric })[0]
            if ($curTop.ifIndex -ne $pri.A.ifIndex -or (Get-NetIPInterface -InterfaceIndex $pri.A.ifIndex -AddressFamily IPv4).InterfaceMetric -ne 10) {
                MetricSet $pri.A 10
                $k = 30
                foreach ($x in ($ord | Select-Object -Skip 1)) { MetricSet $x.A $k; $k += 10 }
                ipconfig /flushdns | Out-Null
                Start-Sleep -Seconds 2; [void](VpnWait 30)
                Opt ("Основной канал - '{0}' (пинг {1} мс), запасной - '{2}' (пинг {3} мс)" -f $pri.Name, $pri.Avg, $sec2.Name, $sec2.Avg)
            }
            else { Pass "Основной канал уже лучший: '$($pri.Name)'" }

            # --- 5. Резерв: если у основного канала роутер жив, а интернета нет, трафик за ~10 с уходит на второй ---
            # (если кабель выдернут или роутер выключен, Windows переключается сама; этот сторож закрывает случай «роутер есть, провайдера нет»)
            $foTask = 'YKYCLIFY BETA'
            # задача из прошлой версии называлась иначе: убираю, чтобы не работали два сторожа сразу
            if (Get-ScheduledTask -TaskName 'YKYC NESTA FAILOVER') { Stop-ScheduledTask -TaskName 'YKYC NESTA FAILOVER'; Unregister-ScheduledTask -TaskName 'YKYC NESTA FAILOVER' -Confirm:$false }
            $foDir = Join-Path $env:ProgramData 'YKYC_NESTA'
            $foPs = Join-Path $foDir 'failover.ps1'
            $foCode = @'
# YKYCLIFY BETA: резерв канала. Основной канал без интернета при живом роутере -> трафик на второй канал; интернет вернулся -> назад.
$ErrorActionPreference = 'SilentlyContinue'
$dir = Split-Path -Parent $MyInvocation.MyCommand.Path
$cfgF = Join-Path $dir 'failover.json'
$logF = Join-Path $dir 'failover.log'
function L($m) {
    if ((Test-Path $logF) -and ((Get-Item $logF).Length -gt 200KB)) { $tl = Get-Content $logF -Tail 300 -Encoding UTF8; Set-Content $logF $tl -Encoding UTF8 }
    Add-Content -Path $logF -Value ('{0:yyyy-MM-dd HH:mm:ss}  {1}' -f (Get-Date), $m) -Encoding UTF8
}
# $true = интернет через этот канал есть, $false = роутер есть, интернета нет, $null = канал выключен (его Windows обходит сама)
function Alive($alias) {
    $ip = @(Get-NetIPAddress -InterfaceAlias $alias -AddressFamily IPv4 | Where-Object { $_.IPAddress -notmatch '^169\.254\.' -and "$($_.AddressState)" -eq 'Preferred' })[0].IPAddress
    if (-not $ip) { return $null }
    if (-not (Get-NetRoute -InterfaceAlias $alias -DestinationPrefix '0.0.0.0/0')) { return $null }
    foreach ($d in '1.1.1.1', '8.8.8.8', '77.88.8.8') {
        $s = New-Object Net.Sockets.Socket('InterNetwork', 'Stream', 'Tcp')
        try {
            $s.Bind((New-Object Net.IPEndPoint([Net.IPAddress]::Parse($ip), 0)))
            $iar = $s.BeginConnect([Net.IPAddress]::Parse($d), 443, $null, $null)
            if ($iar.AsyncWaitHandle.WaitOne(1500, $false) -and $s.Connected) { return $true }
        } catch {} finally { $s.Close() }
    }
    return $false
}
$cfg = $null; $cfgT = [datetime]::MinValue
$down = $false; $bad = 0; $good = 0
L 'YKYCLIFY BETA: сторож резерва запущен'
while ($true) {
    if (((Get-Date) - $cfgT).TotalSeconds -gt 60) {
        if (-not (Test-Path $cfgF)) { L 'Настройки удалены: сторож остановлен'; exit 0 }
        $cfg = Get-Content $cfgF -Raw -Encoding UTF8 | ConvertFrom-Json; $cfgT = Get-Date
    }
    if ($cfg) {
        $p = Alive $cfg.P
        if (-not $down) {
            if ($p -eq $false) { $bad++ } else { $bad = 0 }
            if ($bad -ge 3) {
                $bad = 0
                if ((Alive $cfg.S) -eq $true) {
                    Set-NetIPInterface -InterfaceAlias $cfg.P -AddressFamily IPv4 -InterfaceMetric 9000 -PolicyStore ActiveStore
                    ipconfig /flushdns | Out-Null
                    $down = $true; $good = 0
                    L "Интернет через '$($cfg.P)' пропал (роутер на связи): трафик переведён на '$($cfg.S)'"
                }
            }
        }
        else {
            if ($p -eq $true) { $good++ } else { $good = 0 }
            if ($good -ge 3) {
                Set-NetIPInterface -InterfaceAlias $cfg.P -AddressFamily IPv4 -InterfaceMetric ([int]$cfg.PM) -PolicyStore ActiveStore
                ipconfig /flushdns | Out-Null
                $down = $false; $bad = 0
                L "Интернет через '$($cfg.P)' вернулся: основной канал снова '$($cfg.P)'"
            }
        }
    }
    Start-Sleep -Seconds 3
}
'@
            try {
                $foHad = [bool](Get-ScheduledTask -TaskName $foTask)
                New-Item -ItemType Directory -Path $foDir -Force | Out-Null
                icacls "$foDir" /inheritance:r /grant:r '*S-1-5-18:(OI)(CI)F' '*S-1-5-32-544:(OI)(CI)F' '*S-1-5-32-545:(OI)(CI)RX' | Out-Null
                [IO.File]::WriteAllText($foPs, $foCode, (New-Object Text.UTF8Encoding $true))
                $foCfg = [pscustomobject]@{ P = $pri.Name; S = $sec2.Name; PM = 10 } | ConvertTo-Json
                [IO.File]::WriteAllText((Join-Path $foDir 'failover.json'), $foCfg, (New-Object Text.UTF8Encoding $false))
                $foArgs = [Security.SecurityElement]::Escape("-NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$foPs`"")
                $foXml = @"
<?xml version="1.0" encoding="UTF-16"?>
<Task version="1.2" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <RegistrationInfo><Author>YKYC NESTA</Author><Description>YKYCLIFY BETA - резерв канала: если основной канал без интернета при живом роутере, трафик переводится на второй канал и возвращается обратно. Удаляется командой YKYC_NESTA.bat undo.</Description></RegistrationInfo>
  <Triggers><BootTrigger><Enabled>true</Enabled><Delay>PT30S</Delay></BootTrigger></Triggers>
  <Principals><Principal id="Author"><UserId>S-1-5-18</UserId><RunLevel>HighestAvailable</RunLevel></Principal></Principals>
  <Settings>
    <MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy>
    <DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>
    <StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>
    <AllowHardTerminate>true</AllowHardTerminate>
    <StartWhenAvailable>true</StartWhenAvailable>
    <RunOnlyIfNetworkAvailable>false</RunOnlyIfNetworkAvailable>
    <IdleSettings><StopOnIdleEnd>false</StopOnIdleEnd><RestartOnIdle>false</RestartOnIdle></IdleSettings>
    <AllowStartOnDemand>true</AllowStartOnDemand>
    <Enabled>true</Enabled>
    <Hidden>false</Hidden>
    <ExecutionTimeLimit>PT0S</ExecutionTimeLimit>
    <Priority>7</Priority>
    <RestartOnFailure><Interval>PT1M</Interval><Count>999</Count></RestartOnFailure>
  </Settings>
  <Actions Context="Author"><Exec><Command>%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe</Command><Arguments>$foArgs</Arguments></Exec></Actions>
</Task>
"@
                if ($foHad) { Stop-ScheduledTask -TaskName $foTask }
                Register-ScheduledTask -TaskName $foTask -Xml $foXml -Force -ErrorAction Stop | Out-Null
                if (-not $foHad) { J @{ T = 'fotask'; N = $foTask; D = $foDir } }
                Start-ScheduledTask -TaskName $foTask
                Start-Sleep -Seconds 2
                if ("$((Get-ScheduledTask -TaskName $foTask).State)" -eq 'Running') {
                    Opt "YKYCLIFY BETA: резерв включён - если интернет через '$($pri.Name)' пропадёт при живом роутере, за ~10 с трафик уйдёт на '$($sec2.Name)', а потом вернётся сам"
                    Info "Журнал YKYCLIFY BETA: $foDir\failover.log · задача «$foTask» в Планировщике заданий"
                }
                else { Warn "Задача «$foTask» создана, но не запустилась. Журнал: $foDir\failover.log" }
            }
            catch { Warn "YKYCLIFY BETA: не удалось включить резерв канала: $($_.Exception.Message)" }

            # --- 6. Склеивание: сложить скорость двух провайдеров может только программа-бондинг (Windows так не умеет) ---
            $spd = @("${env:ProgramFiles(x86)}\Speedify\speedify_cli.exe", "$env:ProgramFiles\Speedify\speedify_cli.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
            $bond = 'нет'
            if ($spd) {
                $sSet = $null; $sAd = @()
                try { $sSet = (& $spd show settings | Out-String) | ConvertFrom-Json } catch {}
                try { $sAd = @((& $spd show adapters | Out-String) | ConvertFrom-Json) } catch {}
                if ($sSet -and "$($sSet.bondingMode)" -ne 'speed') {
                    J @{ T = 'spdmode'; C = $spd; V = "$($sSet.bondingMode)" }
                    & $spd mode speed | Out-Null
                }
                $sN = 0
                foreach ($sa in $sAd) {
                    if ("$($sa.type)" -match 'cell|wwan|mobile') { continue }   # мобильный модем с лимитом трафика не трогаю
                    if ("$($sa.priority)" -ne 'always') {
                        J @{ T = 'spdprio'; C = $spd; Id = "$($sa.adapterID)"; V = "$($sa.priority)" }
                        & $spd adapter priority "$($sa.adapterID)" always | Out-Null
                    }
                    $sN++
                }
                $sState = ''
                try { $sState = "$(((& $spd state | Out-String) | ConvertFrom-Json).state)" } catch {}
                Opt ("YKYCLIFY BETA: склеивание через Speedify, режим «скорость», каналов в работе: {0}" -f $sN)
                if ($sState -ne 'CONNECTED') { Advice 'Speedify установлен, но не подключён: каналы не склеиваются' 'Открой Speedify и нажми Connect. Скорость сложится для загрузок, Steam и видео; пинг в играх через Speedify обычно чуть выше, чем на лучшем канале напрямую.' }
                else { Info 'Speedify подключён: загрузки идут по обоим каналам сразу. Пинг в играх через него обычно чуть выше, чем на лучшем канале напрямую - для соревновательных игр можно на время сессии отключать Speedify.' }
                $bond = $(if ($sState -eq 'CONNECTED') { 'Speedify' } else { 'Speedify (не подключён)' })
            }
            else {
                Advice 'Склеивание скорости двух каналов не настроено: Windows сама использует только один канал за раз' 'Сложить скорость двух провайдеров можно двумя способами: 1) роутер с двумя входами (Dual-WAN, например TP-Link ER605 или MikroTik) - лучший вариант, пинг в играх не растёт; 2) программа Speedify на ПК - склеивает даже одну загрузку, но через свои серверы (пинг выше, полная скорость платная). Установи Speedify и запусти скрипт снова - он сам включит режим скорости для обоих каналов.'
            }
            $global:dualLine = ("основной {0} · резерв {1} · склейка: {2}" -f $pri.Name, $sec2.Name, $bond)
        }
    }
}

# ---------------------------------------------------------------- 21б. ЗАДЕРЖКА ПОД НАГРУЗКОЙ
Step 'Задержка под нагрузкой: лаги в голосе и играх при загрузке'
# Bufferbloat: пока канал занят загрузкой, пинг у плохих роутеров растёт в разы - отсюда рывки голоса Discord и лаги Roblox,
# когда кто-то качает или смотрит видео. Меряю пинг в покое и под нагрузкой; только диагностика, настройки не меняются.
$bbUrl = $global:speedUrl
$bbHost = $null
foreach ($h in '1.1.1.1', '8.8.8.8', '77.88.8.8') { if ((PingTest $h 2).Loss -lt 100) { $bbHost = $h; break } }
if (-not $bbUrl) { Info 'Нагрузочный тест пропущен: не нашёлся рабочий источник для загрузки (тест скорости не прошёл).' }
elseif (-not $bbHost) { Info 'Нагрузочный тест пропущен: нет ответа на пинг ни от одного из контрольных серверов.' }
elseif ($bgHeavy) { Info 'Идёт фоновая загрузка: тест под нагрузкой был бы неточным, пропускаю.' }
else {
    function BbPing($ms, $stopAt) {
        $p = New-Object Net.NetworkInformation.Ping
        $t = New-Object System.Collections.ArrayList
        $sw = [Diagnostics.Stopwatch]::StartNew()
        while ($sw.ElapsedMilliseconds -lt $ms) {
            try { $r = $p.Send($bbHost, 1500); if ($r.Status -eq 'Success') { [void]$t.Add([int]$r.RoundtripTime) } else { [void]$t.Add(1500) } } catch { [void]$t.Add(1500) }
            Start-Sleep -Milliseconds 150
        }
        $a = @($t | Sort-Object)
        if ($a.Count -lt 5) { return $null }
        [pscustomobject]@{ Med = $a[[int]($a.Count / 2)]; P95 = $a[[math]::Min($a.Count - 1, [int]($a.Count * 0.95))]; N = $a.Count }
    }
    Busy 'Пинг в покое (5 с)...'
    $bbIdle = BbPing 5000
    BusyEnd
    $bbPs = $null; $bbAsync = $null; $bbLoad = $null
    try {
        $bbPs = [powershell]::Create()
        [void]$bbPs.AddScript({
            param($u)
            $end = (Get-Date).AddSeconds(9)
            while ((Get-Date) -lt $end) {
                $resp = $null
                try {
                    $rq = [Net.HttpWebRequest]::Create($u); $rq.Timeout = 5000; $rq.ReadWriteTimeout = 5000; $rq.KeepAlive = $false
                    $resp = $rq.GetResponse(); $st = $resp.GetResponseStream(); $buf = New-Object byte[] 65536
                    while ((Get-Date) -lt $end) { if ($st.Read($buf, 0, $buf.Length) -le 0) { break } }
                } catch { Start-Sleep -Milliseconds 300 }
                finally { if ($resp) { $resp.Close() } }
            }
        }).AddArgument($bbUrl)
        $bbAsync = $bbPs.BeginInvoke()
        Busy 'Пинг под нагрузкой: качаю файл и меряю задержку (7 с)...'
        Start-Sleep -Milliseconds 1500   # даём очереди роутера заполниться
        $bbLoad = BbPing 7000
        BusyEnd
    } catch { BusyEnd; Dbg "тест под нагрузкой: $($_.Exception.Message)" }
    finally {
        if ($bbPs) {
            try { [void]$bbAsync.AsyncWaitHandle.WaitOne(6000) } catch {}
            try { $bbPs.Stop() } catch {}
            try { $bbPs.Dispose() } catch {}
        }
    }
    if ($bbIdle -and $bbLoad) {
        $bbDelta = $bbLoad.Med - $bbIdle.Med
        $bbDelta95 = $bbLoad.P95 - $bbIdle.P95
        Info ("Пинг до {0}: в покое {1} мс (p95 {2}), под нагрузкой {3} мс (p95 {4})" -f $bbHost, $bbIdle.Med, $bbIdle.P95, $bbLoad.Med, $bbLoad.P95)
        $global:checks++
        $bbMob = ($prof.Mobile -or $global:crimea)
        $bbMid = if ($bbMob) { 80 } else { 40 }
        $bbHigh = if ($bbMob) { 250 } else { 150 }
        if ($bbDelta -ge $bbHigh -or $bbDelta95 -ge ($bbHigh * 2)) {
            $tip = 'Включи у роутера умную очередь (SQM / QoS / Smart Queue, алгоритм fq_codel или CAKE) и ограничь скорость на ~90% от реальной. '
            if ($hasWifi) { $tip += 'Wi-Fi усугубляет: по возможности играй и общайся по кабелю или в диапазоне 5 ГГц. ' }
            $tip += 'Пока не настроено: не качай и не смотри 4K во время голосового чата.'
            Advice ("Сильные лаги при загрузке: задержка растёт на {0} мс под нагрузкой (bufferbloat)" -f $bbDelta) $tip
        }
        elseif ($bbDelta -ge $bbMid) {
            Warn ("Задержка под нагрузкой растёт на {0} мс - заметно при голосе и играх, когда канал занят. Роутер с умной очередью (SQM/QoS) это уберёт." -f $bbDelta)
            [void]$global:manual.Add(@('Задержка растёт под нагрузкой', 'Включи SQM / Smart Queue (fq_codel, CAKE) на роутере и ограничь скорость на ~90% от реальной.'))
            $global:found++
        }
        else { Pass ("Задержка под нагрузкой почти не растёт (+{0} мс): голос и игры не лагают при загрузках" -f [math]::Max(0, $bbDelta)) }
        Dbg "bufferbloat: idle med=$($bbIdle.Med) p95=$($bbIdle.P95) n=$($bbIdle.N); load med=$($bbLoad.Med) p95=$($bbLoad.P95) n=$($bbLoad.N); host=$bbHost; только входящая нагрузка"
    } else { Info 'Не набралось достаточно ответов на пинг для оценки - тест под нагрузкой пропущен.' }
}
# ---------------------------------------------------------------- 21. СТРАХОВКА
Step 'Страховка: связь с интернетом и DNS после всех изменений'
# NetAlive / DnsAlive / WaitNet определены выше (устойчивые проверки: короткий обрыв не считается отсутствием связи)
AutoFix 'Связь с интернетом' 'После всех исправлений интернет всё равно недоступен (ни зарубежные, ни российские адреса)' {
    -not (NetAlive)
} @(
    { ipconfig /flushdns | Out-Null; ipconfig /release | Out-Null; Start-Sleep -Seconds 2; ipconfig /renew | Out-Null; Start-Sleep -Seconds 4 },
    { foreach ($x in $ads) { Restart-NetAdapter -Name $x.Name -Confirm:$false }; Start-Sleep -Seconds 9; ipconfig /renew | Out-Null },
    { netsh winhttp reset proxy | Out-Null; arp -d * | Out-Null; nbtstat -R | Out-Null; ipconfig /registerdns | Out-Null },
    { netsh winsock reset | Out-Null; netsh int ip reset | Out-Null; $global:needReboot = $true; foreach ($x in $ads) { Restart-NetAdapter -Name $x.Name -Confirm:$false }; Start-Sleep -Seconds 9 }
) 'Связь с интернетом восстановлена' 10
if (NetAlive) {
    AutoFix 'Работа DNS' 'Связь с интернетом есть, но имена сайтов не определяются (DNS не работает)' {
        -not (DnsAlive)
    } @(
        { ipconfig /flushdns | Out-Null; Clear-DnsClientCache },
        { foreach ($x in $ads) { DnsSet $x @('1.1.1.1', '8.8.8.8') }; ipconfig /flushdns | Out-Null },
        { foreach ($x in $ads) { DnsSet $x @('77.88.8.8', '77.88.8.1') }; ipconfig /flushdns | Out-Null }
    ) 'DNS снова работает' 4
}
# ---------------------------------------------------------------- 22. ИТОГОВЫЙ ТЕСТ
Step 'Диагностика ПОСЛЕ + проверка сайтов с автоисправлением'
ipconfig /renew | Out-Null
Spin 'Жду стабилизации соединения...' 6
$after = @{}
foreach ($t in $targets) {
    Busy "Пингую $t ..."
    $r = PingTest $t
    $after[$t] = $r
    BusyEnd
    $b = $before[$t]
    $msg = ("Ping {0,-15} потери: {1,3}% (было {2}%)  |  {3,4} мс (было {4} мс)  |  джиттер {5} мс" -f $t, $r.Loss, $b.Loss, $r.Avg, $b.Avg, $r.Jitter)
    if ($r.Loss -gt 2 -or $r.Avg -gt $global:pingWarn -or $r.Avg -lt 0) { Warn $msg } else { Ok $msg }
}
Busy 'Измеряю скорость после оптимизации...'
$speedAfter = SpeedTest 7
BusyEnd
if ($speedAfter -gt 0) { Ok "Скорость загрузки: $speedBefore → $speedAfter Мбит/с" } else { Warn ('Повторный тест скорости не удался.' + $(if (@($global:speedErr).Count) { ' ' + (@($global:speedErr)[0]) } else { '' })) }

# --- Контрольный тест стабильности ПОСЛЕ и страж регрессий ---
[void](WaitNet 30)
$stabAfter = StabTest 25 $gw
StabPrint 'ПОСЛЕ' $stabAfter
$tuneRolledBack = $false
$tuneN = 0
if ($global:tuneMark -ge 0) { $tuneN = $global:undo.Count - $global:tuneMark }
if ($tuneN -gt 0) {
    $spSlow = ($speedBefore -gt 0) -and ($speedAfter -gt 0) -and (-not $bgHeavy) -and ($speedAfter -lt ($speedBefore * $spK))
    if ((StabWorse $stabAfter $stabPre) -or $spSlow) {
        Warn 'Замер хуже, чем до оптимизаций. Перепроверяю несколько раз: одиночный провал или короткий обрыв у провайдера не повод откатывать настройки...'
        # откат только если ВСЕ три замера подряд хуже исходного; любой нормальный замер = случайный сбой, оптимизации остаются
        $worseCnt = 1
        foreach ($rc in 1, 2) {
            [void](WaitNet 30)
            Spin 'Жду стабилизации связи...' 6
            $sx = StabTest 20 $gw
            $spx = -1
            if ($speedBefore -gt 0 -and -not $bgHeavy) { $spx = SpeedBest 7 ($speedBefore * $spK) }
            $slowx = ($speedBefore -gt 0) -and ($spx -gt 0) -and (-not $bgHeavy) -and ($spx -lt ($speedBefore * $spK))
            $stabAfter = $sx
            if ($spx -gt 0) { $speedAfter = $spx }
            if ((StabWorse $sx $stabPre) -or $slowx) { $worseCnt++ } else { break }
        }
        if ($worseCnt -ge 3) {
            Problem 'Оптимизации ухудшили связь (подтверждено тремя замерами подряд)'
            RollbackFrom $global:tuneMark
            foreach ($x in $ads) { Restart-NetAdapter -Name $x.Name -Confirm:$false }
            Spin 'Адаптеры применяют прежние настройки...' 8
            $fixIf = $ads[0].Name
            [void](WaitLink $fixIf $wpf 60)
            ipconfig /renew | Out-Null
            [void](WaitNet 30)
            $stabAfter = StabTest 15 $gw
            $tuneRolledBack = $true
            Fixed 'Оптимизации (TCP, питание, драйвер Wi-Fi) откачены: связь вернулась к состоянию до них, исправления остались'
            StabPrint 'после отката' $stabAfter
        }
        else { Ok 'Перепроверка в норме: это был случайный сбой связи, а не вина настроек. Оптимизации оставлены.' }
    }
    else { Ok ('Оптимизации безопасны: стабильность {0} → {1} из 100' -f $stabPre.Score, $stabAfter.Score) }
}
if ($stabAfter.Score -lt $sT -and -not $tuneRolledBack) {
    Advice ('Канал остаётся нестабильным (оценка {0}/100, потери {1}%, джиттер {2} мс)' -f $stabAfter.Score, $stabAfter.Loss, $stabAfter.Jitter) 'Скорее всего, причина вне ПК: перезагрузи роутер, проверь/замени кабель, подключи ПК по Ethernet вместо Wi-Fi, проверь линию у провайдера (тест на другом устройстве).'
}
$wifiAfter = $null
if ($wifiBefore) { $wifiAfter = WifiNow }
Write-Host ''
Info 'Проверка открытия сайтов:'
$sites = 'https://www.google.com', 'https://www.wikipedia.org', 'https://www.cloudflare.com', 'https://www.microsoft.com', 'https://github.com', 'https://www.amazon.com', 'https://www.bing.com', 'https://www.apple.com', 'https://ya.ru', 'https://vk.com'
if ($global:crimea) { $sites = 'https://ya.ru', 'https://vk.com', 'https://mail.ru', 'https://www.gosuslugi.ru', 'https://www.sberbank.ru', 'https://www.wikipedia.org', 'https://www.cloudflare.com', 'https://telegram.org', 'https://2gis.ru', 'https://www.google.com' }
$okSites = 0
function SiteTestR($u) {
    $r = SiteTest $u
    if ($r.Ok) { return $r }
    Start-Sleep -Milliseconds 700
    $r2 = SiteTest $u
    if ($r2.Ok) { return $r2 }
    return $r
}
function CertIssuer($h) {
    $c = $null
    try {
        $c = New-Object Net.Sockets.TcpClient
        $iar = $c.BeginConnect($h, 443, $null, $null)
        if (-not $iar.AsyncWaitHandle.WaitOne(4000, $false)) { return $null }
        $c.EndConnect($iar)
        $cb = [Net.Security.RemoteCertificateValidationCallback]{ param($s1, $ce, $ch, $er) $true }
        $ss = New-Object Net.Security.SslStream($c.GetStream(), $false, $cb)
        $ss.AuthenticateAsClient($h, $null, [Security.Authentication.SslProtocols]3072, $false)
        $cert = New-Object Security.Cryptography.X509Certificates.X509Certificate2($ss.RemoteCertificate)
        return $cert.Issuer
    } catch { return $null }
    finally { if ($c) { $c.Close() } }
}
function CountOk($list) {
    $m = SiteTestMany @($list | ForEach-Object { $_.Url }) $false
    return @($m.Values | Where-Object { $_ -and $_.Ok }).Count
}
# ======================================================================
#  ГЛУБОКОЕ ЛЕЧЕНИЕ САЙТА: сначала диагноз по слоям, потом точечное исправление
#  hosts → DNS (сравнение с DoH) → IPv6 → брандмауэр/IP → TLS (настоящее и нейтральное имя) → DPI или MTU
#  Каждое изменение пишется в журнал отката; то, что не помогло, возвращается назад.
# ======================================================================
# DNS-over-HTTPS: настоящий адрес сайта в обход DNS провайдера (сравнение с системным ответом выявляет подмену)
function DohA($h) {
    foreach ($u in @("https://1.1.1.1/dns-query?name=$h&type=A", "https://8.8.8.8/resolve?name=$h&type=A")) {
        try {
            $q = [Net.HttpWebRequest]::Create($u)
            $q.Accept = 'application/dns-json'; $q.Timeout = 4000; $q.ReadWriteTimeout = 4000
            if ($global:siteNoProxy) { $q.Proxy = $null }
            $rs = $q.GetResponse()
            $sr = New-Object IO.StreamReader($rs.GetResponseStream())
            $js = $sr.ReadToEnd(); $rs.Close()
            $o = $js | ConvertFrom-Json
            $ips = @($o.Answer | Where-Object { $_.type -eq 1 } | ForEach-Object { "$($_.data)" })
            return [pscustomobject]@{ Ok = $true; Ips = $ips }   # Ok и пустой список = такого домена действительно нет
        } catch {}
    }
    return [pscustomobject]@{ Ok = $false; Ips = @() }
}
# TLS-рукопожатие с конкретным адресом и именем (SNI).
# ok / alert = сервер ответил (путь работает); reset = соединение оборвали; timeout = ответ потерялся; tcp = порт не открылся
function TlsTo($ip, $sni, $ms = 4000) {
    $cl = New-Object Net.Sockets.TcpClient
    try {
        $iar = $cl.BeginConnect($ip, 443, $null, $null)
        if (-not $iar.AsyncWaitHandle.WaitOne($ms, $false)) { return 'tcp' }
        $cl.EndConnect($iar)
        $ns = $cl.GetStream(); $ns.ReadTimeout = $ms; $ns.WriteTimeout = $ms
        $cb = [Net.Security.RemoteCertificateValidationCallback]{ param($s1, $ce, $ch, $er) $true }
        $ssl = New-Object Net.Security.SslStream($ns, $false, $cb)
        $ssl.AuthenticateAsClient($sni, $null, [Security.Authentication.SslProtocols]3072, $false)
        $ssl.Close()
        return 'ok'
    } catch {
        $be = $_.Exception.GetBaseException()
        if ($be -is [Net.Sockets.SocketException]) {
            $sc = "$($be.SocketErrorCode)"
            if ($sc -eq 'TimedOut') { return 'timeout' }
            if ($sc -match 'ConnectionReset|ConnectionAborted') { return 'reset' }
            return 'tcp'
        }
        return 'alert'
    } finally { $cl.Close() }
}
# Наибольший пакет до конкретного адреса (0 = ICMP до него режется)
function PathMtuTo($ip) {
    $pg = New-Object Net.NetworkInformation.Ping
    $po = New-Object Net.NetworkInformation.PingOptions(64, $true)
    $pr = { param($sz) foreach ($q in 1, 2) { try { if ($pg.Send($ip, 1200, (New-Object byte[] $sz), $po).Status -eq 'Success') { return $true } } catch {} }; return $false }
    if (-not (& $pr 32)) { return 0 }
    if (& $pr 1472) { return 1500 }
    if (-not (& $pr 1000)) { return 0 }
    $lo = 1000; $hi = 1472
    while (($hi - $lo) -gt 2) { $mid = [int](($lo + $hi) / 2); if (& $pr $mid) { $lo = $mid } else { $hi = $mid } }
    return [math]::Max(1280, $lo + 28)
}
# Строки hosts, которые относятся именно к этому сайту (любые, не только блокирующие)
function HostsFor($h) {
    $base = $h -replace '^www\.', ''
    @(Get-Content $hp | Where-Object {
        $_ -and $_ -notmatch '^\s*#' -and @((($_ -replace '#.*$', '').Trim() -split '\s+') | Select-Object -Skip 1 | Where-Object { $_ -eq $base -or $_ -eq "www.$base" }).Count
    })
}
$global:hostsBacked = $false
function SiteHeal($f) {
    $s = $f.Url; $h = $f.Host; $st = $f.Err
    $diag = New-Object System.Collections.ArrayList
    $mk = { param($ok, $ms, $how, $iss, $tip) [pscustomobject]@{ Ok = [bool]$ok; Ms = $ms; How = $how; Issuer = $iss; Diag = (@($diag) -join '; '); Tip = $tip } }
    $retest = { $rt = SiteTest $s; if (-not $rt.Ok) { Start-Sleep -Milliseconds 600; $rt = SiteTest $s }; $rt }

    # --- 0. Кэш и часы ---
    ipconfig /flushdns | Out-Null
    if ($st -match 'Trust|Secure') { $sk = TimeSkew; if ($sk -and $sk -gt 90) { w32tm /resync /force | Out-Null; [void]$diag.Add("часы ПК расходились на $sk с") } }
    $r = & $retest
    if ($r.Ok) { return (& $mk $true $r.Ms 'сброс кэша DNS и синхронизация времени' $null '') }

    # --- 1. Файл hosts: запись именно для этого сайта ---
    $hl = @(HostsFor $h)
    if ($hl.Count) {
        [void]$diag.Add("в hosts задан адрес для $h")
        if (-not $global:hostsBacked) {
            $hb = Join-Path $work ("hosts_backup_{0}_sites.txt" -f $stamp)
            Copy-Item $hp $hb -Force; J @{ T = 'hosts'; B = $hb }; $global:hostsBacked = $true
        }
        (Get-Item $hp).Attributes = 'Normal'
        $new = @(Get-Content $hp | ForEach-Object { if ($hl -contains $_) { '# [YKYC отключено] ' + $_.Trim() } else { $_ } })
        [IO.File]::WriteAllLines($hp, $new, (New-Object Text.UTF8Encoding $false))
        ipconfig /flushdns | Out-Null
        $r = & $retest
        if ($r.Ok) { return (& $mk $true $r.Ms "закомментирована запись в hosts, которая уводила $h на другой адрес" $null '') }
    }

    # --- 2. DNS: ответ системы против DoH ---
    $sys = @(Resolve-DnsName $h -Type A -DnsOnly -QuickTimeout | Where-Object { $_.Type -eq 'A' } | ForEach-Object { "$($_.IPAddress)" })
    $doh = DohA $h
    if ($doh.Ok -and $doh.Ips.Count -eq 0 -and $sys.Count -eq 0) {
        [void]$diag.Add('у домена нет адреса ни в одном DNS')
        return (& $mk $false 0 '' $null "Домен $h не существует или не продлён: ни DNS провайдера, ни Cloudflare/Google не знают его адреса. Проверь, правильно ли записан адрес сайта.")
    }
    $sysReal = @($sys | Where-Object { -not (IsBogon $_) })
    $sysIp = $null
    foreach ($x in @($sysReal | Select-Object -First 2)) { if (TcpTest $x 443 2500) { $sysIp = $x; break } }
    $dohIp = $null
    foreach ($x in @($doh.Ips | Select-Object -First 3)) { if (TcpTest $x 443 2500) { $dohIp = $x; break } }
    $poison = ($doh.Ips.Count -gt 0) -and (($sysReal.Count -eq 0) -or ((-not $sysIp) -and $dohIp -and ($sys -notcontains $dohIp)))
    if ($poison) {
        $why = if ($sys.Count -eq 0) { 'DNS провайдера не отдаёт адрес сайта' }
               elseif ($sysReal.Count -eq 0) { "DNS отдаёт поддельный адрес ($($sys[0]))" }
               else { "DNS отдаёт нерабочий адрес ($($sys[0])), настоящий - $($doh.Ips[0])" }
        [void]$diag.Add($why)
        if (-not $inDomain) {
            foreach ($x in $ads) { DnsSet $x @('1.1.1.1', '8.8.8.8') }
            ipconfig /flushdns | Out-Null
            $r = & $retest
            if ($r.Ok) { return (& $mk $true $r.Ms "DNS переключён на Cloudflare/Google ($why)" $null '') }
            # провайдер перехватывает даже запросы к чужим DNS: шифрую их (Windows 11)
            if ([Environment]::OSVersion.Version.Build -ge 22000) {
                foreach ($pair in @(@('1.1.1.1', 'https://cloudflare-dns.com/dns-query'), @('8.8.8.8', 'https://dns.google/dns-query'))) {
                    if ((netsh dns show encryption server=$($pair[0]) | Out-String) -match 'dns-query') { continue }
                    if (-not (TcpTest $pair[0] 443 2000)) { continue }
                    J @{ T = 'doh'; S = $pair[0] }
                    netsh dns add encryption server=$($pair[0]) dohtemplate=$($pair[1]) autoupgrade=yes udpfallback=yes | Out-Null
                }
                ipconfig /flushdns | Out-Null; Start-Sleep -Seconds 1
                $r = & $retest
                if ($r.Ok) { return (& $mk $true $r.Ms "включён зашифрованный DNS (DoH): провайдер перехватывал DNS-запросы ($why)" $null '') }
            }
        }
    }

    # --- 3. IPv6: сайт отдаёт IPv6-адрес, а IPv6 у провайдера не работает ---
    $aaaa = @(Resolve-DnsName $h -Type AAAA -DnsOnly -QuickTimeout | Where-Object { $_.Type -eq 'AAAA' })
    if ($aaaa.Count -gt 0 -and -not (Test6)) {
        [void]$diag.Add('у сайта есть IPv6-адрес, а IPv6 у провайдера не работает')
        netsh interface ipv6 set prefixpolicy ::ffff:0:0/96 100 4 | Out-Null
        Start-Sleep -Milliseconds 500
        $r = & $retest
        if ($r.Ok) { J @{ T = 'pfx' }; return (& $mk $true $r.Ms 'приоритет IPv4 (IPv6 у провайдера не работает)' $null '') }
        netsh interface ipv6 set prefixpolicy ::ffff:0:0/96 35 4 | Out-Null
    }

    # --- 4. Порт 443 не открывается ни по одному адресу ---
    $ip = if ($sysIp) { $sysIp } else { $dohIp }
    if (-not $ip) {
        $cand = @(@($sysReal) + @($doh.Ips) | Where-Object { $_ } | Select-Object -Unique)
        # правило брандмауэра, блокирующее адрес сайта (остаток «блокировщиков», родительского контроля, чужих скриптов)
        $fwHit = @(Get-NetFirewallRule -Direction Outbound -Action Block -Enabled True | Where-Object {
            $ra = @(($_ | Get-NetFirewallAddressFilter).RemoteAddress); @($ra | Where-Object { $cand -contains $_ }).Count
        })
        if ($fwHit.Count) {
            [void]$diag.Add("адрес сайта заблокирован правилом брандмауэра «$($fwHit[0].DisplayName)»")
            foreach ($rule in $fwHit) { J @{ T = 'fwen'; N = $rule.Name }; Disable-NetFirewallRule -Name $rule.Name }
            Start-Sleep -Milliseconds 500
            $r = & $retest
            if ($r.Ok) { return (& $mk $true $r.Ms "отключено правило брандмауэра, блокировавшее $h" $null '') }
        }
        $pingOk = $false
        foreach ($x in @($cand | Select-Object -First 2)) { if ((PingTest $x 2).Loss -lt 100) { $pingOk = $true; break } }
        if ($pingOk) { [void]$diag.Add('сервер отвечает на ping, но порт 443 закрыт') } else { [void]$diag.Add('сервер не отвечает ни на ping, ни на порт 443') }
        return (& $mk $false 0 '' $null ("Сайт недоступен по сетевому адресу: либо он сейчас лежит, либо провайдер блокирует его IP. Открой его с телефона по мобильной сети: если там работает, это блокировка по IP - поможет только VPN (zapret и GoodbyeDPI от неё не спасают)." + $(if ($global:crimea) { ' В Крыму часть зарубежных сервисов сама закрывает доступ (санкционные ограничения).' } else { '' })))
    }

    # --- 5. TLS: настоящее имя сайта против нейтрального на том же адресе ---
    $tReal = TlsTo $ip $h
    if ($tReal -eq 'tcp') { Start-Sleep -Milliseconds 500; $tReal = TlsTo $ip $h }
    if ($tReal -in 'ok', 'alert') {
        [void]$diag.Add('соединение и шифрование до сайта работают, сбой выше: прокси, антивирус или сам сайт')
        $iss = $null
        if ($st -match 'Trust|Secure') { $iss = CertIssuer $h }
        return (& $mk $false 0 '' $iss '')
    }
    $tNeu = TlsTo $ip 'www.example.com'
    if ($tNeu -in 'ok', 'alert') {
        # путь до сервера чистый, обрывают только запрос с именем сайта
        [void]$diag.Add('провайдер обрывает соединение, когда видит имя сайта (блокировка DPI по SNI)')
        $zapOn = [bool](Get-Process -Name winws, goodbyedpi)
        $tip = if ($zapOn) { "Обход DPI запущен, но $h не обходится: добавь домен $($h -replace '^www\.', '') в его список доменов (у zapret-discord-youtube это lists/list-general.txt) и перезапусти, либо попробуй другой вариант запуска (general ALT…)." }
               else { 'Блокировка на стороне провайдера по имени сайта: настройками Windows это не лечится. Помогает обход DPI (zapret, GoodbyeDPI) или VPN.' }
        return (& $mk $false 0 '' $null $tip)
    }
    if ($tReal -eq 'timeout' -and $tNeu -eq 'timeout') {
        # соединение открывается, а ответ сервера (крупные пакеты с сертификатом) теряется: классическая «чёрная дыра» MTU
        [void]$diag.Add('соединение открывается, но крупные пакеты теряются (подозрение на MTU)')
        if ($mtuAds.Count) {
            $pm = PathMtuTo $ip
            $tries = if ($pm -ge 1280 -and $pm -lt 1500) { @($pm) } else { @(1400, 1360, 1280) }
            $oldM = @{}
            foreach ($x in $mtuAds) { $oldM[$x.Name] = (Get-NetIPInterface -InterfaceIndex $x.ifIndex -AddressFamily IPv4).NlMtu }
            foreach ($m in $tries) {
                $ch = $false
                foreach ($x in $mtuAds) { if ($oldM[$x.Name] -gt $m) { MtuSet $x.ifIndex $x.Name $m; $ch = $true } }
                if (-not $ch) { continue }
                Start-Sleep -Milliseconds 500
                if ((TlsTo $ip $h) -in 'ok', 'alert') {
                    $r = & $retest
                    if ($r.Ok) { return (& $mk $true $r.Ms ("MTU снижен до {0} ({1})" -f $m, $(if ($tries.Count -eq 1) { 'замер пути до сайта' } else { 'подбор: крупные пакеты терялись по пути' })) $null '') }
                }
            }
            foreach ($x in $mtuAds) { MtuSet $x.ifIndex $x.Name $oldM[$x.Name] }
            [void]$diag.Add('снижение MTU не помогло')
        }
        return (& $mk $false 0 '' $null 'Ответы сервера теряются даже при уменьшенном размере пакета: похоже, провайдер «глушит» адрес сайта (блокировка по IP). Проверь с мобильной сети; помогает VPN.')
    }
    [void]$diag.Add('соединение с сервером обрывается при любом имени (блокировка по IP или защита сайта)')
    return (& $mk $false 0 '' $null 'Соединение с адресом сайта обрывается сразу: блокировка по IP у провайдера или сайт сам отсекает твою сеть. Проверь с мобильной сети; помогает VPN.')
}

$failed = @()
$siteSw = [Diagnostics.Stopwatch]::StartNew()
Busy ("Открываю {0} сайтов одновременно..." -f @($sites).Count)
$siteRes = SiteTestMany $sites
BusyEnd
foreach ($s in $sites) {
    $h = ([uri]$s).Host
    $r = $siteRes[$s]
    if ($r.Ok) { $okSites++; Pass ("{0,-24} HTTP {1}  ({2} мс)" -f $h, $r.Code, $r.Ms); continue }
    $st = "$($r.Err)"
    $causeTxt = if ($st -match 'NameResolution') { 'DNS не разрешил адрес' }
                elseif ($st -match 'Trust|Secure') { 'ошибка SSL/сертификата' }
                elseif ($st -match 'Timeout') { 'таймаут' }
                elseif ($st -match 'Connect') { 'соединение отклонено/сброшено' }
                else { $st }
    $failed += [pscustomobject]@{ Url = $s; Host = $h; Err = $st; Cause = $causeTxt }
    Warn "$h не открылся: $causeTxt (разберусь после проверки остальных)"
}
Info ("Проверка сайтов заняла {0:N1} с" -f ($siteSw.ElapsedMilliseconds / 1000))

$globalHow = ''
$didReset = $false
if ($failed.Count -gt 0) {
    # Прежде чем лечить сеть, убеждаемся, что это не короткий сбой связи (провайдер «мигнул» на секунду во время проверки)
    Busy 'Перепроверяю сайты, которые не открылись...'
    [void](WaitNet 25); Start-Sleep -Milliseconds 800
    $stillBad = @()
    $reRes = SiteTestMany @($failed | ForEach-Object { $_.Url })
    foreach ($f in $failed) {
        $rr = $reRes[$f.Url]
        if ($rr.Ok) { $okSites++; Pass ("{0,-24} открылся при повторной проверке ({1} мс)" -f $f.Host, $rr.Ms) } else { $stillBad += $f }
    }
    BusyEnd
    $failed = @($stillBad)
}
if ($failed.Count -gt 0) {
    # Если не открывается больше половины сайтов, причина общая: лечим сеть, а не каждый сайт отдельно
    if ($failed.Count -ge [math]::Ceiling($sites.Count / 2)) {
        Problem "Не открывается большинство сайтов ($($failed.Count) из $($sites.Count)): проблема общая, лечу сеть целиком"
        # Диагноз по слоям (роутер → интернет по IP → DNS → сайты): от него зависит, с какого способа начинать
        $gwOk = (-not $gw) -or ((PingTest $gw 2).Loss -lt 100) -or (TcpTest $gw 80 1500) -or (TcpTest $gw 53 1500)
        $ipOk = ((PingTest '1.1.1.1' 2).Loss -lt 100) -or (TcpTest '1.1.1.1' 443 2000) -or (TcpTest '8.8.8.8' 443 2000) -or (TcpTest '77.88.8.8' 443 2000)
        $dnsOk = [bool](Resolve-DnsName 'www.google.com' -Type A -DnsOnly -QuickTimeout) -or [bool](Resolve-DnsName 'ya.ru' -Type A -DnsOnly -QuickTimeout)
        $gKey = if (-not $gwOk) { 'gw' } elseif (-not $ipOk) { 'ip' } elseif (-not $dnsOk) { 'dns' } else { 'web' }
        $gTxt = @{
            gw  = 'роутер не отвечает: сбой между ПК и роутером (адаптер, кабель, Wi-Fi, адрес)'
            ip  = 'роутер отвечает, но интернет по IP недоступен: сбой в роутере, у провайдера или в сетевом стеке'
            dns = 'интернет по IP работает, а DNS нет: сайты не находят адреса'
            web = 'интернет и DNS работают, ломается само открытие сайтов (IPv6, MTU, кэш, прокси)'
        }[$gKey]
        Info "Диагноз: $gTxt"
        $sample = @($failed | Select-Object -First 3)
        $oldMtu = @{}
        foreach ($x in $mtuAds) { $oldMtu[$x.Name] = (Get-NetIPInterface -InterfaceIndex $x.ifIndex -AddressFamily IPv4).NlMtu }
        $gm = 1400
        if (($mtu -is [int]) -and $mtu -ge 1280 -and $mtu -lt 1400) { $gm = [int]$mtu }   # замер пути из шага MTU точнее фиксированного значения
        $gAll = @{
            flush   = @{ N = 'сброс кэша DNS и синхронизация времени'; A = { ipconfig /flushdns | Out-Null; $sk = TimeSkew; if ($sk -and $sk -gt 90) { w32tm /resync /force | Out-Null } } }
            dns     = @{ N = 'переключение DNS на публичные серверы'; Skip = $inDomain; A = { foreach ($x in $ads) { DnsSet $x @('1.1.1.1', '8.8.8.8') }; ipconfig /flushdns | Out-Null } }
            v4      = @{ N = 'приоритет IPv4 над IPv6'; A = { netsh interface ipv6 set prefixpolicy ::ffff:0:0/96 100 4 | Out-Null; J @{ T = 'pfx' } }; Undo = { netsh interface ipv6 set prefixpolicy ::ffff:0:0/96 35 4 | Out-Null } }
            mtu     = @{ N = "снижение MTU до $gm"; Skip = ($mtuAds.Count -eq 0); A = { foreach ($x in $mtuAds) { if ($oldMtu[$x.Name] -gt $gm) { MtuSet $x.ifIndex $x.Name $gm } } }; Undo = { foreach ($x in $mtuAds) { MtuSet $x.ifIndex $x.Name $oldMtu[$x.Name] } } }
            renew   = @{ N = 'сброс ARP-кэша и обновление адреса (DHCP)'; A = { arp -d * | Out-Null; netsh int ip delete arpcache | Out-Null; foreach ($x in $ads) { ipconfig /renew "$($x.Name)" | Out-Null }; [void](WaitNet 15) } }
            restart = @{ N = 'перезапуск сетевого адаптера'; A = { foreach ($x in $ads) { Restart-NetAdapter -Name $x.Name -Confirm:$false }; Start-Sleep -Seconds 6; [void](WaitNet 25); [void](VpnWait 30) } }
            reset   = @{ N = 'полный сброс Winsock и TCP/IP (нужна перезагрузка)'; Reboot = $true; A = { netsh winsock reset | Out-Null; netsh int ip reset | Out-Null; $global:needReboot = $true } }
        }
        $order = switch ($gKey) {
            'gw'    { 'renew', 'restart', 'flush', 'reset' }
            'ip'    { 'renew', 'restart', 'flush', 'v4', 'mtu', 'reset' }
            'dns'   { 'flush', 'dns', 'renew', 'restart', 'reset' }
            default { 'flush', 'v4', 'mtu', 'dns', 'renew', 'restart', 'reset' }
        }
        $gLadder = @($order | ForEach-Object { $gAll[$_] })
        foreach ($g in $gLadder) {
            if ($g.Skip) { continue }
            Info "Пробую: $($g.N)..."
            try { & $g.A | Out-Null } catch { Dbg "ошибка этапа '$($g.N)': $($_.Exception.Message)" }
            if ($g.Reboot) { $didReset = $true; break }
            Spin 'Проверяю сайты...' 3
            # успех = открылось большинство пробных сайтов (один капризный сайт не должен тянуть лечение дальше)
            if ((CountOk $sample) -ge [math]::Max(1, $sample.Count - 1)) { $globalHow = $g.N; break }
            if ($g.Undo) { try { & $g.Undo | Out-Null } catch {} }
        }
        if ($globalHow) { Fixed "Сайты снова открываются после: $globalHow" }
        else {
            FixFail 'Общая проблема с открытием сайтов не устранена'
            $tip2 = if ($gKey -eq 'gw') { 'Роутер не отвечает: проверь кабель или подключение к Wi-Fi, перезагрузи роутер (выключи на 30 секунд). Если не поможет - обнови драйвер сетевого адаптера.' }
                    elseif ($didReset) { 'Выполнен сброс сетевого стека: перезагрузи ПК и запусти скрипт ещё раз. Если не поможет - перезагрузи роутер, проверь антивирус/фаервол.' }
                    elseif ($gKey -eq 'ip') { 'Роутер работает, а интернета за ним нет: перезагрузи роутер; если не поможет, проверь баланс и аварии у провайдера.' }
                    else { 'Перезагрузи роутер, отключи VPN/прокси и сторонний антивирус на время проверки; если не поможет - свяжись с провайдером.' }
            [void]$global:manual.Add(@('Большинство сайтов не открывается', $tip2))
        }
    }
    $r0m = @{}
    if ($globalHow -or $didReset) { $r0m = SiteTestMany @($failed | ForEach-Object { $_.Url }) $false }
    foreach ($f in $failed) {
        $r0 = $r0m[$f.Url]
        if ($r0 -and $r0.Ok) { $okSites++; Pass ("{0,-24} открылся при повторной проверке ({1} мс)" -f $f.Host, $r0.Ms); continue }
        Problem "$($f.Host) не открывается: $($f.Cause)"
        $res = SiteHeal $f
        if ($res.Ok) {
            $okSites++; Fixed "$($f.Host) открывается: $($res.How) ($($res.Ms) мс)"
            if ($res.Diag) { Dbg "диагноз $($f.Host): $($res.Diag)" }
            continue
        }
        if ($res.Diag) { Info "Диагноз ($($f.Host)): $($res.Diag)" }
        $tip = if ($f.Err -match 'NameResolution') { 'Адрес не резолвится даже через публичные DNS: сайт, скорее всего, недоступен сам. Проверь его с телефона по мобильной сети.' }
               elseif ($f.Err -match 'Trust|Secure') {
                   $t3 = 'Проверь антивирус (сканирование HTTPS), дату и время; возможна подмена сертификата провайдером.'
                   if ($res.Issuer) {
                       $t3 += " Сертификат сайта выдан: $($res.Issuer)."
                       if ($res.Issuer -match 'Kaspersky|ESET|Avast|AVG|Bitdefender|Dr\.Web|Norton|McAfee|Fortinet|Zscaler|Sophos') { $t3 += ' Это перехват HTTPS антивирусом или прокси: отключи в нём проверку HTTPS.' }
                   }
                   $t3
               }
               else { ('Похоже, сайт недоступен сам или блокируется по IP на стороне провайдера: проверь его с телефона по мобильной сети и в другом браузере.' + $(if ($global:crimea) { ' В Крыму часть зарубежных сервисов сама ограничивает доступ (санкционные ограничения): настройками ПК это не лечится.' } else { '' })) }
        if ($res.Tip) { $tip = $res.Tip }
        FixFail "$($f.Host) по-прежнему недоступен"
        [void]$global:manual.Add(@("$($f.Host) не открывается: $($f.Cause)", $tip))
    }
}
# ---------------------------------------------------------------- 25. ДОСТУПНОСТЬ DISCORD И ROBLOX
Step 'Доступность Discord и Roblox: блокировки и фильтрация (DPI)'
$global:svcLine = ''; $global:svcCol = 'Green'
$tlsMs = 4000
if ($global:crimea -or $prof.Mobile) { $tlsMs = 6000 }   # длинный путь до материка и мобильная сеть: даём больше времени
$tlsText = @{
    ok   = 'доступен'
    dns  = 'DNS не отдаёт адрес'
    fake = 'DNS подменяет адрес на локальный'
    tcp  = 'адрес или порт закрыт (TCP не проходит)'
    cert = 'подмена сертификата (страница провайдера)'
    dpi  = 'соединение обрывается при TLS (фильтр по имени сайта, DPI)'
}
if ($global:vpnFull) { Info 'Активен VPN: проверка идёт через туннель, а не через твоего провайдера.' }
Busy 'Проверяю контрольные сайты...'
$tlsRu = TlsProbeR 'ya.ru' $tlsMs
$tlsFr = TlsProbeR 'www.cloudflare.com' $tlsMs
BusyEnd
$ruOk = ((TlsClass $tlsRu) -eq 'ok')
$frOk = ((TlsClass $tlsFr) -eq 'ok')
if (-not $ruOk -and -not $frOk) {
    Advice 'Не открываются ни российские, ни зарубежные контрольные сайты: проверить доступность Discord и Roblox нельзя' 'Сначала восстанови связь с интернетом (см. результаты шагов выше), потом запусти скрипт ещё раз.'
}
else {
    if ($ruOk -and -not $frOk) {
        Advice 'Зарубежные сайты недоступны, российские работают' 'Похоже на режим «белых списков» (ограничения оператора, чаще всего в мобильном интернете) или жёсткую фильтрацию зарубежного трафика. Это вне ПК: попробуй другой канал (проводной интернет, другой оператор) или дождись снятия ограничений.'
    }
    $svcParts = @()
    foreach ($tsv in @(@('Discord', @('discord.com', 'gateway.discord.gg', 'cdn.discordapp.com')), @('Roblox', @('www.roblox.com', 'apis.roblox.com', 'setup.rbxcdn.com')))) {
        $tBad = @()
        foreach ($th in $tsv[1]) {
            Busy "Проверяю $th ..."
            $tr = TlsProbeR $th $tlsMs
            BusyEnd
            $tcls = TlsClass $tr
            if ($tcls -eq 'ok') { Ok ("{0,-26} доступен за {1} мс" -f $th, $tr.Ms) }
            else { Warn ("{0,-26} {1}" -f $th, $tlsText[$tcls]); $tBad += $tcls }
        }
        if ($tBad.Count -eq 0) { Pass ("{0}: сайт, API и CDN доступны" -f $tsv[0]); $svcParts += ("{0}: доступен" -f $tsv[0]) }
        else {
            $svcParts += ("{0}: закрыт или фильтруется" -f $tsv[0]); $global:svcCol = 'Yellow'
            if ($frOk) {
                $tTip = 'Настройками ПК это не лечится: ограничение стоит на стороне провайдера.'
                if (@($tBad | Where-Object { $_ -in @('dns', 'fake') }).Count -gt 0) { $tTip = 'DNS провайдера отвечает неверно: помогает шифрованный DNS (DoH, скрипт включает его в шаге про DNS, если порт 443 доступен). ' + $tTip }
                if (@($tBad | Where-Object { $_ -in @('dpi', 'cert', 'tcp') }).Count -gt 0) { $tTip += ' Остаётся обход блокировок на свой выбор и риск (VPN или средство обхода DPI): правила в России меняются, оцени последствия сам.' }
                Advice ("{0} закрыт или фильтруется провайдером ({1} из {2} адресов не открылись)" -f $tsv[0], $tBad.Count, @($tsv[1]).Count) $tTip
            }
        }
    }
    $global:svcLine = ($svcParts -join '  ·  ')
    Info 'Голос Discord (UDP) и игровой трафик Roblox этим тестом не проверяются: сайт может открываться, а голос или игра нет.'
}
# ======================================================================
#  ИТОГ
# ======================================================================
StepSummary
Nest 'дело закрыто: всё проверено, можно пить кофе' 'done'
$vpnNow = $null; $vpnState = ''
if (@($global:vpnKeep).Count -gt 0) {
    [void](VpnWait 25)
    $vpnNow = VpnScan
    if ($vpnNow.List.Count -ge @($global:vpnKeep).Count) { $vpnState = 'работает' }
    else {
        $vpnState = 'отключился во время проверки'
        [void]$global:manual.Add(@('VPN отключился во время проверки', 'Часть шагов перезапускает сетевые адаптеры. Переподключи VPN; если он не поднимается сам, включи в клиенте автоподключение.'))
    }
}
$unresolved = $global:manual.Count
$healthBefore = [math]::Max(0, 100 - 7 * $global:found)
$healthAfter  = [math]::Max(0, 100 - 7 * $unresolved)
$boxCol = if ($unresolved -eq 0) { 'Green' } else { 'Yellow' }
$ref = '1.1.1.1'
Write-Host ''
BoxTop $boxCol
$grade = if ($unresolved -eq 0) { @(' ВСЁ В ПОРЯДКЕ ', 'Black', 'Green') } elseif ($unresolved -le 2) { @(' ПОЧТИ ГОТОВО ', 'Black', 'Yellow') } else { @(' ТРЕБУЕТ ВНИМАНИЯ ', 'Green', 'Red') }
$lt = ' YKYC NESTA '; $lt2 = '  ИТОГОВЫЙ ОТЧЁТ'
BoxMulti @(@($lt, 'Black', 'Green'), @($lt2, 'Green'), @((' ' * [math]::Max(1, 82 - $lt.Length - $lt2.Length - $grade[0].Length)), 'Green'), @($grade[0], $grade[1], $grade[2])) $boxCol
BoxRow ('─' * 82) 'DarkGreen' $boxCol
$hcB = HealthCol $healthBefore; $hcA = HealthCol $healthAfter
$fB = [int]($healthBefore * 16 / 100); $fA = [int]($healthAfter * 16 / 100)
BoxMulti @(@('Здоровье сети   ', 'DarkGreen'), @(('█' * $fB), $hcB), @(('░' * (16 - $fB)), 'DarkGreen'), @((' {0,3}%' -f $healthBefore), $hcB), @('   →   ', 'DarkGreen'), @(('█' * $fA), $hcA), @(('░' * (16 - $fA)), 'DarkGreen'), @((' {0,3}%' -f $healthAfter), $hcA)) $boxCol
BoxRow '' 'Green' $boxCol
BoxSection 'ГЛАВНЫЙ ВЫВОД' $boxCol
$concl = @()
if ($global:found -eq 0) { $concl += 'Проблем в настройках ПК и сети не найдено.' }
elseif ($unresolved -eq 0) { $concl += "Найдено проблем: $($global:found), все исправлены автоматически." }
else { $concl += "Найдено проблем: $($global:found), исправлено: $($global:fixed), осталось: $unresolved." }
if ($tuneRolledBack) { $concl += 'Оптимизации ухудшали связь и были автоматически откачены: исправления остались, твики нет.' }
elseif ($global:found -eq 0 -and $okSites -lt $sites.Count) { $concl += 'Часть сайтов не открывается, хотя ПК в порядке: причина на стороне сайтов, провайдера или роутера.' }
if ($global:needReboot) { $concl += 'Для полного эффекта перезагрузи ПК.' }
foreach ($cl in $concl) { BoxText ('► ' + $cl) 'Green' $boxCol }
BoxRow '' 'Green' $boxCol
BoxSection 'ЧТО СДЕЛАНО' $boxCol
KRow 'Проверок' $global:checks 'Green' $boxCol
KRow 'Найдено проблем' $global:found $(if ($global:found) { 'Yellow' } else { 'Green' }) $boxCol
KRow 'Исправлено' $global:fixed 'Green' $boxCol
KRow 'Нужно вручную' $unresolved $(if ($unresolved) { 'Red' } else { 'Green' }) $boxCol
KRow 'Оптимизаций' ("{0}{1}" -f $global:opts, $(if ($tuneRolledBack) { '  (откачены стражем)' } else { '' })) 'Green' $boxCol
BoxRow '' 'Green' $boxCol
BoxSection 'СЕТЬ' $boxCol
KRow 'Провайдер' $ispName 'Green' $boxCol
KRow 'Профиль' $prof.Name 'Green' $boxCol
if ($prof.Mobile) { KRow 'Тип интернета' $(if ($global:hotspot) { 'мобильный (раздача с телефона)' } else { 'мобильный (4G/5G)' }) 'Green' $boxCol }
if ($global:crimea) { KRow 'Режим' 'Крым: пинг, перебои, ограничения' 'Green' $boxCol }
if ($global:svcLine) { KRow 'Discord / Roblox' $global:svcLine $global:svcCol $boxCol }
KRow 'DNS' $dnsUsed 'Green' $boxCol
KRow 'MTU' $mtu 'Green' $boxCol
if ($global:autoMtu) { KRow 'Авто-MTU' $global:autoMtu $(if ($global:autoMtu -like 'включён*') { 'Green' } else { 'Yellow' }) $boxCol }
KRow 'VPN' $vpnInfo 'Green' $boxCol
if ($global:dualLine) { KRow 'YKYCLIFY BETA' $global:dualLine $(if ($global:dualLine -like 'основной*') { 'Green' } else { 'Green' }) $boxCol }
if ($global:natLine) { KRow 'NAT' $global:natLine $global:natCol $boxCol }
if ($global:gameMode) { KRow 'Игровой режим' $global:gameMode $(if ($global:gameMode -eq 'включён') { 'Green' } else { 'Green' }) $boxCol }
if ($vpnState) { KRow 'Состояние VPN' $vpnState $(if ($vpnState -eq 'работает') { 'Green' } else { 'Yellow' }) $boxCol }
if ($vpnNow -and $vpnNow.List.Count -and $stabAfter.GwAvg -ge 0 -and $stabAfter.Avg -ge 0) { KRow 'Роутер / VPN' ('{0} мс до роутера  |  {1} мс через туннель' -f $stabAfter.GwAvg, $stabAfter.Avg) 'Green' $boxCol }
BoxRow '' 'Green' $boxCol
BoxSection 'БЫЛО  →  СТАЛО' $boxCol
MRow 'Пинг 1.1.1.1' ($before[$ref].Avg) ($after[$ref].Avg) 'мс' $true $boxCol
MRow 'Потери' ($before[$ref].Loss) ($after[$ref].Loss) '%' $true $boxCol
MRow 'Джиттер' ($before[$ref].Jitter) ($after[$ref].Jitter) 'мс' $true $boxCol
MRow 'Скорость' $speedBefore $speedAfter 'Мбит/с' $false $boxCol
if ($prof.Mobile) { KRow 'Скорость 4G' 'между замерами плавает на ±30% и больше: это норма сотовой сети' 'DarkGreen' $boxCol }
MRow 'Оценка из 100' ($stabBefore.Score) ($stabAfter.Score) '' $false $boxCol
MRow 'Задержка p95' ($stabBefore.P95) ($stabAfter.P95) 'мс' $true $boxCol
KRow 'Фон. канал' ("↓ {0} / ↑ {1} Мбит/с" -f $bgRx, $bgTx) 'Green' $boxCol
BoxRow '' 'Green' $boxCol
BoxSection 'САЙТЫ' $boxCol
KRow 'Открываются' ("{0} из {1}" -f $okSites, $sites.Count) $(if ($okSites -eq $sites.Count) { 'Green' } else { 'Yellow' }) $boxCol
if ($wifiBefore -and $wifiAfter) {
    BoxRow '' 'Green' $boxCol
    BoxSection 'WI-FI' $boxCol
    KRow 'Сеть' ('{0}  ({1} ГГц, канал {2}, {3})' -f $wifiAfter.Ssid, $wifiAfter.Band, $wifiAfter.Channel, $wifiAfter.Radio) 'Green' $boxCol
    MRow 'Сигнал' ($wifiBefore.Signal) ($wifiAfter.Signal) '%' $false $boxCol
    if (-not $prof.Mobile) { MRow 'Линк приём' ($wifiBefore.Rx) ($wifiAfter.Rx) 'Мбит/с' $false $boxCol }
}
BoxBot $boxCol

if ($global:fixLog.Count -gt 0) {
    Write-Host ''
    BoxTop 'Green'
    BoxSection 'ИСПРАВЛЕНО АВТОМАТИЧЕСКИ' 'Green'
    BoxRow ('─' * 82) 'DarkGreen' 'Green'
    foreach ($f in $global:fixLog) {
        BoxText ('▲ ' + $f[0]) 'Yellow' 'Green'
        BoxText ('● ' + $f[1]) 'Green' 'Green'
        BoxRow '' 'Green' 'Green'
    }
    BoxBot 'Green'
}
if ($global:manual.Count -gt 0) {
    Write-Host ''
    BoxTop 'Yellow'
    BoxSection 'ТРЕБУЕТ ТВОЕГО ВНИМАНИЯ  (скрипт не может исправить сам)' 'Yellow'
    BoxRow ('─' * 82) 'DarkGreen' 'Yellow'
    foreach ($m in $global:manual) {
        BoxText ('▲ ' + $m[0]) 'Yellow' 'Yellow'
        BoxText ('► ' + $m[1]) 'DarkGreen' 'Yellow'
        BoxRow '' 'Green' 'Yellow'
    }
    BoxBot 'Yellow'
}

Write-Host ''
Write-Host "   Отчёт:  $log" -ForegroundColor DarkGreen
Write-Host "   Бэкап:  $backup" -ForegroundColor DarkGreen
if ($global:undo.Count -gt 0) { Write-Host ("   Изменений в журнале: {0}. Полный откат: запусти YKYC_NESTA.bat undo" -f $global:undo.Count) -ForegroundColor DarkGreen }
else { Write-Host '   Системные настройки не менялись: откат не нужен.' -ForegroundColor DarkGreen }
Write-Host ''
if ($global:needReboot) {
    Write-Host '   ВАЖНО: часть исправлений (сброс стека, IPv6, PMTU) вступит в силу только после перезагрузки.' -ForegroundColor Yellow
    Write-Host ''
    $ans = Read-Host '   Перезагрузить ПК сейчас? (y/n)'
    if ($ans -match '^(y|д)') {
        Write-Host '   Перезагрузка через 5 секунд...' -ForegroundColor Green
        shutdown /r /t 5
        return
    }
} else {
    Write-Host '   Перезагрузка не требуется.' -ForegroundColor Green
}
Write-Host ''
Write-Host ('  ' + ('═' * 86)) -ForegroundColor DarkGreen
Write-Host '   YKYC NESTA  ♦  - Nest: спасибо за доверие использования моей оптимизации Double R' -ForegroundColor Green
Write-Host ''
