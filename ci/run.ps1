$ErrorActionPreference = 'Stop'
New-Item -ItemType Directory -Force artifacts | Out-Null
$m = [ordered]@{}
$base = 'https://github.com/AhmadALSaffan/RAFIQ/releases/download/v0.5.20'
Invoke-WebRequest "$base/Rafiq_0.5.20_x64-setup.exe" -OutFile Rafiq-setup.exe
Invoke-WebRequest "$base/SHA256SUMS.txt" -OutFile SHA256SUMS.txt
$sums = Get-Content SHA256SUMS.txt
$sums | Out-File artifacts/SHA256SUMS.published.txt
$h = (Get-FileHash Rafiq-setup.exe -Algorithm SHA256).Hash
$line = $sums | Where-Object { $_ -match 'x64-setup' } | Select-Object -First 1
if (-not $line) { $line = $sums | Select-Object -First 1 }
$exp = ($line -split '\s+')[0]
$m.sha256_computed = $h; $m.sha256_published = $exp; $m.sha256_match = ($h -ieq $exp)
$m.installer_bytes = (Get-Item Rafiq-setup.exe).Length
$sig = Get-AuthenticodeSignature Rafiq-setup.exe
$m.signature_status = "$($sig.Status)"; $m.signer = "$($sig.SignerCertificate.Subject)"
$m | ConvertTo-Json | Out-File artifacts/metrics-pre.json
if (-not $m.sha256_match) { throw 'HASH MISMATCH' }

$os = Get-CimInstance Win32_OperatingSystem; $cs = Get-CimInstance Win32_ComputerSystem
$m.os = $os.Caption; $m.cores = $cs.NumberOfLogicalProcessors; $m.total_ram_mb = [math]::Round($cs.TotalPhysicalMemory/1MB)
$m.free_ram_before_mb = [math]::Round($os.FreePhysicalMemory/1KB)

$t = Measure-Command { Start-Process .\Rafiq-setup.exe -ArgumentList '/S' -Wait }
$m.install_seconds = [math]::Round($t.TotalSeconds,1)
$cands = @("$env:LOCALAPPDATA\Programs", $env:ProgramFiles, ${env:ProgramFiles(x86)}, "$env:LOCALAPPDATA")
$exe = $null
foreach ($c in $cands) { $f = Get-ChildItem $c -Recurse -Filter '*.exe' -ErrorAction SilentlyContinue -Depth 3 | Where-Object { $_.Name -match '^rafiq' -and $_.Name -notmatch 'uninst' } | Select-Object -First 1; if ($f) { $exe = $f; break } }
if (-not $exe) { Get-ChildItem $env:LOCALAPPDATA,$env:ProgramFiles -Directory | Out-File artifacts/dirs.txt; throw 'no exe found' }
$dir = $exe.Directory.FullName
$m.exe = $exe.FullName
$m.install_dir_mb = [math]::Round(((Get-ChildItem $dir -Recurse -File | Measure-Object Length -Sum).Sum)/1MB,1)
Get-ChildItem $dir -Recurse -Depth 3 | ForEach-Object { "{0,12} {1}" -f $_.Length, $_.FullName.Substring($dir.Length) } | Out-File artifacts/install-tree.txt

Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
$sw = [Diagnostics.Stopwatch]::StartNew()
$p = Start-Process $exe.FullName -PassThru
$win = $null; $ui = $null
while ($sw.Elapsed.TotalSeconds -lt 90 -and (-not $win -or -not $ui)) {
  Start-Sleep -Milliseconds 100
  if (-not $win) { $q = Get-Process -Id $p.Id -ErrorAction SilentlyContinue; if ($q -and $q.MainWindowHandle -ne 0) { $win = $sw.Elapsed.TotalSeconds } }
  if ($win -and -not $ui) {
    try { $w = [Windows.Automation.AutomationElement]::FromHandle((Get-Process -Id $p.Id).MainWindowHandle)
      $c = New-Object Windows.Automation.PropertyCondition([Windows.Automation.AutomationElement]::NameProperty, "Let's start")
      if ($w.FindFirst('Descendants', $c)) { $ui = $sw.Elapsed.TotalSeconds } } catch {}
  }
}
$m.startup_window_seconds = $win; $m.startup_first_screen_ready_seconds = $ui
Start-Sleep -Seconds 10
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
function Shot($name) { $b = [Windows.Forms.Screen]::PrimaryScreen.Bounds; $bmp = New-Object Drawing.Bitmap $b.Width,$b.Height; $g = [Drawing.Graphics]::FromImage($bmp); $g.CopyFromScreen($b.Location,[Drawing.Point]::Empty,$b.Size); $bmp.Save("artifacts/$name.png"); $g.Dispose(); $bmp.Dispose() }
Shot 'desktop-after-launch'

function Tree($rootPid) {
  $all = Get-CimInstance Win32_Process
  $ids = New-Object System.Collections.Generic.HashSet[int]; [void]$ids.Add($rootPid)
  do { $n = $ids.Count; foreach ($pr in $all) { if ($ids.Contains([int]$pr.ParentProcessId)) { [void]$ids.Add([int]$pr.ProcessId) } } } while ($ids.Count -gt $n)
  foreach ($pr in $all) { if ($pr.ExecutablePath -and $pr.ExecutablePath.StartsWith($dir, 'OrdinalIgnoreCase')) { [void]$ids.Add([int]$pr.ProcessId) } }
  Get-Process -Id ([int[]]$ids) -ErrorAction SilentlyContinue
}
function Snap() {
  $ps = Tree $p.Id
  [pscustomobject]@{ cpu = ($ps | Measure-Object CPU -Sum).Sum; ws = ($ps | Measure-Object WorkingSet64 -Sum).Sum; priv = ($ps | Measure-Object PrivateMemorySize64 -Sum).Sum; n = @($ps).Count; list = ($ps | ForEach-Object { "{0} pid={1} ws={2}MB" -f $_.ProcessName,$_.Id,[math]::Round($_.WorkingSet64/1MB) }) }
}
Start-Sleep -Seconds 20
$a = Snap; $t0 = Get-Date; Start-Sleep -Seconds 30; $b = Snap; $dt = ((Get-Date) - $t0).TotalSeconds
$m.idle_process_count = $b.n
$m.idle_working_set_mb = [math]::Round($b.ws/1MB,1)
$m.idle_private_mb = [math]::Round($b.priv/1MB,1)
$m.idle_cpu_percent_of_one_core_30s = [math]::Round((($b.cpu - $a.cpu) / $dt) * 100, 2)
$m.idle_cpu_percent_of_all_cores = [math]::Round((($b.cpu - $a.cpu) / $dt) * 100 / $m.cores, 2)
$b.list | Out-File artifacts/processes-idle.txt
$m.exe_still_running = -not $p.HasExited
$m | ConvertTo-Json | Out-File artifacts/metrics.json
Get-Content artifacts/metrics.json
