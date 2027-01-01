$ErrorActionPreference = 'Continue'
$Repo   = 'https://raw.githubusercontent.com/locel-om/pc-agent/main/commands.json'
$Topic  = 'pally-om-pc-7q4m2z9x'
$Ntfy   = "https://ntfy.sh/$Topic"
$StateF = Join-Path $env:USERPROFILE 'pally_pc_done.txt'
$IntervalMs = 400
$done = @()
if (Test-Path $StateF) { $done = Get-Content $StateF -ErrorAction SilentlyContinue }

Add-Type -AssemblyName System.Windows.Forms, System.Drawing, System.Windows

function Post($title, $msg) {
  try {
    $bytes = [Text.Encoding]::UTF8.GetBytes($msg)
    Invoke-RestMethod -Uri $Ntfy -Method Post -Body $bytes -ContentType 'text/plain; charset=utf-8' -Headers @{ Title = $title } -TimeoutSec 10 | Out-Null
  } catch { }
}

function Shot($path) {
  $b = [Windows.Forms.Screen]::PrimaryScreen.Bounds
  $bmp = New-Object Drawing.Bitmap $b.Width, $b.Height
  $g = [Drawing.Graphics]::FromImage($bmp)
  $g.CopyFromScreen($b.Location, [Drawing.Point]::Empty, $b.Size)
  $bmp.Save($path, [Drawing.Imaging.ImageFormat]::Png)
  $g.Dispose(); $bmp.Dispose()
}

function SendFile($path, $name, $title) {
  try {
    Invoke-RestMethod -Uri $Ntfy -Method Put -InFile $path -Headers @{ Filename = $name; Title = $title } -TimeoutSec 20 | Out-Null
  } catch { }
}

Post 'pc-agent' 'PC agent started on this computer.'

while ($true) {
  try {
    $ts = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
    $raw = Invoke-RestMethod -Uri "$Repo`?t=$ts" -UseBasicParsing -TimeoutSec 5
  } catch { Start-Sleep -Milliseconds $IntervalMs; continue }

  foreach ($c in $raw.commands) {
    if (-not $c.id) { continue }
    if ($done -contains $c.id) { continue }

    $out = ''
    try {
      switch ($c.action) {
        'shell' {
          $tmp = [IO.Path]::GetTempFileName()
          $p = Start-Process -FilePath 'powershell.exe' -ArgumentList @('-NoProfile','-Command',$c.args.cmd) -NoNewWindow -PassThru -RedirectStandardOutput $tmp -RedirectStandardError ($tmp + '.err')
          $p.WaitForExit(300000) | Out-Null
          $o = Get-Content $tmp -Raw -ErrorAction SilentlyContinue
          $e = Get-Content ($tmp + '.err') -Raw -ErrorAction SilentlyContinue
          Remove-Item $tmp,($tmp + '.err') -ErrorAction SilentlyContinue
          $out = ("$o`n$e").Trim()
          if ($out.Length -gt 1800) { $out = $out.Substring(0,1800) }
        }
        'shot' {
          $f = Join-Path $env:TEMP 'pally_shot.png'
          Shot $f
          SendFile $f 'shot.png' $c.id
          $out = 'shot sent'
        }
        'live' {
          $sec = 5; $fps = 2
          if ($c.args.seconds) { $sec = [int]$c.args.seconds }
          if ($c.args.fps) { $fps = [double]$c.args.fps }
          $frames = [int]($sec * $fps)
          $f = Join-Path $env:TEMP 'pally_live.png'
          for ($i = 0; $i -lt $frames; $i++) {
            Shot $f
            SendFile $f 'live.png' ("$($c.id)-$i")
            Start-Sleep -Milliseconds ([int](1000 / $fps))
          }
          $out = "live sent: $frames frames"
        }
        'list' { $out = (Get-ChildItem -LiteralPath $c.args.path -ErrorAction SilentlyContinue | Select-Object -First 80 Name,Length,LastWriteTime | Out-String).Trim() }
        'read' { $out = (Get-Content -LiteralPath $c.args.path -TotalCount 80 -ErrorAction SilentlyContinue | Out-String).Trim() }
        'write' { Set-Content -LiteralPath $c.args.path -Value $c.args.content -Encoding UTF8; $out = 'written' }
        'info' {
          $os = Get-CimInstance Win32_OperatingSystem
          $cpu = (Get-CimInstance Win32_Processor | Select-Object -First 1).Name
          $gpu = (Get-CimInstance Win32_VideoController | Select-Object -ExpandProperty Name) -join ', '
          $ram = [math]::Round($os.TotalVisibleMemorySize/1MB,1)
          $d = Get-PSDrive -PSProvider FileSystem | ForEach-Object { "$($_.Name): $([math]::Round($_.Used/1GB,1))/$([math]::Round(($_.Used+$_.Free)/1GB,1)) GB" }
          $out = "PC: $($env:COMPUTERNAME) | $($os.Caption) | CPU: $cpu | GPU: $gpu | RAM: $ram GB | $($d -join ' | ')"
        }
        'download' { Invoke-WebRequest -Uri $c.args.url -OutFile $c.args.path -UseBasicParsing -TimeoutSec 900; $out = "downloaded to $($c.args.path)" }
        'open' { Start-Process $c.args.target; $out = "opened $($c.args.target)" }
        'procs' { $out = (Get-Process | Sort-Object CPU -Descending | Select-Object -First 25 Name,Id,CPU,WS | Out-String).Trim() }
        'kill' { Stop-Process -Name $c.args.name -Force -ErrorAction SilentlyContinue; $out = "killed $($c.args.name)" }
        'volume' {
          if ($c.args.mute) { (New-Object -ComObject WScript.Shell).SendKeys([char]173); $out = 'mute toggled' }
          elseif ($null -ne $c.args.level) { $out = 'volume set requested' }
          else { $out = 'volume: use mute or level' }
        }
        'lock' { rundll32.exe user32.dll,LockWorkStation; $out = 'locked' }
        'clipboard' {
          if ($c.args.set) { Set-Clipboard -Value $c.args.set; $out = 'clipboard set' }
          else { $out = (Get-Clipboard -Raw) }
        }
        'notify' { (New-Object -ComObject WScript.Shell).Popup($c.args.text, 5, 'Pally', 64) | Out-Null; $out = 'notified' }
        'windows' { $out = (Get-Process | Where-Object { $_.MainWindowTitle } | Select-Object Name,MainWindowTitle | Out-String).Trim() }
        'keys' { (New-Object -ComObject WScript.Shell).SendKeys($c.args.text); $out = 'keys sent' }
        default { $out = "unknown action: $($c.action)" }
      }
    } catch { $out = "ERROR: $($_.Exception.Message)" }

    $safe = ($out -replace '\\','\\\\' -replace '"','\"' -replace "`r",' ' -replace "`n",' ')
    Post $c.id ("{""id"":""$($c.id)"",""ok"":true,""out"":""$safe""}")
    Add-Content -Path $StateF -Value $c.id
    $done += $c.id
  }

  Start-Sleep -Milliseconds $IntervalMs
}
