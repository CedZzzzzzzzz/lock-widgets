' Opens the settings window with no console window (the desktop shortcut and settings.bat use this).
' Windows Terminal ignores PowerShell's -WindowStyle Hidden, so the window must be hidden from the start.
Set fso = CreateObject("Scripting.FileSystemObject")
dir = fso.GetParentFolderName(WScript.ScriptFullName)
CreateObject("WScript.Shell").Run "powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File """ & dir & "\settings-ui.ps1""", 0, False
