[CmdletBinding()]
param(
    [Parameter(Mandatory = $true, Position = 0)]
    [ValidateNotNullOrEmpty()]
    [string]$TccPath
)

$ErrorActionPreference = "Stop"

if (-not [System.IO.Path]::IsPathRooted($TccPath)) {
    throw "Передай повний абсолютний шлях до конкретного tcc.exe; пошук через PATH не допускається."
}

$item = Get-Item -LiteralPath $TccPath -ErrorAction Stop
if ($item.PSIsContainer) {
    throw "Вказаний шлях є каталогом, а не виконуваним файлом."
}
$resolvedPath = $item.FullName

# Читаємо PE-заголовок без запуску або зміни файла.
$stream = $null
$reader = $null
try {
    $stream = [System.IO.File]::Open(
        $resolvedPath,
        [System.IO.FileMode]::Open,
        [System.IO.FileAccess]::Read,
        [System.IO.FileShare]::Read
    )
    $reader = [System.IO.BinaryReader]::new($stream)

    if ($reader.ReadUInt16() -ne 0x5A4D) {
        throw "Файл не має DOS/PE-заголовка Windows."
    }

    $stream.Position = 0x3C
    $peOffset = $reader.ReadInt32()
    if ($peOffset -lt 64 -or $peOffset -gt ($stream.Length - 6)) {
        throw "PE-заголовок виходить за межі файла."
    }

    $stream.Position = $peOffset
    if ($reader.ReadUInt32() -ne 0x00004550) {
        throw "Підпис PE не знайдено."
    }

    $machine = $reader.ReadUInt16()
    $machineHex = "0x{0:X4}" -f $machine
    $architecture = switch ($machine) {
        0x8664 { "x86_64" }
        0x014C { "x86" }
        0xAA64 { "ARM64" }
        default { "unknown" }
    }
}
finally {
    if ($reader) { $reader.Dispose() }
    elseif ($stream) { $stream.Dispose() }
}

$hash = (Get-FileHash -LiteralPath $resolvedPath -Algorithm SHA256).Hash.ToLowerInvariant()
$versionLines = @(& $resolvedPath -v 2>&1 | ForEach-Object { $_.ToString() })
$versionExitCode = $LASTEXITCODE
$versionOutput = $versionLines -join "`n"

$report = [pscustomobject]@{
    format = "SENS-TCC-BOOTSTRAP-IDENTITY-v1"
    captured_at_utc = (Get-Date).ToUniversalTime().ToString("o")
    path = $resolvedPath
    size_bytes = $item.Length
    architecture = $architecture
    pe_machine = $machineHex
    sha256 = $hash
    tcc_version_exit_code = $versionExitCode
    tcc_version_output = $versionOutput
}

$report | ConvertTo-Json -Depth 4

if ($versionExitCode -ne 0) {
    exit 2
}
