# Ensure Single-Threaded Apartment (STA) mode for Windows Explorer dialogs on local and UNC network shares
if ([System.Threading.Thread]::CurrentThread.ApartmentState -ne 'STA') {
    Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -STA -File `"$PSCommandPath`"" -Wait
    exit
}

Add-Type -AssemblyName System.Windows.Forms

# Save output .txt files into an 'Extract_Results' subfolder inside wherever this script lives
$outputDir = Join-Path -Path $PSScriptRoot -ChildPath "Extract_Results"
if (-not (Test-Path -LiteralPath $outputDir)) {
    New-Item -ItemType Directory -Path $outputDir -Force | Out-Null
}

# Standard Windows File Explorer picker starting at "This PC" root view
$dialog = New-Object System.Windows.Forms.OpenFileDialog
$dialog.InitialDirectory = "::{20D04FE0-3AEA-1069-A2D8-08002B30309D}"
$dialog.RestoreDirectory = $true
$dialog.Filter = "Insta360 Videos (*.mp4;*.insv)|*.mp4;*.insv|All Files (*.*)|*.*"
$dialog.FilterIndex = 1
$dialog.Title = "Open a folder and click Open (scans subfolders), OR select specific files"
$dialog.Multiselect = $true
$dialog.ValidateNames = $false
$dialog.CheckFileExists = $false
$dialog.CheckPathExists = $true
$dialog.FileName = "SCAN_THIS_FOLDER"

if ($dialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) {
    Write-Host "Nothing selected. Exiting." -ForegroundColor Yellow
    exit
}

$filesToScan = @()

foreach ($selectedPath in $dialog.FileNames) {
    $itemName = [System.IO.Path]::GetFileName($selectedPath)

    if ($itemName -like "SCAN_THIS_FOLDER*") {
        $targetFolder = [System.IO.Path]::GetDirectoryName($selectedPath)
        Write-Host "Recursively scanning folder & subfolders: $targetFolder ..." -ForegroundColor Cyan

        $found = Get-ChildItem -LiteralPath $targetFolder -Recurse -File -ErrorAction SilentlyContinue |
                 Where-Object {
                     ($_.Extension -ieq ".mp4" -or $_.Extension -ieq ".insv") -and
                     ($_.Name -notmatch "_10_\d+\.insv$")
                 }
        $filesToScan += $found
    } elseif (Test-Path -LiteralPath $selectedPath -PathType Container) {
        Write-Host "Recursively scanning selected subfolder: $selectedPath ..." -ForegroundColor Cyan

        $found = Get-ChildItem -LiteralPath $selectedPath -Recurse -File -ErrorAction SilentlyContinue |
                 Where-Object {
                     ($_.Extension -ieq ".mp4" -or $_.Extension -ieq ".insv") -and
                     ($_.Name -notmatch "_10_\d+\.insv$")
                 }
        $filesToScan += $found
    } elseif (Test-Path -LiteralPath $selectedPath -PathType Leaf) {
        $filesToScan += Get-Item -LiteralPath $selectedPath
    }
}

$filesToScan = $filesToScan | Select-Object -Unique

if ($filesToScan.Count -eq 0) {
    Write-Host "`nNo .mp4 or .insv files found at that location." -ForegroundColor Yellow
    Read-Host "Press Enter to exit"
    exit
}

$totalFiles = $filesToScan.Count
Write-Host "`nFound $totalFiles video file(s). Scanning Insta360 metadata trailers...`n" -ForegroundColor Cyan

function Read-UInt32BE([System.IO.BinaryReader]$br) {
    $b = $br.ReadBytes(4)
    [Array]::Reverse($b)
    return [BitConverter]::ToUInt32($b, 0)
}

function Read-UInt64BE([System.IO.BinaryReader]$br) {
    $b = $br.ReadBytes(8)
    [Array]::Reverse($b)
    return [BitConverter]::ToUInt64($b, 0)
}

function Format-Timestamp([double]$seconds) {
    if ($seconds -lt 0) { $seconds = 0 }
    $ts = [TimeSpan]::FromSeconds($seconds)
    return "{0:D2}:{1:D2}:{2:D2}.{3:D3}" -f [int]$ts.TotalHours, $ts.Minutes, $ts.Seconds, $ts.Milliseconds
}

# Parses X5 V3 Type 10 (0x0A) marker groups: [GroupID (1 byte)][Count (UInt32)][Count * UInt64 timestamps]
function Parse-V3Type10Markers([byte[]]$payload) {
    $markers = @()
    $p = 0
    while (($p + 5) -le $payload.Length) {
        $groupId = $payload[$p]
        $count   = [BitConverter]::ToUInt32($payload, $p + 1)
        $p += 5

        if ($count -gt 10000 -or ($p + ($count * 8)) -gt $payload.Length) { break }

        for ($k = 0; $k -lt $count; $k++) {
            $rawVal = [BitConverter]::ToUInt64($payload, $p)
            $p += 8
            $markers += [PSCustomObject]@{
                Group  = $groupId
                RawVal = $rawVal
            }
        }
    }
    return $markers
}

$filesWithMarkers = 0
$currentCount = 0

foreach ($file in $filesToScan) {
    $currentCount++
    $filePath     = $file.FullName
    $fileNameOnly = $file.Name
    $baseName     = [System.IO.Path]::GetFileNameWithoutExtension($filePath)
    $outTxt       = Join-Path -Path $outputDir -ChildPath "$baseName.txt"

    # Update live progress bar
    $percent = [int](($currentCount / $totalFiles) * 100)
    Write-Progress -Activity "Scanning Insta360 Video Files ($filesWithMarkers match(es) found so far)" `
                   -Status "File $currentCount of $totalFiles ($percent%) : $fileNameOnly" `
                   -PercentComplete $percent

    try {
        $fs = [System.IO.File]::OpenRead($filePath)
        $br = New-Object System.IO.BinaryReader($fs)

        if ($fs.Length -lt 72) { continue }

        # Locate Insta360 trailer: either at EOF (.insv) OR inside top-level 'inst' atom (.mp4)
        $trailerEndOffset = $null

        $fs.Seek(-72, [System.IO.SeekOrigin]::End) | Out-Null
        $eofFooter = $br.ReadBytes(72)
        $eofMagic  = -join ($eofFooter[40..71] | ForEach-Object { [char]$_ })

        if ($eofMagic -eq "8db42d694ccc418790edff439fe026b4" -or $eofMagic -eq "8db42d694ccc418790edff439fe026bf") {
            $trailerEndOffset = $fs.Length
            $footer = $eofFooter
        } else {
            $fs.Seek(0, [System.IO.SeekOrigin]::Begin) | Out-Null
            while ($fs.Position + 8 -le $fs.Length) {
                $atomStart = $fs.Position
                $atomSize  = [uint64](Read-UInt32BE $br)
                $atomType  = -join ($br.ReadBytes(4) | ForEach-Object { [char]$_ })
                $hdrLen    = 8

                if ($atomSize -eq 1) {
                    $atomSize = Read-UInt64BE $br
                    $hdrLen   = 16
                } elseif ($atomSize -eq 0) {
                    $atomSize = [uint64]($fs.Length - $atomStart)
                }

                if ($atomSize -lt $hdrLen) { break }

                if ($atomType -eq "inst") {
                    $instEnd = [long]($atomStart + $atomSize)
                    if ($instEnd -ge 72 -and $instEnd -le $fs.Length) {
                        $fs.Seek($instEnd - 72, [System.IO.SeekOrigin]::Begin) | Out-Null
                        $instFooter = $br.ReadBytes(72)
                        $instMagic  = -join ($instFooter[40..71] | ForEach-Object { [char]$_ })
                        if ($instMagic -eq "8db42d694ccc418790edff439fe026b4" -or $instMagic -eq "8db42d694ccc418790edff439fe026bf") {
                            $trailerEndOffset = $instEnd
                            $footer = $instFooter
                        }
                    }
                    break
                }

                $nextPos = $atomStart + $atomSize
                if ($nextPos -gt $fs.Length -or $nextPos -le $atomStart) { break }
                $fs.Seek($nextPos, [System.IO.SeekOrigin]::Begin) | Out-Null
            }
        }

        if ($null -eq $trailerEndOffset) { continue }

        $trailerSize  = [BitConverter]::ToUInt32($footer, 32)
        $trailerVer   = [BitConverter]::ToUInt32($footer, 36)
        $trailerStart = $trailerEndOffset - $trailerSize
        $recordsEnd   = $trailerEndOffset - 72

        $extractedMarkers = @()

        if ($trailerVer -ge 3) {
            # Read the trailing 512 bytes before the 72-byte footer to locate the Type 10 (0x0A) V3 directory slot
            $scanLen = [Math]::Min(512, $trailerSize - 72)
            $fs.Seek($recordsEnd - $scanLen, [System.IO.SeekOrigin]::Begin) | Out-Null
            $dirRegion = $br.ReadBytes($scanLen)

            for ($i = 0; ($i + 10) -le $dirRegion.Length; $i++) {
                # Match 2-byte Type = 0x000A (10)
                if ($dirRegion[$i] -eq 0x0A -and $dirRegion[$i + 1] -eq 0x00) {
                    $fSize   = [BitConverter]::ToUInt32($dirRegion, $i + 2)
                    $fOffset = [BitConverter]::ToUInt32($dirRegion, $i + 6)

                    # Validate plausible Type 10 block bounds
                    if ($fSize -ge 35 -and $fSize -le 65536 -and ($fOffset + $fSize) -le ($trailerSize - 72)) {
                        $fs.Seek($trailerStart + $fOffset, [System.IO.SeekOrigin]::Begin) | Out-Null
                        $payload = $br.ReadBytes($fSize)
                        $parsed  = Parse-V3Type10Markers $payload
                        if ($parsed.Count -gt 0) {
                            $extractedMarkers += $parsed
                            break
                        }
                    }
                }
            }
        } else {
            # Legacy V1/V2 Sequential Record Chain (FrameType 6)
            $pos = $trailerStart
            while ($pos -lt $recordsEnd) {
                $fs.Seek($pos, [System.IO.SeekOrigin]::Begin) | Out-Null
                if (($recordsEnd - $pos) -lt 6) { break }

                $frameType = $br.ReadByte()
                $version   = $br.ReadByte()
                $size      = [BitConverter]::ToUInt32($br.ReadBytes(4), 0)

                if ($size -eq 0 -or ($pos + 6 + $size) -gt $recordsEnd) { break }

                if ($frameType -eq 6) {
                    $payload = $br.ReadBytes($size)
                    for ($offset = 0; ($offset + 8) -le $payload.Length; $offset += 8) {
                        $rawVal = [BitConverter]::ToUInt64($payload, $offset)
                        $extractedMarkers += [PSCustomObject]@{ Group = 1; RawVal = $rawVal }
                    }
                }
                $pos += 6 + $size
            }
        }

        if ($extractedMarkers.Count -gt 0) {
            $filesWithMarkers++
            Write-Host "[MATCH] $fileNameOnly ($($extractedMarkers.Count) marker(s))" -ForegroundColor Green

            $outputLines = @("Source File: $filePath", "Extracted Highlight Markers:", "----------------------------")
            $index = 1

            foreach ($m in ($extractedMarkers | Sort-Object RawVal)) {
                $val = $m.RawVal
                if ($val -gt 100000000) {
                    $sec = $val / 1000000.0
                } else {
                    $sec = $val / 1000.0
                }

                $formatted = Format-Timestamp $sec
                $line = "Marker #$index : $formatted"
                Write-Host "    $line" -ForegroundColor White
                $outputLines += $line
                $index++
            }

            $outputLines | Out-File -FilePath $outTxt -Encoding UTF8
        }
    } catch {
        Write-Warning "Could not read $fileNameOnly : $_"
    } finally {
        if ($br) { $br.Close() }
        if ($fs) { $fs.Close() }
    }
}

Write-Progress -Activity "Scanning Insta360 Video Files" -Completed

Write-Host "`n==========================================" -ForegroundColor Cyan
Write-Host "Scan complete! Scanned $totalFiles video file(s)." -ForegroundColor Cyan
Write-Host "Found markers in $filesWithMarkers file(s)." -ForegroundColor Green
if ($filesWithMarkers -gt 0) {
    Write-Host "Saved .txt files to: $outputDir" -ForegroundColor Yellow
}
Write-Host "==========================================" -ForegroundColor Cyan
Read-Host "`nPress Enter to exit"
