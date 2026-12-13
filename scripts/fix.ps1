#Requires -Version 7.0
<#
.SYNOPSIS
    Lab 5 -- diagnose and fix the encoding of a CSV file (PowerShell twin of fix.sh).
.EXAMPLE
    ./fix.ps1 -Diagnose -Path staff-broken.csv
.EXAMPLE
    ./fix.ps1 -Path staff-broken.csv -From windows-1251 -OutFile staff-fixed.csv -Bom
#>
[CmdletBinding(DefaultParameterSetName = 'Convert')]
param(
    [Parameter(Mandatory)][string]$Path,
    [Parameter(ParameterSetName = 'Diagnose', Mandatory)][switch]$Diagnose,
    [Parameter(ParameterSetName = 'Convert', Mandatory)][string]$From,
    [Parameter(ParameterSetName = 'Convert', Mandatory)][string]$OutFile,
    [Parameter(ParameterSetName = 'Convert')][switch]$Bom
)
$ErrorActionPreference = 'Stop'

if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
    Write-Error "No such file: $Path"
}
$bytes = [IO.File]::ReadAllBytes((Resolve-Path -LiteralPath $Path))

if ($Diagnose) {
    'First 16 bytes:'
    Format-Hex -InputObject ([byte[]]($bytes | Select-Object -First 16)) | Out-String
    $bomName = switch -Regex (($bytes | Select-Object -First 3 | ForEach-Object { '{0:x2}' -f $_ }) -join '') {
        '^efbbbf' { 'UTF-8 (EF BB BF)'; break }
        '^fffe'   { 'UTF-16 LE (FF FE)'; break }
        '^feff'   { 'UTF-16 BE (FE FF)'; break }
        default   { 'none' }
    }
    "BOM: $bomName"
    $crlf = 0; $lf = 0; $cr = 0
    for ($i = 0; $i -lt $bytes.Length; $i++) {
        if ($bytes[$i] -eq 13) { if ($i + 1 -lt $bytes.Length -and $bytes[$i + 1] -eq 10) { $crlf++; $i++ } else { $cr++ } }
        elseif ($bytes[$i] -eq 10) { $lf++ }
    }
    "CRLF: $crlf  LF only: $lf  CR only: $cr"
    # Is it valid UTF-8 at all?
    try {
        [Text.UTF8Encoding]::new($false, $true).GetString($bytes) | Out-Null
        'Valid UTF-8: yes'
    } catch {
        'Valid UTF-8: no -- a legacy single-byte encoding is likely'
    }
    return
}

# Legacy code pages (1251, 866, ...) need the provider on .NET Core.
[Text.Encoding]::RegisterProvider([Text.CodePagesEncodingProvider]::Instance)
try {
    $src = [Text.Encoding]::GetEncoding($From, [Text.EncoderFallback]::ExceptionFallback, [Text.DecoderFallback]::ExceptionFallback)
} catch {
    Write-Error "Unknown encoding '$From'. Try names such as windows-1251, cp866, utf-16, utf-8."
}

$text = $src.GetString($bytes)
$text = $text.TrimStart([char]0xFEFF)
$text = $text -replace "`r`n", "`n" -replace "`r", "`n"

$out = [IO.Path]::GetFullPath($OutFile, (Get-Location).Path)
if ($out -eq (Resolve-Path -LiteralPath $Path).Path) { Write-Error 'Input and output must differ.' }
[IO.File]::WriteAllText($out, $text, [Text.UTF8Encoding]::new([bool]$Bom))
"converted $Path ($From) -> $OutFile (UTF-8, LF$(if ($Bom) { ', BOM' }))"
