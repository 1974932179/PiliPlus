#requires -Version 7.0
<#
.SYNOPSIS
Checks or applies the Android framework patches used by PiliPlus.
.DESCRIPTION
Use a dedicated Git checkout of the pinned Flutter SDK and a dedicated PUB_CACHE.
In the project root, point PUB_CACHE to that cache, run the chosen SDK's
"flutter pub get --enforce-lockfile", then run this script. No network access,
package deletion, reset, checkout, or change to Git history is performed here.
.EXAMPLE
./tool/prepare_android.ps1 -FlutterSdk /work/flutter-3.47.9 -PubCache /work/pili-pub -Apply
.EXAMPLE
./tool/prepare_android.ps1 -FlutterSdk /work/flutter-3.47.9 -PubCache /work/pili-pub -VerifyOnly
#>
[CmdletBinding(DefaultParameterSetName='Verify')]
param(
    [Parameter(Mandatory)][string]$FlutterSdk,
    [Parameter(Mandatory)][string]$PubCache,
    [Parameter(ParameterSetName='Verify')][switch]$VerifyOnly,
    [Parameter(Mandatory, ParameterSetName='Apply')][switch]$Apply
)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
$edition = Split-Path $PSScriptRoot -Parent
$pin = 'c197ca5199e9ee5661e865596c9c07294dfab51c'
$materialVersion = '1.11.0'
function Full([string]$entry) {
    return [IO.Path]::TrimEndingDirectorySeparator(
        [IO.Path]::GetFullPath((Get-Item -LiteralPath $entry).FullName))
}
$comparison = if ($IsWindows) { [StringComparison]::OrdinalIgnoreCase } else { [StringComparison]::Ordinal }
function Same([string]$a, [string]$b) { return $a.Equals($b, $comparison) }
function NestedOrSame([string]$a, [string]$base) {
    return (Same $a $base) -or $a.StartsWith($base + [IO.Path]::DirectorySeparatorChar, $comparison)
}
$sdk = Full $FlutterSdk
$cache = Full $PubCache
if ((Same $sdk ([IO.Path]::GetPathRoot($sdk))) -or
    (Same $cache ([IO.Path]::GetPathRoot($cache))) -or
    (NestedOrSame $sdk $cache) -or (NestedOrSame $cache $sdk) -or
    (NestedOrSame $edition $sdk) -or (NestedOrSame $edition $cache)) {
    throw 'Use two explicitly dedicated directories, not a drive root or a parent of this project.'
}
if ($Apply) {
    $defaultCaches = @(Join-Path $HOME '.pub-cache')
    if ($env:LOCALAPPDATA) { $defaultCaches += Join-Path $env:LOCALAPPDATA 'Pub/Cache' }
    foreach ($path in $defaultCaches) {
        if (Same $cache ([IO.Path]::GetFullPath($path))) { throw 'Refusing to patch the default shared Pub cache.' }
    }
}
if ($env:GIT_DIR -or $env:GIT_WORK_TREE -or $env:GIT_INDEX_FILE) {
    throw 'Unset GIT_DIR, GIT_WORK_TREE, and GIT_INDEX_FILE before using this isolated tool.'
}
$sdkRoot = & git -C $sdk rev-parse --show-toplevel
if ($LASTEXITCODE -ne 0 -or !(Same $sdk (Full $sdkRoot))) { throw 'Not a dedicated Flutter Git checkout.' }
$commit = & git -C $sdk rev-parse HEAD
if ($LASTEXITCODE -ne 0 -or $commit -ne $pin) { throw "Expected Flutter 3.47.9 at $pin." }
$material = Full (Join-Path $cache "hosted/pub.dev/material_ui-$materialVersion")
$configPath = Join-Path $edition '.dart_tool/package_config.json'
if (!(Test-Path -LiteralPath $configPath -PathType Leaf)) {
    throw 'First use this SDK and PUB_CACHE to run flutter pub get --enforce-lockfile inside this project.'
}
$packages = (Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Json).packages
$configUri = [Uri]::new((Full $configPath))
foreach ($spec in @(@('material_ui', $material), @('flutter', (Full (Join-Path $sdk 'packages/flutter'))))) {
    $pkg = @($packages | Where-Object name -eq $spec[0])
    if ($pkg.Count -ne 1) { throw "Missing resolved package: $($spec[0])" }
    $uri = [Uri]::new($configUri, [string]$pkg[0].rootUri)
    if (!$uri.IsFile -or !(Same (Full $uri.LocalPath) $spec[1])) {
        throw "Resolved $($spec[0]) is outside the requested toolchain. Run pub get with the correct SDK/cache."
    }
}
# Same Android-only order as the upstream CI; no Cupertino/iOS patches.
$frameworkNames = @(
    'modal_barrier', 'text_selection', 'mouse_cursor', 'image_anim', 'layout_builder',
    'navigation_drawer', 'popup_menu', 'fab', 'null_safety_for_selectable_region',
    'selectable_region', 'editable_text', 'text_field', 'scroll_position', 'scrollable',
    'scrollable_gesture', 'draggable_scrollable_sheet', 'scaffold', 'text', 'text_painter',
    'sliver', 'refresh_indicator', 'double_tap_gesture', 'media_query', 'bottom_sheet_android',
    'scroll_view', 'navigator'
)
$materialNames = @(
    'modal_barrier_material', 'navigation_drawer', 'popup_menu', 'fab', 'text_field',
    'scaffold', 'refresh_indicator', 'tabs', 'bottom_sheet_android'
)
$patches = @(
    foreach ($n in $frameworkNames) { @{ root=$sdk; file=(Full (Join-Path $edition "lib/scripts/$n.patch")) } }
    foreach ($n in $materialNames) { @{ root=$material; file=(Full (Join-Path $edition "lib/scripts/material/$n.patch")) } }
)
function Ready($p) {
    & git -C $p.root apply --reverse --check --ignore-space-change $p.file 2>$null
    return $LASTEXITCODE -eq 0
}
# Pub package directories aren't Git worktrees. Do not let git discover an
# unrelated repository above a cache inside someone's project directory.
$previousCeiling = $env:GIT_CEILING_DIRECTORIES
try {
    $env:GIT_CEILING_DIRECTORIES = (Split-Path $material -Parent)
    $pending = @(
        foreach ($p in $patches) {
            if (Ready $p) { continue }
            if (!$Apply) { throw "Missing/unverified patch: $($p.file). Verification changed nothing." }
            & git -C $p.root apply --check --ignore-space-change $p.file
            if ($LASTEXITCODE -ne 0) { throw "Incompatible or partially edited files: $($p.file). No patches applied." }
            $p
        }
    )
    foreach ($p in $pending) {
        & git -C $p.root apply --ignore-space-change --whitespace=nowarn $p.file
        if ($LASTEXITCODE -ne 0) { throw "Stopped at $($p.file); inspect the dedicated toolchain. No resets performed." }
    }
    foreach ($p in $patches) {
        if (!(Ready $p)) { throw "Final readiness check failed: $($p.file)." }
    }
    Write-Output "Android patches ready: $($frameworkNames.Count) Flutter + $($materialNames.Count) material_ui; applied $($pending.Count)."
} finally {
    $env:GIT_CEILING_DIRECTORIES = $previousCeiling
}
