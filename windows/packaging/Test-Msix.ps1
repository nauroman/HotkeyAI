<#
.SYNOPSIS
  Installs the CI test package on a disposable GitHub-hosted runner, launches it from Start,
  checks it runs from the package with the welcome window and startup left off, checks it is
  registered to be started again after an update, updates the package while it runs, starts the
  new version the way Windows does after an update, then removes it.
  It trusts a temporary self-signed certificate, so it refuses to run anywhere else.
#>
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Package)

$ErrorActionPreference = 'Stop'
if ($env:GITHUB_ACTIONS -ne 'true' -or $env:RUNNER_ENVIRONMENT -ne 'github-hosted') {
    throw 'Run this installation test on a disposable GitHub-hosted Windows runner.'
}
$Package = (Resolve-Path $Package).Path

# Windows PowerShell's Add-Type compiles C# 5.
Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
using System.Text;

public static class HotkeyAITest
{
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern IntPtr OpenProcess(uint access, bool inherit, int processId);

    [DllImport("kernel32.dll")]
    static extern bool CloseHandle(IntPtr handle);

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)]
    static extern int GetApplicationRestartSettings(IntPtr process, StringBuilder commandLine, ref int size, out int flags);

    // "<flags> <command line>" as the process registered with RegisterApplicationRestart.
    public static string RestartSettings(int processId)
    {
        IntPtr process = OpenProcess(0x0410, false, processId); // PROCESS_QUERY_INFORMATION | PROCESS_VM_READ
        if (process == IntPtr.Zero) throw new Win32Exception();
        try
        {
            int size = 1024;
            int flags;
            StringBuilder commandLine = new StringBuilder(size);
            int result = GetApplicationRestartSettings(process, commandLine, ref size, out flags);
            if (result != 0) return "not registered (HRESULT 0x" + result.ToString("X8") + ")";
            return flags + " " + commandLine;
        }
        finally
        {
            CloseHandle(process);
        }
    }

    [ComImport, Guid("2e941141-7f97-4756-ba1d-9decde894a3d"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IApplicationActivationManager
    {
        [PreserveSig]
        int ActivateApplication([MarshalAs(UnmanagedType.LPWStr)] string appUserModelId,
            [MarshalAs(UnmanagedType.LPWStr)] string arguments, int options, out uint processId);
    }

    [ComImport, Guid("45BA127D-10A8-46EA-8AB7-56EA9078943C")]
    class ApplicationActivationManager { }

    // Starts a packaged app with arguments, as Windows does when it restarts one.
    public static int Activate(string appUserModelId, string arguments)
    {
        IApplicationActivationManager manager = (IApplicationActivationManager)new ApplicationActivationManager();
        uint processId;
        Marshal.ThrowExceptionForHR(manager.ActivateApplication(appUserModelId, arguments, 0, out processId));
        return (int)processId;
    }
}
'@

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

# The package depends on the Windows App Runtime framework (Windows AI). The Store installs it with
# HotkeyAI; here it comes from the NuGet package the build restored.
[xml]$project = Get-Content -LiteralPath (Join-Path $PSScriptRoot '..\src\HotkeyAI\HotkeyAI.csproj') -Raw
$runtimeVersion = ($project.Project.ItemGroup.PackageReference | Where-Object Include -eq 'Microsoft.WindowsAppSDK.Runtime').Version
$nuget = ((& dotnet nuget locals global-packages --list) -replace '^global-packages:\s*', '').Trim()
$framework = Join-Path $nuget "microsoft.windowsappsdk.runtime\$runtimeVersion\tools\MSIX\win10-x64\Microsoft.WindowsAppRuntime.2.msix"
if (!(Test-Path -LiteralPath $framework)) { throw "Windows App Runtime framework not found: $framework" }

Add-AppxPackage -Path $signed -DependencyPath $framework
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

    # Updating the package while HotkeyAI runs (what the Microsoft Store does) closes it. HotkeyAI
    # registers to be started again with --restarted, which Windows 10 and 11 do after the update.
    # Windows Server, which runs this test, closes the app but doesn't start it again (Microsoft
    # Q&A 2243670, same with Server 2025), so the test checks the registration, the update and a
    # start with --restarted one by one. First close the windows the way a user would.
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
    $registered = [HotkeyAITest]::RestartSettings($old[0].Id)
    Write-Host "restart registration: $registered"
    # 11 = RESTART_NO_CRASH | RESTART_NO_HANG | RESTART_NO_REBOOT: only after an update.
    if ($registered -ne '11 --restarted') { throw "Expected '11 --restarted', found '$registered'" }
    Write-Host 'ok: registered to be started again with --restarted, after updates only'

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
    Start-Sleep -Seconds 2
    if (Get-Process -Id $old[0].Id -ErrorAction SilentlyContinue) { throw 'The old copy is still running after the update' }
    Write-Host "ok: updated to $newVersion while running; the old copy was closed"

    $exe = Join-Path $updated.InstallLocation 'HotkeyAI.exe'
    $restartedId = [HotkeyAITest]::Activate(('{0}!HotkeyAI' -f $updated.PackageFamilyName), '--restarted')
    Start-Sleep -Seconds 5
    $restarted = Get-Process -Id $restartedId -ErrorAction SilentlyContinue
    if (!$restarted) { throw 'HotkeyAI started with --restarted did not keep running' }
    if ($restarted.Path -ne $exe) { throw "Unexpected process path $($restarted.Path)" }
    $commandLine = (Get-CimInstance Win32_Process -Filter "ProcessId=$restartedId").CommandLine
    Write-Host "started as: $commandLine"
    if ($commandLine -notmatch '(^|\s)--restarted(\s|$)') { throw 'The new copy did not get --restarted' }
    $count = @(Get-Process HotkeyAI -ErrorAction SilentlyContinue).Count
    if ($count -ne 1) { throw "Expected one HotkeyAI process, found $count" }
    if ($restarted.MainWindowTitle) { throw "Started with --restarted, it opened '$($restarted.MainWindowTitle)' instead of staying in the notification area" }
    Write-Host 'ok: started with --restarted, the new version stays in the notification area'
} finally {
    Get-Process HotkeyAI -ErrorAction SilentlyContinue | Stop-Process -Force
    Get-AppxPackage -Name HotkeyAI.CI | Remove-AppxPackage
}
if (Get-AppxPackage -Name HotkeyAI.CI) { throw 'Package survived uninstall' }
Write-Host 'ok: uninstalled cleanly'
