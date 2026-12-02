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


$dir = Split-Path (Get-Process Rafiq | Select-Object -First 1).Path
New-Item -ItemType Directory -Force artifacts/api | Out-Null
foreach ($c in @('status','models','tasks','memories')) { try { $o = (& "$dir\agent\rafiq.exe" $c 2>&1 | Out-String); "### rafiq.exe $c`n$o" | Out-File artifacts/cli-out.txt -Append -Encoding utf8 } catch { "fail $c $_" | Out-File artifacts/cli-out.txt -Append } }
$ag = Get-Process rafiq-agent -ErrorAction SilentlyContinue | Select-Object -First 1
$port = (Get-NetTCPConnection -OwningProcess $ag.Id -State Listen -ErrorAction SilentlyContinue | Select-Object -First 1).LocalPort
"port $port" | Out-File artifacts/api/_port.txt
function Api($method, $path, $body) {
  $name = ($method + $path) -replace '[^A-Za-z0-9]+','_'
  try { if ($body) { $r = Invoke-WebRequest "http://127.0.0.1:$port$path" -Method $method -Body ($body | ConvertTo-Json -Depth 5) -ContentType 'application/json; charset=utf-8' -TimeoutSec 20 -UseBasicParsing }
        else { $r = Invoke-WebRequest "http://127.0.0.1:$port$path" -Method $method -TimeoutSec 20 -UseBasicParsing }
        $t = $r.Content; if ($t.Length -gt 120000) { $t = $t.Substring(0,120000) }; "$($r.StatusCode)`n$t" | Out-File "artifacts/api/$name.txt" -Encoding utf8 }
  catch { $resp = ''; try { $resp = (New-Object IO.StreamReader($_.Exception.Response.GetResponseStream())).ReadToEnd() } catch {}; "ERR $($_.Exception.Message)`n$resp" | Out-File "artifacts/api/$name.txt" -Encoding utf8 } }
foreach ($g in @('/health','/diagnostics','/settings','/skills','/accounts','/accounts/providers','/integrations/providers','/integrations/capabilities','/models','/models/local','/models/pricing','/templates/catalog','/motion/kits','/motion/engine/status','/motion/local','/mcp','/mcp/requirements','/design-identities/options','/designs/questions','/usage','/workspace','/workspaces','/schedules','/prompts','/memories','/remote/status','/settings/knowledge','/settings/file-search','/settings/web-search','/notes/tree','/suggestions','/chats','/tasks')) { Api 'GET' $g $null }
Api 'POST' '/skills/check' @{ content = "---`nname: eval-skill`ndescription: Greets the user in Arabic and English.`n---`nWhen asked to greet, reply with a short bilingual greeting." }
Api 'POST' '/skills/create' @{ content = "---`nname: eval-skill`ndescription: Greets the user in Arabic and English.`n---`nWhen asked to greet, reply with a short bilingual greeting." }
Api 'POST' '/notes/new' @{ folder = ''; title = 'eval note'; content = "# eval`nمرحبا hello" }
Api 'POST' '/memories' @{ text = 'test memory: the evaluator prefers short answers'; kind = 'note' }
Api 'POST' '/prompts' @{ title = 'eval prompt'; body = 'Summarize this in Arabic' }
Api 'GET' '/skills' $null; Api 'GET' '/notes/tree' $null; Api 'GET' '/memories' $null
Api 'POST' '/chats' @{}
Api 'GET' '/chats' $null

$script:prefix = ''
$danger = 'delete|remove|uninstall|reset|quit|exit|close|sign out|log ?out|update|install|send|clear|erase|disconnect|restart|minimi|maximi|restore|حذف|إزالة|مسح|خروج|إغلاق|تحديث|إرسال|فصل|إعادة|تثبيت|استعادة'
function Walk($max) {
  $seen = New-Object System.Collections.Generic.HashSet[string]
  for ($round = 0; $round -lt $max; $round++) {
    $cur = @(Items)
    $cand = $cur | Where-Object { ($_.type -in 'Button','Hyperlink','TabItem','ListItem','MenuItem') -and $_.name.Length -lt 40 -and $_.name -notmatch $danger -and -not $seen.Contains($_.name) } | Select-Object -First 1
    if (-not $cand) { break }
    [void]$seen.Add($cand.name)
    ClickItem $cand
    $null = Record ($script:prefix + $cand.name)
    [Windows.Forms.SendKeys]::SendWait('{ESC}')
  }
  $seen | Out-File "artifacts/clicked$($script:prefix).txt" -Encoding utf8
}
$null = Record 'welcome-en'
foreach ($lang in @('العربية','Русский','English')) { $it = (Items) | Where-Object { $_.name -eq $lang } | Select-Object -First 1; if ($it) { ClickItem $it; $null = Record "welcome-$lang" } }
$it = (Items) | Where-Object { $_.name -match '^(Skip|تخطّى|Пропустить)$' } | Select-Object -First 1; if ($it) { ClickItem $it; $null = Record 'after-skip' }
$script:prefix = 'en-'
Walk 38
# switch to Arabic from Settings if possible and walk again
$set = (Items) | Where-Object { $_.name -match '^(Settings|الإعدادات)$' } | Select-Object -First 1; if ($set) { ClickItem $set; Start-Sleep 1 }
$ar = (Items) | Where-Object { $_.name -eq 'العربية' } | Select-Object -First 1; if ($ar) { ClickItem $ar; $null = Record 'switch-to-arabic'; $script:prefix = 'ar-'; Walk 25 }
