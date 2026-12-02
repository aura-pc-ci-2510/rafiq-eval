$ErrorActionPreference = 'Continue'
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Windows.Forms, System.Drawing
Add-Type @'
using System; using System.Runtime.InteropServices;
public class Mouse { [DllImport("user32.dll")] public static extern bool SetCursorPos(int x,int y); [DllImport("user32.dll")] public static extern void mouse_event(uint f,uint dx,uint dy,uint d,UIntPtr e);
 public static void Click(int x,int y){ SetCursorPos(x,y); mouse_event(2,0,0,0,UIntPtr.Zero); mouse_event(4,0,0,0,UIntPtr.Zero);} }
'@
New-Item -ItemType Directory -Force artifacts/shots | Out-Null
$AE = [Windows.Automation.AutomationElement]
$p = Get-Process Rafiq | Select-Object -First 1
function Win { $AE::FromHandle((Get-Process Rafiq | Select-Object -First 1).MainWindowHandle) }
$script:n = 0
function Shot($label) { $script:n++; $name = ('{0:00}-{1}' -f $script:n, (($label -replace '[^\p{L}\p{N}]+','-').Trim('-'))); if ($name.Length -gt 40) { $name = $name.Substring(0,40) }
  $b = [Windows.Forms.Screen]::PrimaryScreen.Bounds; $bmp = New-Object Drawing.Bitmap $b.Width,$b.Height; $g = [Drawing.Graphics]::FromImage($bmp); $g.CopyFromScreen($b.Location,[Drawing.Point]::Empty,$b.Size); $bmp.Save("artifacts/shots/$name.png"); $g.Dispose(); $bmp.Dispose(); return $name }
function Items {
  $w = Win; $all = $w.FindAll('Descendants', [Windows.Automation.Condition]::TrueCondition)
  foreach ($e in $all) { try { $c = $e.Current; if ($c.Name -and -not $c.IsOffscreen -and $c.BoundingRectangle.Width -gt 0) { [pscustomobject]@{ name = $c.Name.Trim(); type = $c.ControlType.ProgrammaticName -replace 'ControlType\.',''; x = [int]($c.BoundingRectangle.X + $c.BoundingRectangle.Width/2); y = [int]($c.BoundingRectangle.Y + $c.BoundingRectangle.Height/2); w = [int]$c.BoundingRectangle.Width } } } catch {} }
}
$log = New-Object System.Collections.ArrayList
function Record($label) { Start-Sleep -Milliseconds 1500; $sn = Shot $label; $it = @(Items); [void]$log.Add([pscustomobject]@{ shot = $sn; label = $label; items = ($it | ForEach-Object { "$($_.type)|$($_.name)|$($_.x),$($_.y)" }) }); $log | ConvertTo-Json -Depth 5 | Out-File artifacts/ui-log.json -Encoding utf8; return $it }
function ClickItem($it) { [Mouse]::Click($it.x, $it.y) }

# agent CLI + local API
$dir = Split-Path (Get-Process Rafiq | Select-Object -First 1).Path
foreach ($c in @('--help','tools --help','skills --help','models --help')) { try { $o = & "$dir\agent\rafiq.exe" ($c -split ' ') 2>&1 | Out-String; "### rafiq.exe $c`n$o" | Out-File artifacts/cli-help.txt -Append -Encoding utf8 } catch { "fail $c $_" | Out-File artifacts/cli-help.txt -Append } }
$ag = Get-Process rafiq-agent -ErrorAction SilentlyContinue | Select-Object -First 1
if ($ag) { $ports = Get-NetTCPConnection -OwningProcess $ag.Id -State Listen -ErrorAction SilentlyContinue | Select-Object -ExpandProperty LocalPort; "agent ports: $ports" | Out-File artifacts/agent-api.txt
  foreach ($pt in $ports) { foreach ($path in @('/openapi.json','/docs','/health')) { try { $r = Invoke-WebRequest "http://127.0.0.1:$pt$path" -TimeoutSec 5 -UseBasicParsing; "[$pt$path] $($r.StatusCode) len=$($r.Content.Length)" | Out-File artifacts/agent-api.txt -Append; if ($path -eq '/openapi.json') { $r.Content | Out-File "artifacts/openapi-$pt.json" -Encoding utf8 } } catch { "[$pt$path] $($_.Exception.Message)" | Out-File artifacts/agent-api.txt -Append } } } }

$null = Record 'welcome-en'
$items = Items
$items | ForEach-Object { "$($_.type)|$($_.name)|$($_.x),$($_.y)" } | Out-File artifacts/first-items.txt -Encoding utf8
foreach ($lang in @('العربية','Русский')) { $it = $items | Where-Object { $_.name -eq $lang } | Select-Object -First 1; if ($it) { ClickItem $it; $null = Record "welcome-$lang" } }
$it = $items | Where-Object { $_.name -eq 'English' } | Select-Object -First 1; if ($it) { ClickItem $it; Start-Sleep 1 }
# click through the onboarding once
$it = (Items) | Where-Object { $_.name -eq "Let's start" } | Select-Object -First 1; if ($it) { ClickItem $it; $null = Record 'onboarding-step2' }
$seen = New-Object System.Collections.Generic.HashSet[string]
$danger = 'delete|remove|uninstall|reset|quit|exit|close|sign out|log ?out|update|install|send|clear|erase|disconnect|restart|minimi|maximi|restore'
$types = 'Button','Hyperlink','TabItem','ListItem','MenuItem','RadioButton','CheckBox','Text'
$queue = 0
for ($round = 0; $round -lt 45; $round++) {
  $cur = @(Items)
  $cand = $cur | Where-Object { ($_.type -in 'Button','Hyperlink','TabItem','ListItem','MenuItem') -and $_.name.Length -lt 40 -and $_.name -notmatch $danger -and -not $seen.Contains($_.name) } | Select-Object -First 1
  if (-not $cand) { break }
  [void]$seen.Add($cand.name)
  ClickItem $cand
  $null = Record $cand.name
  [Windows.Forms.SendKeys]::SendWait('{ESC}')
}
$seen | Out-File artifacts/clicked.txt -Encoding utf8
