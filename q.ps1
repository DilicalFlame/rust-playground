#!/usr/bin/env pwsh
#Requires -Version 7.0
# q.ps1: the PowerShell twin of ./q, for Windows and anywhere PowerShell 7 runs.
# Same commands, same files: switch between the two at any time.
#
#   ./q.ps1 new <rank> <id>      start a quest in playground/src/main.rs (the old playground is stashed first)
#   ./q.ps1 save [-f]            archive the playground to quests/src/bin/<rank>-<id>.rs and reset it
#   ./q.ps1 load <rank>/<id>     copy an archived quest back into the playground to keep working on it
#   ./q.ps1 run <rank>/<id> [args...]   run an archived quest without touching the playground
#   ./q.ps1 play [args...]       run the playground (add --release before the args for an optimized build)
#   ./q.ps1 test                 run every test: playground, archived quests, hunter and projects
#   ./q.ps1 add <crate>...       add a dependency to the playground and the archive at once
#   ./q.ps1 list                 list archived quests
#   ./q.ps1 stash                list stashed playgrounds (nothing is ever thrown away)
#
# If ROADMAPS points to your clone of the roadmaps repository, `new` copies the
# quest brief into the playground header:  $env:ROADMAPS = "$HOME/src/roadmaps"

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$argv = @($args)
$Play = 'playground/src/main.rs'
$Template = 'templates/main.rs'
$Bin = 'quests/src/bin'
$RoadmapId = if ($env:ROADMAP_ID) { $env:ROADMAP_ID } else { 'rust' }

function Die([string] $Message) { [Console]::Error.WriteLine("q: $Message"); exit 1 }

function Show-Help {
    foreach ($line in Get-Content -LiteralPath $PSCommandPath | Select-Object -Skip 2) {
        if (-not $line.StartsWith('#')) { break }
        $line -replace '^# ?', ''
    }
}

function Test-SameFile([string] $A, [string] $B) {  # like cmp -s
    if (-not (Test-Path -LiteralPath $A -PathType Leaf) -or -not (Test-Path -LiteralPath $B -PathType Leaf)) { return $false }
    (Get-FileHash -LiteralPath $A).Hash -eq (Get-FileHash -LiteralPath $B).Hash
}

function Write-Lines([string] $Path, [object[]] $Lines) {  # UTF-8 with LF endings, like the sh version
    Set-Content -LiteralPath $Path -Value ((@($Lines) -join "`n") + "`n") -NoNewline
}

function Skip-Through([string[]] $Lines, [string] $Pattern) {  # like sed '1,/pattern/d'
    for ($i = 1; $i -lt $Lines.Count; $i++) {
        if ($Lines[$i] -match $Pattern) { return $Lines | Select-Object -Skip ($i + 1) }
    }
}

function Get-Brief([string] $Id) {  # the quest brief from system.py show, or nothing
    $system = if ($env:ROADMAPS) { Join-Path $env:ROADMAPS 'system.py' }
    if (-not $system -or -not (Test-Path -LiteralPath $system)) { return }
    $python = Get-Command py, python3, python -CommandType Application -ErrorAction Ignore | Select-Object -First 1
    if (-not $python) { return }
    $saved = $env:NO_COLOR, $env:PYTHONUTF8, [Console]::OutputEncoding
    try {
        $env:NO_COLOR = '1'; $env:PYTHONUTF8 = '1'
        [Console]::OutputEncoding = [Text.Encoding]::UTF8  # else python's UTF-8 is decoded as the OEM code page
        & $python $system show $RoadmapId $Id 2>$null
    } catch {
    } finally {
        $env:NO_COLOR, $env:PYTHONUTF8, [Console]::OutputEncoding = $saved
    }
}

function Get-QuestOf([string] $Path) {  # rank/id from the "//! Quest:" header line, or ''
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return '' }
    $m = Select-String -LiteralPath $Path -Pattern '^//! Quest: *([^ ]*)' -CaseSensitive | Select-Object -First 1
    if ($m) { $m.Matches[0].Groups[1].Value } else { '' }
}

function Get-ArchivePath([string] $Quest) {  # rank/id -> path of the archived file
    $name = $Quest -replace '\.rs$', ''
    $i = $name.IndexOf('/')
    if ($i -ge 0) { $name = $name.Substring(0, $i) + '-' + $name.Substring($i + 1) }
    "$Bin/$name.rs"
}

function Save-Stash {  # keep a copy of the current playground unless it is pristine or already archived
    if (-not (Test-Path -LiteralPath $Play)) { return }
    if (Test-SameFile $Play $Template) { return }
    $q = Get-QuestOf $Play
    if ($q -and $q -ne 'none' -and (Test-SameFile $Play (Get-ArchivePath $q))) { return }
    New-Item -ItemType Directory -Force -Path .stash | Out-Null
    $name = if ($q) { $q -replace '/', '-' } else { 'none' }
    $dest = ".stash/$(Get-Date -Format 'yyyyMMdd-HHmmss')-$name.rs"
    Copy-Item -LiteralPath $Play -Destination $dest
    "q: stashed the previous playground in $dest"
}

$cmd = if ($argv.Count) { [string] $argv[0] } else { 'help' }
$rest = @($argv | Select-Object -Skip 1)
$first = if ($rest.Count) { [string] $rest[0] } else { '' }

Push-Location -LiteralPath $PSScriptRoot
try {
    # Cargo needs the playground to exist, so a fresh clone gets the template.
    if (-not (Test-Path -LiteralPath $Play)) { Copy-Item -LiteralPath $Template -Destination $Play }

    switch -Exact ($cmd) {
        'new' {
            if ($rest.Count -ne 2) { Die 'usage: ./q.ps1 new <rank> <quest-id>   (for example: ./q.ps1 new e hello-cargo)' }
            $rank = $first.ToLower(); $id = [string] $rest[1]
            $archive = Get-ArchivePath "$rank/$id"
            if (Test-Path -LiteralPath $archive) { Die "$archive already exists. Use ./q.ps1 load $rank/$id" }
            Save-Stash
            $lines = @("//! Quest: $rank/$id", "//! Started: $(Get-Date -Format 'yyyy-MM-dd')")
            $brief = @(Get-Brief $id)
            if ($brief.Count) { $lines += '//!'; $lines += $brief | ForEach-Object { "//! $_" } }
            $lines += ''
            $lines += Skip-Through @(Get-Content -LiteralPath $Template) '^$'
            Write-Lines $Play $lines
            "q: playground ready for $rank/$id"
        }
        'save' {
            $force = $first -eq '-f'
            $q = Get-QuestOf $Play
            if (-not $q -or $q -eq 'none') { Die "the playground has no '//! Quest: <rank>/<id>' header. Start quests with ./q.ps1 new" }
            $dest = Get-ArchivePath $q
            if ((Test-Path -LiteralPath $dest) -and -not $force -and -not (Test-SameFile $Play $dest)) {
                Die "$dest exists and differs. Use ./q.ps1 save -f to overwrite it"
            }
            Copy-Item -LiteralPath $Play -Destination $dest -Force
            Copy-Item -LiteralPath $Template -Destination $Play -Force
            "q: saved $dest and reset the playground"
            "q: next: git add $dest && git commit -m `"Clear quest $q`""
        }
        'load' {
            if ($rest.Count -ne 1) { Die 'usage: ./q.ps1 load <rank>/<id>' }
            $src = Get-ArchivePath $first
            if (-not (Test-Path -LiteralPath $src)) { Die "no such quest: $src" }
            Save-Stash
            Copy-Item -LiteralPath $src -Destination $Play -Force
            "q: loaded $src into the playground"
        }
        'run' {
            if ($rest.Count -lt 1) { Die 'usage: ./q.ps1 run <rank>/<id> [args...]' }
            $src = Get-ArchivePath $first
            if (-not (Test-Path -LiteralPath $src)) { Die "no such quest: $src" }
            & cargo run -q -p quests --bin ([IO.Path]::GetFileNameWithoutExtension($src)) -- @($rest | Select-Object -Skip 1)
            exit $LASTEXITCODE
        }
        'play' {
            if ($first -eq '--release') { & cargo run -q --release -p playground -- @($rest | Select-Object -Skip 1) }
            else { & cargo run -q -p playground -- @rest }
            exit $LASTEXITCODE
        }
        'test' {
            & cargo test --workspace @rest
            exit $LASTEXITCODE
        }
        'add' {
            if ($rest.Count -lt 1) { Die 'usage: ./q.ps1 add <crate>[@version] [--features ...]' }
            & cargo add -p playground @rest
            if ($LASTEXITCODE) { exit $LASTEXITCODE }
            & cargo add -p quests @rest
            exit $LASTEXITCODE
        }
        'list' {
            Get-ChildItem -LiteralPath $Bin -Recurse -File -Filter '*.rs' -ErrorAction Ignore |
                ForEach-Object {
                    $name = [IO.Path]::GetRelativePath((Resolve-Path $Bin).ProviderPath, $_.FullName) -replace '\\', '/' -replace '\.rs$', ''
                    $i = $name.IndexOf('-')
                    if ($i -ge 0) { $name.Substring(0, $i) + '/' + $name.Substring($i + 1) } else { $name }
                } | Sort-Object -CaseSensitive
        }
        'stash' {
            $items = @(Get-ChildItem -LiteralPath .stash -Force -ErrorAction Ignore)
            if ($items.Count) { $items.Name | Sort-Object -CaseSensitive } else { 'q: stash is empty' }
        }
        default { Show-Help }
    }
} finally {
    Pop-Location
}
