Add-Type -TypeDefinition @"
using System;
using System.Text;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;

public class DriveMapper
{
    private class Kernel32
    {
        [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Auto)]
        public static extern uint QueryDosDevice(string lpDeviceName, StringBuilder lpTargetPath, uint ucchMax);
    }

    public class DriveInfo
    {
        public string DriveLetter { get; set; }
        public string DevicePath { get; set; }
        public string FileSystem { get; set; }
    }

    public static DriveInfo GetDriveMapping(string driveLetter)
    {
        string fileSystem = null;
        var stringBuilder = new StringBuilder(65536);
        uint returnLength = Kernel32.QueryDosDevice(driveLetter, stringBuilder, (uint)stringBuilder.Capacity);

        if (returnLength == 0) {
            return null; 
        }

        foreach (var drive in System.IO.DriveInfo.GetDrives()) {
            if (string.Equals(drive.Name.TrimEnd('\\'), driveLetter, StringComparison.OrdinalIgnoreCase)) {
                fileSystem = drive.DriveFormat;
                break;
            }
        }

        return new DriveInfo {
            DriveLetter = driveLetter,
            DevicePath = stringBuilder.ToString(),
            FileSystem = fileSystem
        };
    }
}
public class Registry
{
    [DllImport("advapi32.dll", CharSet = CharSet.Unicode)]
    private static extern int RegOpenKeyEx(UIntPtr hKey, string lpSubKey, uint ulOptions, int samDesired, out SafeRegistryHandle phkResult);

    [DllImport("advapi32.dll")]
    private static extern int RegQueryInfoKey(
        SafeRegistryHandle hKey, StringBuilder lpClass,
        ref uint lpcClass, IntPtr lpReserved, 
        out uint lpcSubKeys, out uint lpcbMaxSubKeyLen,
        out uint lpcbMaxClassLen, out uint lpcValues,
        out uint lpcbMaxValueNameLen, out uint lpcbMaxValueLen, 
        out uint lpcbSecurityDescriptor, out long lpftLastWriteTime);

    public static DateTime GetLastWriteTime(string subKey)
    {
        uint dummy = 0;
        long fileTime;
        SafeRegistryHandle hKey;
    
        RegOpenKeyEx((UIntPtr)0x80000002u, subKey, 0, 0x20019, out hKey);

        RegQueryInfoKey(
            hKey, null, ref dummy,
            IntPtr.Zero, out dummy, out dummy,
            out dummy, out dummy, out dummy,
            out dummy, out dummy, out fileTime);
        
        return DateTime.FromFileTimeUtc(fileTime).ToLocalTime();
    }
}
"@

Start-Sleep 1
cls

Write-Host "[- Script made by AguaConGas17 -]" -ForegroundColor Blue
Write-Host " > https://github.com/AguaConGas17" -ForegroundColor Blue
Write-Host " > discord.gg/ssa`n" -ForegroundColor Blue

$admin = [Security.Principal.WindowsBuiltInRole]::Administrator
$current = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = [Security.Principal.WindowsPrincipal]::new($current)

if (!$principal.IsInRole($admin)){
    Write-Host "Administrator privileges required: Run this script as admin" -ForegroundColor Red
    exit
}

function Get-Records($message, $logName, $eventID, $maxEvents = 1) {
    $event = Get-WinEvent -LogName $logName -FilterXPath "*[System[EventID=$eventID]]" -MaxEvents $maxEvents -ErrorAction SilentlyContinue
    $record = @{
        "Color" = [ConsoleColor]::Green
        "TimeCreated" = "No records found after boot time..."
    }

    if ($event) {
        if ($event.TimeCreated -ge $bootTime) {
            $record["TimeCreated"] = $event.TimeCreated.ToString($dateFormat)
            $record["Color"] = [ConsoleColor]::Red
        }
    }

    Write-Host "  $($message):`t" -NoNewline
    Write-Host $record.TimeCreated -ForegroundColor $record.Color
}

function Get-MinecraftProcess() {
    $hsperfdataPath = "$env:TEMP\hsperfdata_$env:USERNAME"
    $minecraftProcesses = @()

    if (Test-Path $hsperfdataPath) {
        $javaInstances = (Get-ChildItem -LiteralPath $hsperfdataPath -Force).Name

        foreach ($javaPID in $javaInstances) {
            $process = Get-CimInstance Win32_Process -Filter "ProcessId=$javaPID" -ErrorAction SilentlyContinue
            $startTime = $process.CreationDate
            $upTime = ($date - $startTime)
            $commandLine =$process.CommandLine

            if (!$commandLine) {
                continue
            }

            $minecraftUsername = [regex]::Match($commandLine, '--username\s+(\S+)').Groups[1].Value

            $arguments = @{
                "addMods" = [regex]::Match($commandLine, '-D(?:fabric|loader)\.addMods=(?:"([^"]+)"|(\S+))')
                "gameDir" = [regex]::Match($commandLine, '--gameDir\s+(?:"([^"]*)"|(\S+))')
            }

            if (!$arguments.Gamedir.Success) {
                continue
            }

            $minecraftProcesses += [PSCustomObject]@{
                Title = $process.ProcessName
                Username = $minecraftUsername
                Arguments = $arguments
                StartTime = $startTime.ToString($dateFormat)
                UpTime = (("{0}d {1}h {2}m {3}s" -f $upTime.Days, $upTime.Hours, $upTime.Minutes, $upTime.Seconds))
            }
        }
    }

    return $minecraftProcesses
}

$date = Get-Date
$dateFormat = "yyyy-MM-dd HH:mm:ss"
$titleColor = [ConsoleColor]::DarkCyan
$subtitleColor = [ConsoleColor]::Cyan

Write-Host "GENERAL INFORMATION" -ForegroundColor $titleColor

$bootTime = (Get-CimInstance Win32_OperatingSystem).LastBootUpTime
$strBootTime = $bootTime.ToString($dateFormat)
$systemUpTime = $date - $bootTime
$strUpTime = ("{0}d {1}h {2}m {3}s" -f $systemUpTime.Days, $systemUpTime.Hours, $systemUpTime.Minutes, $systemUpTime.Seconds)
$volumes = Get-CimInstance Win32_Volume | Where-Object { $_.DriveLetter }

Write-Host "Boot Time: $strBootTime ($strUpTime)"
Write-Host "Connected Drives:"

foreach ($volume in $volumes) {
    $drive = [DriveMapper]::GetDriveMapping($volume.DriveLetter)

    Write-Host "  $($drive.DriveLetter) $($drive.DevicePath) $($drive.FileSystem)" -ForegroundColor Green
}

Write-Host "`nMINECRAFT INFORMATION" -ForegroundColor $titleColor

$mcProcesses = Get-MinecraftProcess
if ($mcProcesses) {
    foreach ($process in $mcProcesses) {
        Write-Host "  $($process.Username) '$($process.Title)' started at $($process.StartTime) ($($process.UpTime))" -ForegroundColor Green

        foreach ($argument in $process.Arguments.GetEnumerator()) {
            if ($argument.Value.Success) {
                $argumentColor = if ($argument.Value -like "*addMods*") { [ConsoleColor]::Red } else { [Console]::ForegroundColor }
                Write-Host "  L $($argument.Value)" -ForegroundColor $argumentColor
            }
        }
    }
}
else {
    Write-Host "Minecraft Process: No minecraft processes found..."
}

Write-Host "`nSERVICES STATUS" -ForegroundColor $titleColor

$allServices = Get-CimInstance Win32_Service
$services = @(
    "AppInfo", "BAM", "Diagtrack", "DPS", "DcomLaunch", "DusmSvc",
    "EventLog", "PcaSvc", "Schedule", "SysMain", "WSearch"
)

foreach ($service in $services) {
    $serviceInfo = $allServices.Where({ $service -eq $_.Name })
    $processID = $serviceInfo.ProcessId

    if ($processID) {
        $process = Get-Process -Id $processID
        $startTime = $process.StartTime.ToString($dateFormat)
        $state = $serviceInfo.State
    }
    else {
        $serviceInfo = Get-Service -Name $service
        $startTime = "Unknown"
        $state = $serviceInfo.Status
    }

    $stateColor = if ($state -eq "Running") { [ConsoleColor]::Green } else { [ConsoleColor]::Red }

    Write-Host ("{0,-11}"-f $service) -NoNewline
    Write-Host $state -ForegroundColor $stateColor -NoNewline
    Write-Host " $startTime"
}

Write-Host "`nWINDOWS EVENT LOGS" -ForegroundColor $titleColor

Write-Host "L Suspicious Events" -ForegroundColor $subtitleColor

Get-Records -message "USNJournal Deletion" -logName "Application" -eventID "3079"
Get-Records -message "System Time Change" -logName "Security" -eventID "4616"
Get-Records -message "Event Logs Deletion" -logName "System" -eventID "104"
Get-Records -message "Secur. Log Deletion" -logName "Security" -eventID "1102"

Write-Host "L Logs Integrity (Last Modified)" -ForegroundColor $subtitleColor

$regWinevt = "SOFTWARE\Microsoft\Windows\CurrentVersion\WINEVT\Channels"
$regEventLog = "SYSTEM\CurrentControlSet\Services\EventLog"
$eventlogs = @{
    "Windows Application Log:" = [Registry]::GetLastWriteTime("$regEventLog\Application")
    "Windows Security Log:" = [Registry]::GetLastWriteTime("$regEventLog\Security")
    "Windows System Log:" = [Registry]::GetLastWriteTime("$regEventLog\System")
    "Pwsh\Operational Log:" = [Registry]::GetLastWriteTime("$regWinevt\Microsoft-Windows-PowerShell/Operational")
}

foreach ($log in $eventlogs.GetEnumerator()) {
    $modifiedTime = $log.Value.ToString($dateFormat)

    Write-Host ("  {0,-24} " -f $log.Key) -NoNewline

    if ($log.Value -gt $bootTime) {
        Write-Host $modifiedTime -ForegroundColor Red 
    } 
    else {
        Write-Host "Not modified during boot time" -ForegroundColor Green
    }
}

Write-Host "`nCOMMON FILES" -ForegroundColor $titleColor

Write-Host "L Recycle Bin" -ForegroundColor $subtitleColor
$recyclePath = "$env:SystemDrive\`$recycle.bin"

if (Test-Path $recyclePath) {
    $recycleTime = $null
    $lastItem = "No items found"
    $totalItems = 0

    Get-ChildItem -LiteralPath $recyclePath -Force | ForEach-Object {
        if ($_.LastWriteTime -gt $recycleTime) {
            $recycleTime = $_.LastWriteTime
        }

        $items = Get-ChildItem -LiteralPath $_.FullName -Force
        $totalItems += $items.Count
        foreach ($item in $items) {
            if ($lastItem -eq "No items found") {
                $lastItem = $item
            }
            elseif ($item.LastWriteTime -ge $lastItem.LastWriteTime) {
                $lastItem = $item
            }
        }
    }

    if ($recycleTime) {
        $strRecycleTime = $recycleTime.ToString($dateFormat)
    }
    else {
        $strRecycleTime = (Get-Item -LiteralPath $recyclePath).LastWriteTime.ToString($dateFormat)
    }

    Write-Host "  Modified Time: $strRecycleTime"
    Write-Host "  Last Deleted:  $($lastItem.Name)"
    Write-Host "  Deleted Items: $totalItems"
}
else {
    Write-Host "  $recyclePath not found..." -ForegroundColor Red
}

Write-Host "L Console Host History" -ForegroundColor $subtitleColor

$pwshHistoryPath = (Get-PSReadLineOption).HistorySavePath
if (Test-Path $pwshHistoryPath) {
    $historyItem = Get-Item -LiteralPath $pwshHistoryPath -Force
    $historyTime = $historyItem.LastWriteTime.ToString($dateFormat)
    $historyAttributes = $historyItem.Attributes

    $historyIsHidden = $historyAttributes -band [IO.FileAttributes]::Hidden
    $lastCommand = Get-Content -LiteralPath $pwshHistoryPath -Last 1
    $attributesColor = if ($historyItem.IsReadOnly -or $historyIsHidden) { [ConsoleColor]::Red } else { [ConsoleColor]::Green }

    if ($lastCommand -eq "}") {
        $lastCommand = "Scriptblock"
    }

    Write-Host "  Modified Time: $historyTime"
    Write-Host "  Last Command:  $lastCommand"
    Write-Host "  Attributes:    " -NoNewline
    Write-Host $historyAttributes -ForegroundColor $attributesColor
}
else {
    Write-Host "  $pwshHistoryPath not found..." -ForegroundColor Red
}

Write-Host "L Hosts" -ForegroundColor $subtitleColor

$hostsPath = "$env:SystemRoot\System32\Drivers\etc\hosts"
if (Test-Path $hostsPath) {
    $hostsItem = Get-Item -LiteralPath $hostsPath -Force
    $hostsTime = $hostsItem.LastWriteTime.ToString($dateFormat)
    $hostsAttributes = $hostsItem.Attributes

    $hostsIsHidden = $hostsAttributes -band [IO.FileAttributes]::Hidden
    $hostsColor = if ($hostsItem.IsReadOnly -or $hostsIsHidden) { [ConsoleColor]::Red } else { [ConsoleColor]::Green }
    $hostsContent = Get-Content -LiteralPath $hostsPath -Force

    $suspiciousLines = 0
    $blockedHosts = @()
    $message = @{ 
        "Message" = "No suspicious lines found"
        "Color" = [ConsoleColor]::Green
    }

    foreach ($line in $hostsContent) {
        if ($line.StartsWith("#") -or [string]::IsNullOrEmpty($line)) {
            continue
        }

        $blockedHosts += $line
        $suspiciousLines++
    }

    if ($suspiciousLines -gt 0) {
        if ($suspiciousLines -gt 3) {
            $otherLines = $suspiciousLines - 3
            $examples = "$($blockedHosts[0]), $($blockedHosts[1]), $($blockedHosts[2]), and $otherLines more"
        }
        else {
            $examples = $blockedHosts -join ", "
        }
        $message = @{
            "Message" = "$suspiciousLines suspicious lines found ($examples)"
            "Color" = [ConsoleColor]::Red
        }
    }

    Write-Host "  Modified Time: $hostsTime"
    Write-Host "  Attributes:   " -NoNewline
    Write-Host $hostsAttributes -ForegroundColor $hostsColor
    Write-Host "  $($message.Message)" -ForegroundColor $message.Color
}
else {
    Write-Host "  $hostsPath not found..." -ForegroundColor Red
}

Write-Host "L Temp" -ForegroundColor $subtitleColor

if (Test-Path $env:TEMP) {
    $javaLauncherPath = "$env:TEMP\Javalauncher.log"
    $jnativeHookFiles = Get-ChildItem -LiteralPath $env:TEMP -Filter "jnativehook*.dll"

    if (Test-Path $javaLauncherPath) {
        $regex = '\[(\d{4}/\d{2}/\d{2} \d{2}:\d{2}:\d{2}\.\d{3})[\s\S]*?(?:(?!\[\d{4}/)[\s\S])*?CreateProcess\([^,]+, "([A-Z]:\\.*?\\javaw?\.exe)" (?:-jar )?(.+?)\) succeeded; PID=(\d+)'
        $content = [IO.File]::ReadAllText($javaLauncherPath)

        $entries = [regex]::Matches($content, $regex)
        $lastEntry = $entries | Select-Object -Last 1
        $executionTime = [datetime]($lastEntry.Groups[1].Value)

        $lastEntrySTR = ("{0} {1} {2}" -f $executionTime.ToString($dateFormat), $lastEntry.Groups[3].Value, $lastEntry.Groups[4].Value)

        Write-Host "  JavaLauncherLog: " -NoNewline

        if ($executionTime -ge $bootTime) {
            Write-Host "$($entries.count) execution(s) found (Last: $lastEntrySTR)" -ForegroundColor Red
        }
        else {
            Write-Host "$($entries.count) execution(s) found (OUT INSTANCE)" -ForegroundColor Green
        }
    }
    else {
        Write-Host "  JavaLauncherLog: Not found" -ForegroundColor Green
    }

    if ($jnativeHookFiles) {
        $lastFile = $null

        foreach ($file in $jnativeHookFiles) {
            if (!$lastFile) {
                $lastFile = $file
            }
            elseif ($file.LastWriteTime -gt $lastFile.LastWriteTime) {
                $lastFile = $file
            }
        }

        $fileLastModified = $lastFile.LastWriteTime.ToString($dateFormat)
        $jnativeHookColor = if ($lastFile.LastWriteTime -ge $bootTime) { [ConsoleColor]::Red } else { [Console]::ForegroundColor }
        
        Write-Host "  JnativeHookDLL:  " -NoNewline
        Write-Host "$($jnativeHookFiles.Count) file(s) found (Last modified: $fileLastModified)" -ForegroundColor $jnativeHookColor
    }
    else {
        Write-Host "  JnativeHookDLL:  Files not found" -ForegroundColor Green
    }
}
else {
    Write-Host "  $env:TEMP path not found..." -ForegroundColor Red
}

Write-Host "`nPREFETCH INTEGRITY" -ForegroundColor $titleColor

$prefetchPath = "$env:SystemRoot\Prefetch"

if (Test-Path $prefetchPath) {
    $prefetchFiles = Get-ChildItem -LiteralPath $prefetchPath -Filter "*.pf" -Force
    $suspiciousPFs = 0
    $hashes = @{}

    if ($prefetchFiles) {
        foreach ($prefetchFile in $prefetchFiles) {
            $pfAttributes = $prefetchFile.Attributes
            $pfIsHidden = $pfAttributes -band [IO.FileAttributes]::Hidden
            $hash = (Get-FileHash -LiteralPath $prefetchFile.FullName -Algorithm SHA256).Hash

            if (!$hashes[$hash]) {
                $hashes[$hash] = [Collections.Generic.List[string]]::new()
                $hashes[$hash].Add($prefetchFile.Name)
            }
            else {
                $hashes[$hash].Add($prefetchFile.Name)
                $suspiciousPFs++
            }

            if ($pfIsHidden -and $prefetchFile.IsReadOnly) {
                Write-Host "Read-Only & Hidden: $($prefetchFile.Name)" -ForegroundColor Red
            }
            elseif ($prefetchFile.IsReadOnly) {
                Write-Host "Read-Only: $($prefetchFile.Name)" -ForegroundColor Red
            }
            elseif ($pfIsHidden) {
                Write-Host "Hidden: $($prefetchFile.Name)" -ForegroundColor Red
            }
            else {
                continue
            }

            $suspiciousPFs++
        }

        $duplicatedHashes = $hashes.GetEnumerator() | Where-Object { $_.Value.count -ge 2 }
        
        foreach ($duplicatedHash in $duplicatedHashes) {
            $files = $duplicatedHash.Value -join ", "
            Write-Host "Duplicated Hash: $files" -ForegroundColor Red
        }

        if (!$suspiciousPFs) {
            Write-Host "Prefetch folder is OK" -ForegroundColor Green
        }
    }
    else {
        Write-Host "Prefetch folder is Clean (0 .pf files found)..." -ForegroundColor Red
    }
}
else {
    Write-Host "$prefetchPath not found..." -ForegroundColor Red
}

Write-Host "`nREGISTRY" -ForegroundColor $titleColor

$registryItems = @(
    @{
        Name = "PowerShell Logging"
        Registry = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\PowerShell\ScriptBlockLogging"
        Path = "SOFTWARE\Policies\Microsoft\Windows\PowerShell\ScriptBlockLogging"
        Key = "EnableScriptBlockLogging"
    }
    @{
        Name = "Activities Cache"
        Registry = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\System"
        Path = "SOFTWARE\Policies\Microsoft\Windows\System"
        Key = "EnableActivityFeed"
    }
    @{
        Name = "Prefetch Enable"
        Registry = "HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management\PrefetchParameters"
        Path = "SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management\PrefetchParameters"
        Key = "EnablePrefetcher"
    }
)

foreach ($registryItem in $registryItems) {
    Write-Host "L $($registryItem.Name)" -ForegroundColor $subtitleColor

    try {
        $itemProperty = Get-ItemProperty -LiteralPath $registryItem.Registry -name $registryItem.Key -ErrorAction Stop
    }
    catch {
        Write-Host "  Status: Key not found" -ForegroundColor Yellow
        Write-Host "  Modified Time: Unknown" -ForegroundColor Yellow

        continue
    }

    $lastModified = [Registry]::GetLastWriteTime($registryItem.Path)
    $lastModifiedSTR = $lastModified.ToString($dateFormat)

    $disabled = $itemProperty.$($registryItem.Key) -eq 0

    Write-Host "  Status: " -NoNewline

    if ($disabled) {
        Write-Host "Disabled" -ForegroundColor Red
    }
    else {
        Write-Host "Enabled" -ForegroundColor Green
    }

    Write-Host "  Modified Time: " -NoNewline

    if ($lastModified -ge $bootTime.AddMinutes(1)) {
        Write-Host $lastModifiedSTR -ForegroundColor Red
    }
    else {
        Write-Host "Not modified in boot time" -ForegroundColor Green
    }
}
