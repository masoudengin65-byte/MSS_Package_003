$ErrorActionPreference = 'Stop'
$root = 'D:\SAFARI\software\forex'
$sourceFolder = $PSScriptRoot
$report = $null
function Write-BuildMessage([string]$message) {
    Write-Host $message
    if ($report) { [IO.File]::AppendAllText($report, $message + [Environment]::NewLine, [Text.Encoding]::UTF8) }
}
function Test-EditorFile([string]$path) {
    if ([string]::IsNullOrWhiteSpace($path) -or ![IO.File]::Exists($path)) { return $false }
    return ([IO.Path]::GetFileName($path) -ieq 'metaeditor64.exe')
}
try {
    if (![IO.Directory]::Exists($sourceFolder)) { throw 'Extract the ZIP first and run Compile_MT5.cmd from the extracted folder.' }
    $out = [IO.Path]::Combine($sourceFolder, ('Compile_Result_' + (Get-Date -Format 'yyyyMMdd_HHmmss_fff')))
    if ([IO.Directory]::Exists($out)) { throw 'Output folder exists. Run again.' }
    [void][IO.Directory]::CreateDirectory($out)
    $report = [IO.Path]::Combine($out,'Compile_Report.txt')
    Write-BuildMessage "MSS Stage 6 build - $(Get-Date)"
    Write-BuildMessage "Search location: $root"
    $paths = @()
    if ([IO.Directory]::Exists($root)) {
        $paths += @(Get-ChildItem -LiteralPath $root -File -Filter 'metaeditor64.exe' -Recurse -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName })
    }
    foreach ($process in @(Get-Process -Name terminal64,metaeditor64 -ErrorAction SilentlyContinue)) {
        try {
            $exe = $process.Path
            if ($exe) { $paths += [IO.Path]::Combine([IO.Path]::GetDirectoryName($exe),'metaeditor64.exe') }
        } catch { continue }
    }
    $editors = @($paths | Where-Object { Test-EditorFile $_ } | Sort-Object -Unique)
    $editor = $null
    Write-BuildMessage "Candidates found: $($editors.Count)"
    if ($editors.Count -eq 1) {
        $candidate = $editors[0]
        if ($candidate.StartsWith(($root + '\'), [StringComparison]::OrdinalIgnoreCase) -and [IO.File]::Exists([IO.Path]::Combine([IO.Path]::GetDirectoryName($candidate),'terminal64.exe'))) {
            $editor = $candidate
        }
    }
    if (!$editor) {
        Write-BuildMessage 'Select metaeditor64.exe from your MT5 installation.'
        Add-Type -AssemblyName System.Windows.Forms
        $picker = New-Object System.Windows.Forms.OpenFileDialog
        try {
            $picker.Title = 'Select your MT5 MetaEditor (metaeditor64.exe)'
            $picker.Filter = 'MT5 MetaEditor|metaeditor64.exe'
            $picker.CheckFileExists = $true
            if ($editors.Count -gt 0) {
                $picker.InitialDirectory = [IO.Path]::GetDirectoryName($editors[0])
            } elseif ([IO.Directory]::Exists($root)) { $picker.InitialDirectory = $root }
            if ($picker.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { throw 'File selection cancelled. No compilation started.' }
            $editor = $picker.FileName
        } finally { $picker.Dispose() }
    }
    if (!(Test-EditorFile $editor)) { throw 'Select an existing metaeditor64.exe file.' }
    Write-BuildMessage "MetaEditor: $editor"
    $names = @('MSS_Stage6_Tester.mq5')
    $success = 0
    foreach ($name in $names) {
        $src = Join-Path $sourceFolder $name
        if (!(Test-Path -LiteralPath $src -PathType Leaf)) { Write-BuildMessage "MISSING: $name"; continue }
        $dest = Join-Path $out $name
        Copy-Item -LiteralPath $src -Destination $dest
        $log = [IO.Path]::ChangeExtension($dest,'log')
        $ex5 = [IO.Path]::ChangeExtension($dest,'ex5')
        Write-BuildMessage ""
        Write-BuildMessage "=== Compiling $name ==="
        try {
            # MetaEditor documented command line: /compile:"path" /log
            $argsText = '/compile:"' + $dest + '" /log'
            $proc = Start-Process -FilePath $editor -ArgumentList $argsText -PassThru
            $deadline = (Get-Date).AddSeconds(120)
            $resultText = ''
            do {
                Start-Sleep -Milliseconds 500
                if (Test-Path -LiteralPath $log -PathType Leaf) {
                    try { $resultText = Get-Content -LiteralPath $log -Raw -ErrorAction Stop } catch { }
                }
                $complete = ($resultText -match '(?im)\bResult\s*:') -or ((Test-Path -LiteralPath $ex5 -PathType Leaf) -and $proc.HasExited)
            } until ($complete -or (Get-Date) -ge $deadline)
            if ($complete) { Start-Sleep -Milliseconds 500 }
            if ([IO.File]::Exists($log)) { $resultText = [IO.File]::ReadAllText($log) }
            if ($resultText) { Write-BuildMessage $resultText }
            else { Write-BuildMessage 'No compiler log available. Check the output directory.' }
            if ((Test-Path -LiteralPath $ex5 -PathType Leaf) -and ((Get-Item -LiteralPath $ex5).Length -gt 0)) {
                if ($resultText -match '(?im)\bResult\s*:\s*[1-9][0-9]*\s+errors?') {
                    Write-BuildMessage 'FAILED: errors reported despite output file.'
                } else {
                    Write-BuildMessage "EX5 generated: $([IO.Path]::GetFileName($ex5))"
                    $success++
                }
            } elseif (!$complete) {
                Write-BuildMessage 'NOT VERIFIED: compile timed out or no result log was produced.'
            } else {
                Write-BuildMessage 'FAILED: EX5 was not generated.'
            }
        } catch { Write-BuildMessage ("FAILED at line {0}: {1}" -f $_.InvocationInfo.ScriptLineNumber, $_.Exception.Message) }
    }
    Write-BuildMessage ""
    Write-BuildMessage "Summary: $success / 1 EX5 files generated."
    Write-BuildMessage "Output directory: $out"
    Write-BuildMessage "Report: $report"
    Write-BuildMessage "Send Compile_Report.txt for any errors or warnings."
    if ($success -ne 1) { exit 1 }
    exit 0
} catch {
    Write-BuildMessage ("ERROR at line {0}: {1}" -f $_.InvocationInfo.ScriptLineNumber, $_.Exception.Message)
    Write-BuildMessage "Report: $report"
    exit 1
}
