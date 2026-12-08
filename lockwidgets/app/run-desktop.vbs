' Starts the live desktop widgets with no console window (Startup folder shortcut and install.bat run this).
Set fso = CreateObject("Scripting.FileSystemObject")
app = fso.GetParentFolderName(WScript.ScriptFullName)
CreateObject("WScript.Shell").Run "powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File """ & app & "\desktop.ps1""", 0, False
