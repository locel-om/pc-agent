$ErrorActionPreference = 'Continue'
$Repo   = 'https://raw.githubusercontent.com/locel-om/pc-agent/main/commands.json'
$Topic  = 'pally-om-pc-7q4m2z9x'
$Ntfy   = "https://ntfy.sh/$Topic"
$StateF = Join-Path $env:USERPROFILE 'pally_pc_done.txt'
if (Test-Path $StateF) { $done = Get-Content $StateF -ErrorAction SilentlyContinue } else { $done = @() }

function Post($title, $msg) {
  try {
    $bytes = [Text.Encoding]::UTF8.GetBytes($msg)
    Invoke-RestMethod -Uri $Ntfy -Method Post -Body $bytes -ContentType 'text/plain; charset=utf-8' -Headers @{ Title = $title } -TimeoutSec 15 | Out-Null
  } catch { }
}

function Shot($path) {
  Add-Type -AssemblyName System.Windows.Forms, System.Drawing
  $b = [Windows.Forms.Screen]::PrimaryScreen.Bounds
  $bmp = New-Object Drawing.Bitmap $b.Width, $b.Height
  $g = [Drawing.Graphics]::FromImage($bmp)
  $g.CopyFromScreen($b.Location, [Drawing.Point]::Empty, $b.Size)
  $bmp.Save($path, [Drawing.Imaging.ImageFormat]::Png)
  $g.Dispose(); $bmp.Dispose()
}

Post 'pc-agent' 'PC agent started on this computer.'

while ($true) {
  try {
    $ts = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
    $raw = Invoke-RestMethod -Uri "$Repo`?t=$ts" -UseBasicParsing -TimeoutSec 10
  } catch { Start-Sleep -Seconds 3; continue }

  foreach ($c in $raw.commands) {
    if (-not $c.id) { continue }
    if ($done -contains $c.id) { continue }

    $out = ''
    try {
      switch ($c.action) {
        'shell' {
          $tmp = [IO.Path]::GetTempFileName()
          $cmd = $c.args.cmd
          $p = Start-Process -FilePath 'powershell.exe' -ArgumentList @('-NoProfile','-Command',$cmd) -NoNewWindow -PassThru -RedirectStandardOutput $tmp -RedirectStandardError ($tmp + '.err')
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
          $u = "$Ntfy?file=shot.png"
          Invoke-RestMethod -Uri $u -Method Put -InFile $f -TimeoutSec 20 | Out-Null
          $out = 'shot sent'
        }
        'list' {
          $out = (Get-ChildItem -LiteralPath $c.args.path -ErrorAction SilentlyContinue | Select-Object -First 60 Name,Length,LastWriteTime | Out-String).Trim()
        }
        'read' {
          $out = (Get-Content -LiteralPath $c.args.path -TotalCount 60 -ErrorAction SilentlyContinue | Out-String).Trim()
        }
        'info' {
          $os = Get-CimInstance Win32_OperatingSystem
          $cpu = (Get-CimInstance Win32_Processor | Select-Object -First 1).Name
          $gpu = (Get-CimInstance Win32_VideoController | Select-Object -ExpandProperty Name) -join ', '
          $ram = [math]::Round($os.TotalVisibleMemorySize/1MB,1)
          $d = Get-PSDrive -PSProvider FileSystem | ForEach-Object { "$($_.Name): $([math]::Round($_.Used/1GB,1))/$([math]::Round(($_.Used+$_.Free)/1GB,1)) GB" }
          $out = "PC: $($env:COMPUTERNAME) | $($os.Caption) | CPU: $cpu | GPU: $gpu | RAM: $ram GB | $($d -join ' | ')"
        }
        'download' {
          Invoke-WebRequest -Uri $c.args.url -OutFile $c.args.path -UseBasicParsing -TimeoutSec 900
          $out = "downloaded to $($c.args.path)"
        }
        default { $out = "unknown action: $($c.action)" }
      }
    } catch { $out = "ERROR: $($_.Exception.Message)" }

    Post $c.id ("{""id"":""$($c.id)"",""ok"":true,""out"":""$($out -replace '"','`"' -replace "`n",' ' -replace "`r",' ')""}")
    Add-Content -Path $StateF -Value $c.id
    $done += $c.id
  }

  Start-Sleep -Seconds 2
}
