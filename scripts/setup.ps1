$ErrorActionPreference = "Stop"
$root = "$env:RUNNER_TEMP\mt5"; New-Item -ItemType Directory -Force $root | Out-Null
$setup = "$root\mt5setup.exe"
Invoke-WebRequest "https://download.mql5.com/cdn/web/metaquotes.software.corp/mt5/mt5setup.exe" -OutFile $setup
Start-Process $setup -ArgumentList "/auto" -Wait

$term = Get-ChildItem "C:\Program Files" -Filter terminal64.exe -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $term) { throw "terminal64.exe bulunamadi" }
$dir = $term.Directory.FullName

New-Item -ItemType Directory -Force "$dir\MQL5\Experts" | Out-Null
Copy-Item "BreakoutBot.mq5" "$dir\MQL5\Experts\BreakoutBot.mq5" -Force

Start-Process (Join-Path $dir "metaeditor64.exe") -ArgumentList "/compile:`"$dir\MQL5\Experts\BreakoutBot.mq5`"" -Wait
if (-not (Test-Path "$dir\MQL5\Experts\BreakoutBot.ex5")) { throw "derleme basarisiz" }

@"
[Common]
Login=$env:MT5_LOGIN
Password=$env:MT5_PASSWORD
Server=$env:MT5_SERVER
ProxyEnable=0
CertInstall=1

[Experts]
Enabled=1
AllowLiveTrading=1
AllowDllImport=1
Account=0
Profile=0

[StartUp]
Expert=BreakoutBot
Symbol=XAUUSD
Period=M30
"@ | Set-Content "$dir\terminal.ini" -Encoding ASCII

Start-Process (Join-Path $dir "terminal64.exe") -ArgumentList "/portable /config:`"$dir\terminal.ini`""
Start-Sleep -Seconds 19800
Get-Content "$dir\MQL5\Logs\*.log" -Tail 40
Get-Process terminal64 -ErrorAction SilentlyContinue | Stop-Process -Force
