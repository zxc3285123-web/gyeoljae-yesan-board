# Board notebook helper
# Run on the school notebook. Enter the connection code shown on the iPad board.
# Commands arrive through ntfy.sh relay topics derived from the code.
# Anyone who knows the code can send commands, so keep it secret.

[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$ErrorActionPreference = 'SilentlyContinue'

$configPath = Join-Path $PSScriptRoot 'board-helper-code.txt'
$code = ''
if (Test-Path $configPath) { $code = (Get-Content $configPath -Raw).Trim() }
if (-not $code) {
  $code = (Read-Host 'Enter the connection code from the board').Trim().ToLower()
  Set-Content -Path $configPath -Value $code -Encoding ASCII
}
$cmdTopic = "board-$code-cmd"
$ackTopic = "board-$code-ack"

function Send-Ack($id, $ok, $msg) {
  $body = @{ type = 'ack'; id = $id; ok = [bool]$ok; msg = $msg } | ConvertTo-Json -Compress
  try { Invoke-RestMethod -Uri "https://ntfy.sh/$ackTopic" -Method Post -Body $body -TimeoutSec 10 | Out-Null } catch {}
}
function Send-Hello {
  $body = @{ type = 'hello' } | ConvertTo-Json -Compress
  try { Invoke-RestMethod -Uri "https://ntfy.sh/$ackTopic" -Method Post -Body $body -TimeoutSec 10 | Out-Null } catch {}
}

Add-Type -AssemblyName System.Windows.Forms
function Send-Key($key) { [System.Windows.Forms.SendKeys]::SendWait($key) }

function Invoke-Cmd($cmd, $arg) {
  switch ($cmd) {
    'ytmusic'   { Start-Process 'https://music.youtube.com'; return 'YouTube Music opened.' }
    'playpause' { Send-Key '{MEDIA_PLAY_PAUSE}'; return 'Play/Pause sent.' }
    'next'      { Send-Key '{MEDIA_NEXT_TRACK}'; return 'Next track.' }
    'prev'      { Send-Key '{MEDIA_PREV_TRACK}'; return 'Previous track.' }
    'volup'     { Send-Key '{VOLUME_UP}'; Send-Key '{VOLUME_UP}'; return 'Volume up.' }
    'voldown'   { Send-Key '{VOLUME_DOWN}'; Send-Key '{VOLUME_DOWN}'; return 'Volume down.' }
    'mute'      { Send-Key '{VOLUME_MUTE}'; return 'Mute toggled.' }
    'neis'      { Start-Process 'https://www.neis.go.kr'; return 'NEIS opened.' }
    'edufine'   { Start-Process 'https://klef.goe.go.kr'; return 'Edufine opened.' }
    'chrome'    { Start-Process 'chrome'; return 'Chrome opened.' }
    'hwp' {
      $paths = @(
        "$env:ProgramFiles\HNC\Office*\HOffice*\Bin\Hwp.exe",
        "${env:ProgramFiles(x86)}\HNC\Office*\HOffice*\Bin\Hwp.exe",
        "$env:ProgramFiles\Hnc\Office*\HOffice*\Bin\Hwp.exe"
      )
      foreach ($p in $paths) {
        $found = Get-ChildItem $p -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($found) { Start-Process $found.FullName; return 'Hangul opened.' }
      }
      Start-Process 'hwp'; return 'Hangul launch requested.'
    }
    'folder' {
      if ($arg -and (Test-Path $arg)) { Start-Process explorer.exe $arg; return 'Folder opened.' }
      return 'Folder not found: ' + $arg
    }
    'monitoroff' {
      Add-Type -Name Win32 -Namespace Native -MemberDefinition '[DllImport("user32.dll")] public static extern int SendMessage(int hWnd, int hMsg, int wParam, int lParam);'
      [Native.Win32]::SendMessage(0xFFFF, 0x0112, 0xF170, 2) | Out-Null
      return 'Monitor off. Move the mouse to wake.'
    }
    'lock' {
      rundll32.exe user32.dll,LockWorkStation
      return 'Screen locked.'
    }
    default { return 'Unknown command: ' + $cmd }
  }
}

Write-Host ''
Write-Host 'Board helper is running. Keep this window open.' -ForegroundColor Green
Write-Host "Connection code: $code"
Write-Host 'Close this window to stop.'
Write-Host ''
Send-Hello

$seen = @{}
$since = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
while ($true) {
  try {
    $url = "https://ntfy.sh/$cmdTopic/json?poll=1&since=$since"
    $resp = Invoke-WebRequest -Uri $url -TimeoutSec 20 -UseBasicParsing
    foreach ($line in ($resp.Content -split "`n")) {
      if (-not $line.Trim()) { continue }
      $m = $line | ConvertFrom-Json
      if ($m.event -ne 'message') { continue }
      if ($seen.ContainsKey($m.id)) { continue }
      $seen[$m.id] = $true
      $p = $m.message | ConvertFrom-Json
      # Ignore commands older than 60 seconds (stale backlog on restart)
      if ($p.ts -and (([DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds() - $p.ts) -gt 60000)) { continue }
      Write-Host ("Command: " + $p.cmd + " " + $p.arg)
      $msg = Invoke-Cmd $p.cmd $p.arg
      Send-Ack $p.id $true $msg
    }
    $since = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds() - 5
  } catch {
    Write-Host 'Connection problem. Retrying in 10 seconds...'
    Start-Sleep -Seconds 10
  }
  Start-Sleep -Seconds 2
}
