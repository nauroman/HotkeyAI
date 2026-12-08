<#
.SYNOPSIS
  Installs the CI test package on a disposable GitHub-hosted runner, launches it from Start,
  checks it runs from the package with the welcome window and startup left off, updates the
  package while the app runs and checks Windows starts it again, then removes it.
  It trusts a temporary self-signed certificate, so it refuses to run anywhere else.
#>
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Package)

$ErrorActionPreference = 'Stop'
if ($env:GITHUB_ACTIONS -ne 'true' -or $env:RUNNER_ENVIRONMENT -ne 'github-hosted') {
    throw 'Run this installation test on a disposable GitHub-hosted Windows runner.'
}
$Package = (Resolve-Path $Package).Path

$cert = New-SelfSignedCertificate -Type CodeSigningCert -Subject 'CN=HotkeyAI.CI' -CertStoreLocation Cert:\CurrentUser\My
$public = Join-Path $env:RUNNER_TEMP 'HotkeyAI.CI.cer'
Export-Certificate -Cert $cert -FilePath $public | Out-Null
Import-Certificate -FilePath $public -CertStoreLocation Cert:\LocalMachine\TrustedPeople | Out-Null
$signed = Join-Path $env:RUNNER_TEMP (Split-Path $Package -Leaf)
Copy-Item -LiteralPath $Package -Destination $signed
$bin = Join-Path ${env:ProgramFiles(x86)} 'Windows Kits\10\bin'
$signtool = Get-ChildItem $bin -Directory | Where-Object Name -match '^10\.' | Sort-Object { [version]$_.Name } -Descending |
    ForEach-Object { Join-Path $_.FullName 'x64\signtool.exe' } | Where-Object { Test-Path $_ } | Select-Object -First 1
& $signtool sign /fd SHA256 /sha1 $cert.Thumbprint $signed
if ($LASTEXITCODE) { throw 'Signing the test package failed' }

Add-AppxPackage -Path $signed
$app = Get-AppxPackage -Name HotkeyAI.CI
if (!$app) { throw 'Package registration failed' }
try {
    Start-Process explorer.exe -ArgumentList ("shell:AppsFolder\{0}!HotkeyAI" -f $app.PackageFamilyName)
    $proc = $null
    for ($i = 0; $i -lt 60 -and !$proc; $i++) {
        Start-Sleep -Milliseconds 500
        $proc = Get-Process HotkeyAI -ErrorAction SilentlyContinue | Where-Object MainWindowTitle -eq 'Welcome to HotkeyAI'
    }
    if (!$proc) { throw 'The packaged app did not show its welcome window' }
    if ($proc.Path -ne (Join-Path $app.InstallLocation 'HotkeyAI.exe')) { throw "Unexpected process path $($proc.Path)" }
    Write-Host 'ok: launched from Start, welcome window shown'

    $task = "HKCU:\Software\Classes\Local Settings\Software\Microsoft\Windows\CurrentVersion\AppModel\SystemAppData\$($app.PackageFamilyName)\HotkeyAIStartup"
    if ((Test-Path -LiteralPath $task) -and (Get-ItemPropertyValue -LiteralPath $task -Name State -ErrorAction SilentlyContinue) -eq 2) {
        throw 'Startup was turned on without the user asking'
    }
    Write-Host 'ok: open-at-sign-in is off until the user turns it on'

    # A second launch must not start a second copy.
    Start-Process explorer.exe -ArgumentList ("shell:AppsFolder\{0}!HotkeyAI" -f $app.PackageFamilyName)
    Start-Sleep -Seconds 4
    $count = @(Get-Process HotkeyAI -ErrorAction SilentlyContinue).Count
    if ($count -ne 1) { throw "Expected one HotkeyAI process after a second launch, found $count" }
    Write-Host 'ok: a second launch reuses the running copy'

    # Updating the package while HotkeyAI runs (what the Microsoft Store does) closes it, and
    # Windows must start it again in the notification area. First close its windows the way a
    # user would, so it runs from the notification area only.
    for ($i = 0; $i -lt 10; $i++) {
        $proc = Get-Process HotkeyAI -ErrorAction SilentlyContinue | Select-Object -First 1
        if (!$proc -or !$proc.MainWindowTitle) { break }
        Write-Host "closing '$($proc.MainWindowTitle)'"
        [void]$proc.CloseMainWindow()
        Start-Sleep -Seconds 2
    }
    $old = @(Get-Process HotkeyAI -ErrorAction SilentlyContinue)
    if ($old.Count -ne 1) { throw "Expected HotkeyAI to keep running after its windows closed, found $($old.Count) processes" }
    if ($old[0].MainWindowTitle) { throw "Could not close '$($old[0].MainWindowTitle)'" }
    # Windows only restarts a copy that has been running for at least 60 seconds.
    $wait = 65 - ((Get-Date) - $old[0].StartTime).TotalSeconds
    if ($wait -gt 0) { Start-Sleep -Seconds ([int][math]::Ceiling($wait)) }

    # The update: the same package with the version's last part raised by one.
    $makeAppx = Join-Path (Split-Path $signtool) 'makeappx.exe'
    $unpacked = Join-Path $env:RUNNER_TEMP 'HotkeyAI.update'
    & $makeAppx unpack /p $Package /d $unpacked /o | Out-Host
    if ($LASTEXITCODE) { throw 'Unpacking the test package failed' }
    foreach ($generated in 'AppxBlockMap.xml', '[Content_Types].xml', 'AppxSignature.p7x', 'AppxMetadata') {
        $path = Join-Path $unpacked $generated
        if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path -Recurse -Force }
    }
    $manifestPath = Join-Path $unpacked 'AppxManifest.xml'
    $manifest = New-Object xml
    $manifest.Load($manifestPath)
    $v = [version]$manifest.Package.Identity.Version
    $newVersion = '{0}.{1}.{2}.{3}' -f $v.Major, $v.Minor, $v.Build, ($v.Revision + 1)
    $manifest.Package.Identity.Version = $newVersion
    $manifest.Save($manifestPath)
    $update = Join-Path $env:RUNNER_TEMP ("HotkeyAI_{0}_update.msix" -f $newVersion)
    & $makeAppx pack /d $unpacked /p $update /o | Out-Host
    if ($LASTEXITCODE) { throw 'Packing the update failed' }
    & $signtool sign /fd SHA256 /sha1 $cert.Thumbprint $update
    if ($LASTEXITCODE) { throw 'Signing the update failed' }

    Add-AppxPackage -Path $update -ForceApplicationShutdown
    $updated = Get-AppxPackage -Name HotkeyAI.CI
    if ($updated.Version -ne $newVersion) { throw "Expected version $newVersion after the update, found $($updated.Version)" }
    Write-Host "ok: updated to $newVersion while running"
    if (Get-Process -Id $old[0].Id -ErrorAction SilentlyContinue) { throw 'The old copy is still running after the update' }

    $exe = Join-Path $updated.InstallLocation 'HotkeyAI.exe'
    $restarted = $null
    for ($i = 0; $i -lt 120 -and !$restarted; $i++) {
        Start-Sleep -Milliseconds 500
        $restarted = Get-Process HotkeyAI -ErrorAction SilentlyContinue | Where-Object Path -eq $exe | Select-Object -First 1
    }
    if (!$restarted) { throw 'Windows did not start HotkeyAI again after the update' }
    $commandLine = (Get-CimInstance Win32_Process -Filter "ProcessId=$($restarted.Id)").CommandLine
    Write-Host "restarted as: $commandLine"
    if ($commandLine -notmatch '(^|\s)--restarted(\s|$)') { throw 'The restarted copy did not get --restarted' }
    Start-Sleep -Seconds 5
    $count = @(Get-Process HotkeyAI -ErrorAction SilentlyContinue).Count
    if ($count -ne 1) { throw "Expected one HotkeyAI process after the restart, found $count" }
    $title = (Get-Process -Id $restarted.Id).MainWindowTitle
    if ($title) { throw "The restarted copy opened '$title' instead of staying in the notification area" }
    Write-Host 'ok: after an update Windows starts HotkeyAI again, in the notification area'
} finally {
    Get-Process HotkeyAI -ErrorAction SilentlyContinue | Stop-Process -Force
    Get-AppxPackage -Name HotkeyAI.CI | Remove-AppxPackage
}
if (Get-AppxPackage -Name HotkeyAI.CI) { throw 'Package survived uninstall' }
Write-Host 'ok: uninstalled cleanly'
