param(
    [string]$Godot = 'godot'
)

$ErrorActionPreference = 'Stop'
$projectPath = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$logDirectory = Join-Path $projectPath '.tmp/tests'
New-Item -ItemType Directory -Force -Path $logDirectory | Out-Null
Push-Location $projectPath
try {
    function Invoke-Suite([string]$Scene, [string]$Marker, [string]$LogName) {
        # Check the exit code, the success marker and script errors: a GDScript runtime error does not stop a
        # suite (in the C# version it was an exception that failed it).
        $ErrorActionPreference = 'Continue'
        $logPath = Join-Path $logDirectory $LogName
        & $Godot --headless --path $projectPath --log-file $logPath $Scene --quit-after 1800 2>&1 | Out-Host
        $engineExit = $LASTEXITCODE
        $marked = Select-String -LiteralPath $logPath -SimpleMatch $Marker -Quiet
        $scriptErrors = Select-String -LiteralPath $logPath -Pattern 'SCRIPT ERROR|FAIL \(exception\)' -Quiet
        if ($engineExit -ne 0 -or -not $marked -or $scriptErrors) {
            throw "Suite failed: $Scene. See $logPath"
        }
    }

    Invoke-Suite 'tests/SoundCheck.tscn' 'SOUND ALL OK' 'sound.log'
    Invoke-Suite 'tests/RadioPanelCheck.tscn' 'RADIO PANEL ALL OK' 'radio-panel.log'
    Invoke-Suite 'tests/BalanceEquipmentCheck.tscn' 'BALANCE EQUIPMENT ALL OK' 'balance-equipment.log'
    Invoke-Suite 'tests/ChestPatrolCheck.tscn' 'CHEST PATROL ALL OK' 'chest-patrol.log'
    Invoke-Suite 'tests/GameplayRefineCheck.tscn' 'GAMEPLAY REFINE ALL OK' 'gameplay-refine.log'
    Invoke-Suite 'tests/EnemyCombatCheck.tscn' 'ENEMY COMBAT ALL OK' 'enemy-combat.log'
    Invoke-Suite 'tests/CombatReadabilityCheck.tscn' 'COMBAT READABILITY ALL OK' 'combat-readability.log'
    Invoke-Suite 'tools/EnemyDesignPreview.tscn' 'ENEMY DESIGN ASSETS OK' 'enemy-art.log'
    Invoke-Suite 'tests/GeometryCheck.tscn' 'GEOMETRY ALL OK' 'geometry.log'
    Invoke-Suite 'tests/LandmarkGroundCheck.tscn' 'LANDMARK GROUND ALL OK' 'landmark-ground.log'
    Invoke-Suite 'tests/HarvestCheck.tscn' 'HARVEST ALL OK' 'harvest.log'
    Invoke-Suite 'tests/HarvestAnimCheck.tscn' 'HARVEST ANIM ALL OK' 'harvest-anim.log'
    Invoke-Suite 'tests/SimCheck.tscn' 'ALL OK' 'simulation.log'
    & { $ErrorActionPreference = 'Continue'; $snapshotLog = Join-Path $logDirectory 'snapshot-size.log'; & $Godot --headless --path $projectPath --log-file $snapshotLog --script 'res://tests/snapshot-size-check.gd' --quit-after 1800 2>&1 | Out-Host; if ($LASTEXITCODE -ne 0 -or (Select-String -LiteralPath $snapshotLog -Pattern 'SCRIPT ERROR|FAIL \(exception\)' -Quiet) -or -not (Select-String -LiteralPath $snapshotLog -SimpleMatch 'Reliable node deltas:' -Quiet)) { throw "Snapshot size check failed. See $snapshotLog" } }
    & { $ErrorActionPreference = 'Continue'; $rulesLog = Join-Path $logDirectory 'sim-rules.log'; & $Godot --headless --path $projectPath --log-file $rulesLog --script 'res://tests/sim-rules-check.gd' --quit-after 1800 2>&1 | Out-Host; if ($LASTEXITCODE -ne 0 -or (Select-String -LiteralPath $rulesLog -Pattern 'SCRIPT ERROR|FAIL \(exception\)' -Quiet) -or -not (Select-String -LiteralPath $rulesLog -SimpleMatch 'sim-rules-check: 0 failures' -Quiet)) { throw "Simulation rules check failed. See $rulesLog" } }
    & { $ErrorActionPreference = 'Continue'; $inputLog = Join-Path $logDirectory 'client-input.log'; & $Godot --headless --path $projectPath --log-file $inputLog --script 'res://tests/client-input-check.gd' --quit-after 1800 2>&1 | Out-Host; if ($LASTEXITCODE -ne 0 -or (Select-String -LiteralPath $inputLog -Pattern 'SCRIPT ERROR|FAIL \(exception\)' -Quiet) -or -not (Select-String -LiteralPath $inputLog -SimpleMatch 'ok server accepts predicted wall positions within 1 px' -Quiet)) { throw "Client input check failed. See $inputLog" } }
    & { $ErrorActionPreference = 'Continue'; $enemyLog = Join-Path $logDirectory 'enemy-view.log'; & $Godot --headless --path $projectPath --log-file $enemyLog --script 'res://tests/enemy-view-check.gd' --quit-after 1800 2>&1 | Out-Host; if ($LASTEXITCODE -ne 0 -or (Select-String -LiteralPath $enemyLog -Pattern 'SCRIPT ERROR|FAIL \(exception\)' -Quiet) -or -not (Select-String -LiteralPath $enemyLog -SimpleMatch 'ENEMY VIEW ALL OK' -Quiet)) { throw "Enemy view check failed. See $enemyLog" } }
    Invoke-Suite 'tests/NightSpawnCheck.tscn' 'NIGHT SPAWN ALL OK' 'night-spawn.log'
    Invoke-Suite 'tests/TacticalCraftCheck.tscn' 'TACTICAL CRAFT ALL OK' 'tactical-craft.log'
    Invoke-Suite 'tests/SurvivalWorldCheck.tscn' 'SURVIVAL WORLD ALL OK' 'survival-world.log'
    Invoke-Suite 'tests/ExplorationChestCheck.tscn' 'EXPLORATION CHESTS ALL OK' 'exploration-chests.log'
    Invoke-Suite 'tests/ResourceLayoutCheck.tscn' 'RESOURCE LAYOUT ALL OK' 'resource-layout.log'

    # Multiplayer is removed for now; the network suite lives in git commit cf44b5f (tests/NetworkCheck.cs).
    Write-Output 'All checks passed.'
}
finally { Pop-Location }
