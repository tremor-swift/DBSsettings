# DBS Settings Summary

Turns a Medtronic Percept session report (`.json`) into a short plain text summary of the DBS settings, before and after the visit, **that you can paste into your note**.

No coding needed. If you can drag a file, you are qualified.

> **Check every summary against the programmer or the official session report before it goes in the chart.**

## What you get

This example uses a made up patient:

```
DBS SETTINGS
Session: 2030-01-15 09:00 to 09:40 (UTC-05:00)
Device: Percept PC (B35200)
Battery: 82%
Lead: Left STN (B33005, contacts 0-7)
Lead: Right STN (B33005, contacts 8-15)
Stimulation: ON at start, ON at end
Active group: A at start, A at end

PRE-VISIT USAGE (since 2029-10-02)
  Group A: 100%
  Group B: not recorded
  Group C: not recorded
  Group D: not recorded

GROUP A
  Pre-visit:
    Left: 1a (1.0 mA) 1b (1.0 mA) C+ | 2.0 mA | 60 us | 130 Hz | limit 0.0-3.5 mA
    Right: 10 (1.8 mA) C+ | 1.8 mA | 60 us | 130 Hz | limit 0.0-3.0 mA
  After visit:
    Left: 1a (1.2 mA) 1b (1.2 mA) C+ | 2.4 mA | 60 us | 130 Hz | limit 0.0-3.5 mA
    Right: 10 (1.8 mA) C+ | 1.8 mA | 60 us | 130 Hz | limit 0.0-3.0 mA

GROUP B
  Pre-visit:
    not present
  After visit:
    Left: 1a (0.5 mA) 1b (0.5 mA) C+ | 60 us | 125 Hz | limit 1.5-3.0 mA
      Sensing: ENABLED | pair 0-2 | 19.53 Hz
      aDBS: RUNNING | DUAL_THRESHOLD_DIRECT | LFP thresholds 600 / 900

Impedance: GOOD
```

## Setup (once)

You need a Windows computer. This will run on the dictation room potato computers.

1. On this page, click **Code**, then **Download ZIP**.
2. Right-click the ZIP and choose **Extract All**. It will not work from inside the ZIP.
3. Keep `DBS-Summary CLICK HERE.bat` and `DBS-Summary.ps1` in the same folder. The first one starts the second one.

## How to use it

1. Export the session report from the programmer as a `.json` file and copy it to an approved work computer.
2. Do one of these:
   - **Drag and drop:** drop one or more `.json` files, or a whole folder, onto `DBS-Summary CLICK HERE.bat`.
   - **Double-click:** open `DBS-Summary CLICK HERE.bat` and pick your files.
3. Find the summary next to the original file, with the patient's name added: `9_am.json` becomes `9_am_Doe_Jane.txt`.

Windows may show a security warning because the file came from the internet. Click "Run" to enter the  c o o l  people club. 

Running the same file again replaces the earlier summary, including any edits you made to it.

### Watch out: amplitude in sensing groups

Groups with a BrainSense sensing channel **do not show a total amplitude**, and the contact currents may not add up to what the patient is receiving. In Group B above they add up to 1.0 mA, but the limits are 1.5 to 3.0 mA. Take the amplitude for these groups from the programmer.

## Known limitations

- **Two leads in the same hemisphere:** contact numbers can be wrong, because the script assumes one lead per side. Do not rely on it for these patients.
- **Impedance** is only the overall status, not the value for each contact.
- **Not included:** LFP recordings, patient events, and the aDBS suspend amplitude.
- Medtronic may change the report format in a software update. Check your first few summaries closely after one.

## Patient privacy

- **The summary's file name contains the patient's name**, and its text includes the visit date. Handle it as PHI.
- The `.json` contains much more, including the name, date of birth, and device serial number.
- Keep both on approved, encrypted storage. Do not email them outside your institution.
- **Never upload a patient's `.json` or summary to GitHub**, including when reporting a problem. Removing the name is not enough to de-identify it.

## Troubleshooting

- **The window flashes and nothing happens:** extract the ZIP and check that both files are in the same folder.
- **"Failed on ..." warning:** the file may be incomplete or not a Percept session report. Export it again.
- **Error mentioning `maxJsonLength`:** the report is too large for the PowerShell version built into Windows. Ask IT for PowerShell 7, then run `pwsh -File DBS-Summary.ps1 "C:\path\file.json"`.
- **No name in the file name:** the report had no patient name, so the original name was kept.

## For IT

- One readable PowerShell script plus a short `.bat` launcher. Nothing is installed and no admin rights are needed.
- It makes no network connections. It reads the selected `.json` files and writes one `.txt` next to each.
- The launcher runs Windows PowerShell with `-ExecutionPolicy Bypass`, for that run only. It does not change the computer's policy, and a policy set by Group Policy still applies.
