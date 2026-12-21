# Startet den automatischen Test: drei Teile gleichzeitig, je mit Host und Client.
param([string]$Out = "$env:TEMP\toon_shooter_test")
$godot = "$env:LOCALAPPDATA\Microsoft\WinGet\Packages\GodotEngine.GodotEngine_Microsoft.Winget.Source_8wekyb3d8bbwe\Godot_v4.8-stable_win64_console.exe"
$project = Split-Path $PSScriptRoot
New-Item -ItemType Directory -Force $Out | Out-Null
& $godot --headless --path $project --import | Out-Null
$shots = $Out.Replace('\', '/')
$runs = foreach ($name in 'ground-host', 'heli-host', 'weapons-host', 'human-host', 'sniper-host', 'ground-client', 'heli-client', 'weapons-client') {
	$part, $role = $name -split '-'
	Start-Process $godot -PassThru -NoNewWindow `
		-RedirectStandardOutput "$Out\$name.log" -RedirectStandardError "$Out\$name.err" `
		-ArgumentList "--path `"$project`" res://tests/autotest.tscn -- --part=$part --role=$role `"--shots=$shots`""
}
$runs | Wait-Process -Timeout 60 -ErrorAction SilentlyContinue
Get-ChildItem $Out -Include '*-host.*', '*-client.*' -Recurse | ForEach-Object { Get-Content $_.FullName | Select-Object -First 60 }
