' Launch QianwenBoot.ps1 hidden; arguments passed through (e.g. -Watch / -Preview).
' The ps1 also hides any inherited console window at startup as a second guard.
Set fso = CreateObject("Scripting.FileSystemObject")
dir = fso.GetParentFolderName(WScript.ScriptFullName)
cmd = "powershell.exe -NoProfile -ExecutionPolicy Bypass -File """ & dir & "\QianwenBoot.ps1"""
For i = 0 To WScript.Arguments.Count - 1
    cmd = cmd & " " & WScript.Arguments(i)
Next
CreateObject("WScript.Shell").Run cmd, 0, False