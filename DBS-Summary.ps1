<#
  DBS-Summary.ps1
  Reads Medtronic Percept session report JSON files and writes a plain text
  settings summary next to each one, with the patient's name at the end
  (8_am.json becomes 8_am_Last_First.txt).

  Usages:
    .\DBS-Summary.ps1 C:\path\8_am.json
    .\DBS-Summary.ps1 C:\path\file1.json C:\path\file2.json
    .\DBS-Summary.ps1 C:\path\folder_with_jsons
    .\DBS-Summary.ps1            (opens a file picker on Windows)

  Works in Powershell 7, so it should run on your potato Windows workstation without downloading anything else (read this, IT).
#>

param([Parameter(ValueFromRemainingArguments = $true)][string[]]$Paths)

$ErrorActionPreference = 'Stop'

# Le Petite Fontions

# Safe property getter: returns $null instead of throwing when a key is missing
function P($obj, [string]$name) {
    if ($null -eq $obj) { return $null }
    $p = $obj.PSObject.Properties[$name]
    if ($p) { return $p.Value }
    return $null
}

# Strip the "SomethingDef." prefix from enum style values
function Short([string]$s) {
    if ([string]::IsNullOrEmpty($s)) { return '' }
    $i = $s.LastIndexOf('.')
    if ($i -ge 0) { return $s.Substring($i + 1) }
    return $s
}

function Fmt($n) {
    if ($null -eq $n) { return '' }
    return ([double]$n).ToString('0.0#', [Globalization.CultureInfo]::InvariantCulture)
}

# Device timestamps are UTC; shift to programmer local time using the stored offset
function ToLocal($value, [string]$offset) {
    if ($null -eq $value -or "$value" -eq '') { return $null }
    if ($value -is [datetime]) { $utc = $value.ToUniversalTime() }
    else { $utc = [DateTimeOffset]::Parse("$value", [Globalization.CultureInfo]::InvariantCulture).UtcDateTime }
    $span = [TimeSpan]::Zero
    if ($offset -match '^([+-])(\d{2}):(\d{2})$') {
        $span = New-Object TimeSpan ([int]$Matches[2]), ([int]$Matches[3]), 0
        if ($Matches[1] -eq '-') { $span = $span.Negate() }
    }
    return $utc.Add($span)
}

# Contact label. Right lead (ports 8-15) is renumbered 8, 9a/b/c, 10a/b/c, 11 etc
function ContactName([string]$electrode, [bool]$rightPort) {
    if ($electrode -match 'Case$') { return 'C' }
    $raw = $electrode.Substring($electrode.LastIndexOf('_') + 1)   # e.g. 1a, 3, 0
    if ($raw -match '^(\d+)([abc]?)$') {
        $level = [int]$Matches[1]
        if ($rightPort) { $level += 8 }
        return "$level$($Matches[2])"
    }
    return $raw
}

# "1a (0.2 mA) 1b (0.8 mA) 3+ C+"
function ContactString($states, [bool]$rightPort) {
    $cath = @(); $anod = @()
    foreach ($e in @($states)) {
        $name  = ContactName (P $e 'Electrode') $rightPort
        $state = Short (P $e 'ElectrodeStateResult')
        if ($state -eq 'Negative') {
            $ma = P $e 'ElectrodeAmplitudeInMilliAmps'
            if ($null -ne $ma) { $cath += "$name ($(Fmt $ma) mA)" } else { $cath += "$name-" }
        }
        elseif ($state -eq 'Positive') { $anod += "$name+" }
    }
    return (($cath + $anod) -join ' ')
}

# One line per program; now handles standard programs and BrainSense sensing channels
function ProgramLines($group, [hashtable]$rightLookup) {
    $lines = @()
    $ps = P $group 'ProgramSettings'
    if ($null -eq $ps) { return @('    (no settings stored)') }
    $groupRate = P $ps 'RateInHertz'

    foreach ($hemi in @('LeftHemisphere', 'RightHemisphere')) {
        $h = P $ps $hemi
        if ($null -eq $h) { continue }
        $side = $hemi -replace 'Hemisphere', ''
        $progs = @(P $h 'Programs')
        $multi = $progs.Count -gt 1
        $i = 0
        foreach ($pr in $progs) {
            $i++
            $rate = P $pr 'RateInHertz'; if ($null -eq $rate) { $rate = $groupRate }
            $label = if ($multi) { "$side P$($i):" } else { "${side}:" }
            $parts = @(ContactString (P $pr 'ElectrodeState') $rightLookup[$side])
            $amp = P $pr 'AmplitudeInMilliAmps'
            if ($null -ne $amp) { $parts += "$(Fmt $amp) mA" }
            $parts += "$(P $pr 'PulseWidthInMicroSecond') us"
            if ($null -ne $rate) { $parts += "$rate Hz" }
            $ul = P $pr 'UpperLimitInMilliAmps'
            if ($null -ne $ul) { $parts += "limit $(Fmt (P $pr 'LowerLimitInMilliAmps'))-$(Fmt $ul) mA" }
            $lines += "    $label " + ($parts -join ' | ')
        }
    }

    foreach ($sc in @(P $ps 'SensingChannel')) {
        if ($null -eq $sc) { continue }
        $side = Short (P $sc 'HemisphereLocation')
        $rate = P $sc 'RateInHertz'; if ($null -eq $rate) { $rate = $groupRate }
        $parts = @(ContactString (P $sc 'ElectrodeState') $rightLookup[$side])
        $parts += "$(P $sc 'PulseWidthInMicroSecond') us"
        if ($null -ne $rate) { $parts += "$rate Hz" }
        $adbs = Short (P $sc 'AdaptiveTherapyStatus')
        $ul = P $sc 'UpperLimitInMilliAmps'
        if ($null -ne $ul) { $parts += "limit $(Fmt (P $sc 'LowerLimitInMilliAmps'))-$(Fmt $ul) mA" }
        $lines += "    ${side}: " + ($parts -join ' | ')

        $setup = P $sc 'SensingSetup'
        $freq = P $setup 'FrequencyInHertz'
        $words = @{ ZERO = 0; ONE = 1; TWO = 2; THREE = 3 }
        $shift = if ($rightLookup[$side]) { 8 } else { 0 }
        $pair = ((Short (P $sc 'Channel')) -split '_AND_' | ForEach-Object { $words[$_] + $shift }) -join '-'
        $lines += "      Sensing: $(Short (P $sc 'BrainSensingStatus')) | pair $pair | $freq Hz"
        if ($adbs -and $adbs -ne 'NOT_CONFIGURED') {
            $lines += "      aDBS: $adbs | $(Short (P $sc 'Mode')) | LFP thresholds $(P $sc 'LowerLfpThreshold') / $(P $sc 'UpperLfpThreshold')"
        }
    }

    $gs = P $group 'GroupSettings'
    $cyc = P $gs 'Cycling'
    if ((P $cyc 'Enabled') -eq $true) {
        $on = [double](P $cyc 'OnDurationInMilliSeconds') / 1000
        $off = [double](P $cyc 'OffDurationInMilliSeconds') / 1000
        $lines += "    Cycling: on $on s / off $off s"
    }
    return $lines
}

# Patient name as stored at the end of the visit, cleaned up so Windows accepts it in a file name
function PatientTag($d) {
    $pt = P (P $d 'PatientInformation') 'Final'
    $parts = foreach ($key in 'PatientLastName', 'PatientFirstName') {
        $clean = "$(P $pt $key)" -replace '[\\/:*?"<>|\x00-\x1f]', '' -replace '\s+', '_'
        $clean = $clean.Trim('_', '.')
        if ($clean) { $clean }
    }
    return (@($parts) -join '_')
}

# The MEAT (main converter)

function Convert-DbsJson([string]$jsonPath) {
    $d = Get-Content -LiteralPath $jsonPath -Raw -Encoding UTF8 | ConvertFrom-Json
    $off = P $d 'ProgrammerUtcOffset'
    $out = New-Object System.Collections.Generic.List[string]

    $start = ToLocal (P $d 'SessionDate') $off
    $end   = ToLocal (P $d 'SessionEndDate') $off
    $dev   = P (P $d 'DeviceInformation') 'Final'

    $out.Add('DBS SETTINGS')
    if ($start) {
        $t = $start.ToString('yyyy-MM-dd HH:mm')
        if ($end) { $t += ' to ' + $end.ToString('HH:mm') }
        $out.Add("Session: $t (UTC$off)")
    }
    $out.Add("Device: $(P $dev 'Neurostimulator') ($(P $dev 'NeurostimulatorModel'))")
    $bat = P (P $d 'BatteryInformation') 'BatteryPercentage'
    if ($null -ne $bat) { $out.Add("Battery: $bat%") }

    # Leads, and which side sits on ports 8-15
    $rightLookup = @{ Left = $false; Right = $false }
    foreach ($lead in @(P (P $d 'LeadConfiguration') 'Final')) {
        $side = Short (P $lead 'Hemisphere')
        $port = Short (P $lead 'ElectrodeNumber')
        $rightLookup[$side] = ($port -eq 'EIGHT_FIFTEEN')
        $ports = if ($rightLookup[$side]) { '8-15' } else { '0-7' }
        $out.Add("Lead: $side $(Short (P $lead 'LeadLocation')) ($((Short (P $lead 'Model')) -replace 'LEAD_', ''), contacts $ports)")
    }

    $stim = P $d 'Stimulation'
    $out.Add("Stimulation: $(Short (P $stim 'InitialStimStatus')) at start, $(Short (P $stim 'FinalStimStatus')) at end")

    $groups = P $d 'Groups'
    $init = @(P $groups 'Initial')
    $fin  = @(P $groups 'Final')
    $actI = ($init | Where-Object { (P $_ 'ActiveGroup') -eq $true } | ForEach-Object { Short (P $_ 'GroupId') }) -replace 'GROUP_', ''
    $actF = ($fin  | Where-Object { (P $_ 'ActiveGroup') -eq $true } | ForEach-Object { Short (P $_ 'GroupId') }) -replace 'GROUP_', ''
    $out.Add("Active group: $actI at start, $actF at end")

    # Usage since previous session
    $out.Add('')
    $hist = @(P $d 'GroupHistory')
    $prev = if ($hist.Count -gt 1) { ToLocal (P $hist[1] 'SessionDate') $off } else { $null }
    $hdr = 'PRE-VISIT USAGE'
    if ($prev) { $hdr += " (since $($prev.ToString('yyyy-MM-dd')))" }
    $out.Add($hdr)
    $usage = @{}
    foreach ($u in @(P $d 'GroupUsagePercentage')) {
        $gid = Short (P $u 'GroupId')
        if ($gid) { $usage[$gid] = P $u 'UsagePercentage' }
    }
    foreach ($g in 'A', 'B', 'C', 'D') {
        $v = $usage["GROUP_$g"]
        $out.Add("  Group ${g}: " + $(if ($null -ne $v) { "$v%" } else { 'not recorded' }))
    }

    # Group by group
    foreach ($g in 'A', 'B', 'C', 'D') {
        $gi = $init | Where-Object { (Short (P $_ 'GroupId')) -eq "GROUP_$g" } | Select-Object -First 1
        $gf = $fin  | Where-Object { (Short (P $_ 'GroupId')) -eq "GROUP_$g" } | Select-Object -First 1
        if (-not $gi -and -not $gf) { continue }
        $out.Add('')
        $out.Add("GROUP $g")
        $out.Add('  Pre-visit:' + $(if ($gi -and (P $gi 'GroupName')) { " ($(P $gi 'GroupName'))" } else { '' }))
        if ($gi) { foreach ($l in (ProgramLines $gi $rightLookup)) { $out.Add($l) } } else { $out.Add('    not present') }
        $out.Add('  After visit:' + $(if ($gf -and (P $gf 'GroupName')) { " ($(P $gf 'GroupName'))" } else { '' }))
        if ($gf) { foreach ($l in (ProgramLines $gf $rightLookup)) { $out.Add($l) } } else { $out.Add('    not present') }
    }

    # Impedance status
    $imp = @(P $d 'Impedance') | Where-Object { P $_ 'ImpedanceStatus' } | Select-Object -First 1
    $out.Add('')
    $out.Add('Impedance: ' + $(if ($imp) { Short (P $imp 'ImpedanceStatus') } else { 'not recorded' }))

    # Original name + patient name, so two sessions from the same patient don't overwrite each other
    $base = [IO.Path]::GetFileNameWithoutExtension($jsonPath)
    $tag  = PatientTag $d
    if ($tag) { $base += "_$tag" }
    else { Write-Host "No patient name in $base.json, keeping the original name. I forget names too, usually mid-handshake." -ForegroundColor Yellow }
    $txt = Join-Path ([IO.Path]::GetDirectoryName($jsonPath)) "$base.txt"
    [IO.File]::WriteAllLines($txt, $out)
    return $txt
}

# Welcome Baner (the important part)

$gator = @'
          .-._   _ _ _ _ _ _ _ _
 .-''-.__.-'00  '-' ' ' ' ' ' ' ' '-.
'.___ '    .   .--_'-' '-' '-' _'-' '._
 V: V 'vv-'   '_   '.       .'  _..' '.'.
   '=.____.=_.--'   :_.__.__:_   '.   : :
           (((____.-'        '-.  /   : :
                             (((-'\ .' /
                           _____..'  .'
                          '-._____.-'
'@

Write-Host ''
Write-Host 'Welcome to ~~~ Enrique''s Magical DBS Settings Program ~~~' -ForegroundColor Green
Write-Host 'If you have any suggestions or donations please email me at martineznuneza@ufl.edu'
Write-Host ''
Write-Host $gator -ForegroundColor DarkGreen
Write-Host ''

# ---------- collect input files ----------

$files = @()
if (-not $Paths -or $Paths.Count -eq 0) {
    try {
        Add-Type -AssemblyName System.Windows.Forms
        $dlg = New-Object System.Windows.Forms.OpenFileDialog
        $dlg.Filter = 'JSON files (*.json)|*.json'
        $dlg.Multiselect = $true
        if ($dlg.ShowDialog() -eq 'OK') { $files = $dlg.FileNames }
    } catch {
        Write-Host 'Give one or more JSON files or a folder as arguments.'
        exit 1
    }
} else {
    foreach ($p in $Paths) {
        if (Test-Path -LiteralPath $p -PathType Container) {
            $files += (Get-ChildItem -LiteralPath $p -Filter *.json | ForEach-Object FullName)
        } elseif (Test-Path -LiteralPath $p) {
            $files += (Resolve-Path -LiteralPath $p).Path
        } else {
            Write-Warning "Not found: $p"
        }
    }
}

foreach ($f in $files) {
    try {
        $txt = Convert-DbsJson $f
        Write-Host "Wrote $txt"
    } catch {
        Write-Warning "Failed on ${f}: $($_.Exception.Message)"
    }
}