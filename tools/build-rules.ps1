# 将 AdGod 桌面版内置的过滤规则编译为鸿蒙版 AdGod 使用的域名规则集
# 来源：
#   1) E:\AdGod\AdGod-main\AdGod-main\src-tauri\assets\starter_filters.txt / starter_dns_filters.txt / starter_threats.txt
#   2) E:\AdGod\extensions\chrome\rules\*.json（扩展内置的静态 DNR 规则，已随安装包发布）
# 分类优先级：security > privacy > annoyances > ads（同一域名只归入一个分类，避免重复统计）
param(
    [string]$AdGodRoot = 'E:\AdGod',
    [string]$OutFile = "$PSScriptRoot\..\entry\src\main\resources\rawfile\adgod_rules.json"
)

$ErrorActionPreference = 'Stop'

$sets = [ordered]@{
    ads        = New-Object 'System.Collections.Generic.HashSet[string]'
    privacy    = New-Object 'System.Collections.Generic.HashSet[string]'
    security   = New-Object 'System.Collections.Generic.HashSet[string]'
    annoyances = New-Object 'System.Collections.Generic.HashSet[string]'
}

# 优先级从高到低；已属于更高优先级分类的域名不再加入低优先级分类
$priority = @('security', 'privacy', 'annoyances', 'ads')

function Add-Domain {
    param([string]$Raw, [string]$Category)
    if (-not $Raw) { return }
    $d = $Raw.Trim().ToLowerInvariant()
    if ($d.StartsWith('||')) { $d = $d.Substring(2) }
    if ($d.EndsWith('^')) { $d = $d.Substring(0, $d.Length - 1) }
    if ($d.Contains('/')) { $d = $d.Substring(0, $d.IndexOf('/')) }
    if ($d.Contains(':')) { $d = $d.Substring(0, $d.IndexOf(':')) }
    if ($d -notmatch '^[a-z0-9]([a-z0-9.-]*[a-z0-9])?$') { return }
    if ($d -notmatch '[a-z]') { return }
    if ($d -notmatch '\.') { return }
    $idx = [array]::IndexOf($priority, $Category)
    for ($i = 0; $i -lt $idx; $i++) {
        if ($sets[$priority[$i]].Contains($d)) { return }
    }
    [void]$sets[$Category].Add($d)
}

$assets = Join-Path $AdGodRoot 'AdGod-main\AdGod-main\src-tauri\assets'

# 1) security：威胁/钓鱼/挖矿域名
foreach ($line in (Get-Content -LiteralPath (Join-Path $assets 'starter_threats.txt'))) {
    $t = $line.Trim()
    if (-not $t -or $t.StartsWith('!') -or $t.StartsWith('#')) { continue }
    Add-Domain -Raw $t -Category 'security'
}

# 2) privacy：DNS 过滤清单 + 扩展隐私规则
foreach ($line in (Get-Content -LiteralPath (Join-Path $assets 'starter_dns_filters.txt'))) {
    $t = $line.Trim()
    if ($t -match '^\|\|([^/@$]+?)\^') { Add-Domain -Raw $Matches[1] -Category 'privacy' }
}

$dnrDir = Join-Path $AdGodRoot 'extensions\chrome\rules'
if (Test-Path -LiteralPath $dnrDir) {
    # 3) annoyances：扩展骚扰规则
    $f = Join-Path $dnrDir 'annoyances.json'
    if (Test-Path -LiteralPath $f) {
        $j = Get-Content -LiteralPath $f -Raw | ConvertFrom-Json -AsHashtable
        foreach ($r in @($j)) {
            if ($r.ContainsKey('condition') -and $r['condition'].ContainsKey('urlFilter')) {
                $uf = [string]$r['condition']['urlFilter']
                if ($uf -match '^\|\|([^/@$*|]+?)\^') { Add-Domain -Raw $Matches[1] -Category 'annoyances' }
            }
        }
    }

    # 2b) privacy：扩展隐私规则
    $f = Join-Path $dnrDir 'privacy.json'
    if (Test-Path -LiteralPath $f) {
        $j = Get-Content -LiteralPath $f -Raw | ConvertFrom-Json -AsHashtable
        foreach ($r in @($j)) {
            if ($r.ContainsKey('condition') -and $r['condition'].ContainsKey('urlFilter')) {
                $uf = [string]$r['condition']['urlFilter']
                if ($uf -match '^\|\|([^/@$*|]+?)\^') { Add-Domain -Raw $Matches[1] -Category 'privacy' }
            }
        }
    }

    # 1b) security：扩展安全规则（带 redirect 警告页的规则同样只取其域名）
    $f = Join-Path $dnrDir 'security.json'
    if (Test-Path -LiteralPath $f) {
        $j = Get-Content -LiteralPath $f -Raw | ConvertFrom-Json -AsHashtable
        foreach ($r in @($j)) {
            if ($r.ContainsKey('condition') -and $r['condition'].ContainsKey('urlFilter')) {
                $uf = [string]$r['condition']['urlFilter']
                if ($uf -match '^\|\|([^/@$*|]+?)\^') { Add-Domain -Raw $Matches[1] -Category 'security' }
            }
        }
    }

    # 4) ads：扩展广告规则
    $f = Join-Path $dnrDir 'ads.json'
    if (Test-Path -LiteralPath $f) {
        $j = Get-Content -LiteralPath $f -Raw | ConvertFrom-Json -AsHashtable
        foreach ($r in @($j)) {
            if ($r.ContainsKey('condition') -and $r['condition'].ContainsKey('urlFilter')) {
                $uf = [string]$r['condition']['urlFilter']
                if ($uf -match '^\|\|([^/@$*|]+?)\^') { Add-Domain -Raw $Matches[1] -Category 'ads' }
            }
        }
    }
}

# 4b) ads：桌面端 starter_filters（广告/追踪/中国广告等）
foreach ($line in (Get-Content -LiteralPath (Join-Path $assets 'starter_filters.txt'))) {
    $t = $line.Trim()
    if ($t -match '^\|\|([^/@$]+?)\^') { Add-Domain -Raw $Matches[1] -Category 'ads' }
}

$result = [ordered]@{
    version = 1
    generatedFrom = 'AdGod 1.0.0 built-in desktop rules (starter_* + extension DNR)'
    ads = @($sets['ads'] | Sort-Object)
    privacy = @($sets['privacy'] | Sort-Object)
    security = @($sets['security'] | Sort-Object)
    annoyances = @($sets['annoyances'] | Sort-Object)
}
$json = $result | ConvertTo-Json -Depth 4
$dir = Split-Path -Parent $OutFile
if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
[System.IO.File]::WriteAllText($OutFile, $json, (New-Object System.Text.UTF8Encoding($false)))
$total = 0
foreach ($k in $sets.Keys) { $total += $sets[$k].Count }
"ads=$($sets['ads'].Count) privacy=$($sets['privacy'].Count) security=$($sets['security'].Count) annoyances=$($sets['annoyances'].Count) total=$total"
"out=$((Resolve-Path -LiteralPath $OutFile).Path) bytes=$((Get-Item -LiteralPath $OutFile).Length)"
