# Startet den automatischen Test, manche Teile mit Host und Client.
# Jedes Fenster braucht gut 1 GB Arbeitsspeicher. Darum laufen hoechstens vier gleichzeitig.
# Nur einen Teil testen: run_test.ps1 -Parts flight
param([string]$Out = "$env:TEMP\toon_shooter_test", [string[]]$Parts = @())
$godot = "$env:LOCALAPPDATA\Microsoft\WinGet\Packages\GodotEngine.GodotEngine_Microsoft.Winget.Source_8wekyb3d8bbwe\Godot_v4.8-stable_win64_console.exe"
$project = Split-Path $PSScriptRoot
New-Item -ItemType Directory -Force $Out | Out-Null
& $godot --headless --path $project --import | Out-Null
$shots = $Out.Replace('\', '/')
$groups = @(
	@('ground-host', 'ground-client', 'flight-host', 'sniper-host'),
	@('heli-host', 'heli-client', 'human-host', 'bots-host'),
	@('weapons-host', 'weapons-client', 'grenades-host'),
	@('village-host', 'village-client')
)
foreach ($group in $groups) {
	$names = @($group | Where-Object { $Parts.Count -eq 0 -or $Parts -contains ($_ -split '-')[0] })
	if ($names.Count -eq 0) { continue }
	$runs = foreach ($name in $names) {
		$part, $role = $name -split '-'
		Start-Process $godot -PassThru -NoNewWindow `
			-RedirectStandardOutput "$Out\$name.log" -RedirectStandardError "$Out\$name.err" `
			-ArgumentList "--path `"$project`" res://tests/autotest.tscn -- --part=$part --role=$role `"--shots=$shots`""
	}
	# Ein Schreibfehler im Test wuerde sonst alle Fenster ewig offen lassen.
	Start-Sleep 4
	$broken = $names | Where-Object { Select-String -Path "$Out\$_.err" -Pattern 'Failed to load script' -Quiet }
	if (-not $broken) { $runs | Wait-Process -Timeout 56 -ErrorAction SilentlyContinue }
	foreach ($run in $runs) {
		if (-not $run.HasExited) { taskkill /PID $run.Id /T /F | Out-Null }   # Nur die eigenen Testfenster.
	}
	foreach ($name in $names) {
		Get-Content "$Out\$name.log", "$Out\$name.err" | Select-Object -First 90
	}
	if ($broken) { break }
}
