param([string]$Cli)
$Cli = (Resolve-Path $Cli).Path
$work = Join-Path $env:RUNNER_TEMP 'usn'
"Elevated: " + ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
# The drive of the runner has no journal, and without one every backup scans all files
$drive = Split-Path $work -Qualifier
fsutil usn createjournal m=33554432 a=4194304 $drive
fsutil usn queryjournal $drive

function Backup([string]$name, [string[]]$extra) {
    "--- backup: $name"
    dotnet $Cli backup "file://$work\target" "$work\source\" --dbpath="$work\db.sqlite" --no-encryption --snapshot-policy=off --usn-policy=required --console-log-level=Information @extra 2>&1 |
        Select-String 'usn|journal|warning|error|locked|Examining|Opened|files need' | Select-Object -First 15 | ForEach-Object { "  $_" }
    "  exit code $LASTEXITCODE"
    dotnet $Cli find "file://$work\target" '*' --dbpath="$work\db.sqlite" --no-encryption --version=0 2>&1 | Select-String '\.txt|\.docx' | ForEach-Object { "  in version 0: $("$_".Trim())" }
}
function Reset {
    if (Test-Path $work) { Remove-Item $work -Recurse -Force }
    New-Item -ItemType Directory "$work\source", "$work\target" | Out-Null
}

"=== A file that is locked during one backup"
Reset
Set-Content "$work\source\other.txt" '1'
Backup 'first' @()
Set-Content "$work\source\locked.txt" 'locked'
Set-Content "$work\source\other.txt" '22'
$lock = [IO.File]::Open("$work\source\locked.txt", 'Open', 'Read', 'None')
Backup 'locked.txt is locked' @()
$lock.Dispose()
Backup 'locked.txt is not locked any more' @()

"=== A filter that changes from exclude to include"
Reset
Set-Content "$work\source\document.docx" 'document'
Set-Content "$work\source\changed.txt" '1'
Backup 'exclude' @('--exclude=*.docx')
Set-Content "$work\source\changed.txt" '22'
Backup 'include' @('--include=*.docx')
exit 0
