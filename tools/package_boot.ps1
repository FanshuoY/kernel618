param(
    [Parameter(Mandatory = $true)][string]$Image,
    [string]$StockBoot = "analysis\pja110\backup\boot_a.img",
    [string]$Out = "out\boot-pja110-stageA.img"
)

$ErrorActionPreference = "Stop"
$root = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$magiskboot = Join-Path $root "Wintools\magiskboot.exe"
function Resolve-Input([string]$path) {
    if ([IO.Path]::IsPathRooted($path)) { return (Resolve-Path -LiteralPath $path).Path }
    return (Resolve-Path -LiteralPath (Join-Path $root $path)).Path
}
$stock = Resolve-Input $StockBoot
$image = Resolve-Input $Image
$outPath = if ([IO.Path]::IsPathRooted($Out)) { $Out } else { [IO.Path]::GetFullPath((Join-Path $root $Out)) }

if (-not (Test-Path -LiteralPath $magiskboot)) { throw "magiskboot not found: $magiskboot" }
if (-not (Test-Path -LiteralPath $stock)) { throw "stock boot not found: $stock" }
if (-not (Test-Path -LiteralPath $image)) { throw "Image not found: $image" }

$work = Join-Path $env:TEMP ("pja110-boot-" + [Guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Force -Path $work | Out-Null
$outDir = Split-Path -Parent $outPath
if ($outDir) { New-Item -ItemType Directory -Force -Path $outDir | Out-Null }

Push-Location $work
try {
    & $magiskboot unpack -h $stock
    if ($LASTEXITCODE -ne 0) { throw "magiskboot unpack failed: $LASTEXITCODE" }
    Copy-Item -LiteralPath $image -Destination (Join-Path $work "kernel") -Force
    & $magiskboot repack $stock $outPath
    if ($LASTEXITCODE -ne 0) { throw "magiskboot repack failed: $LASTEXITCODE" }
}
finally {
    Pop-Location
    Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
}

$item = Get-Item -LiteralPath $outPath
Write-Output ("boot image: {0} ({1} bytes)" -f $item.FullName, $item.Length)
