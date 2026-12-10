# Tests del modulo ExternalStep (Pester 3.4.0).
$root = Split-Path -Parent $PSScriptRoot
Import-Module (Join-Path $root 'scripts\modules\ProcessLauncher.psm1') -Force
Import-Module (Join-Path $root 'scripts\modules\DriverInterrupt.psm1') -Force
Import-Module (Join-Path $root 'scripts\modules\ExternalStep.psm1') -Force

# Crea un paso falso (script .ps1 en $TestDrive) y devuelve el -Command que lo invoca.
# La ruta va entre comillas simples (con las comillas internas duplicadas) por si tiene espacios.
function New-FakeStep {
    param([string]$Body, [string]$Name = 'step')
    $dir = Join-Path $TestDrive 'fake dir'
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
    $path = Join-Path $dir ("$Name-" + [guid]::NewGuid().ToString('N') + '.ps1')
    Set-Content -LiteralPath $path -Value $Body -Encoding UTF8
    return "& '" + $path.Replace("'", "''") + "'"
}

function New-Step {
    param([string]$Action = 'launch', [string]$Fingerprint = 'f1', [string]$Reason = '', [string]$Summary = '', [string]$ResumeCommand = '')
    [pscustomobject]@{ Ok = ($Action -ne 'failed'); Action = $Action; Prompt = 'p'; Effort = 'medium'; Fingerprint = $Fingerprint
        Progress = $null; AddDirs = [string[]]@(); WatchPaths = [string[]]@(); Reason = $Reason; Summary = $Summary; ResumeCommand = $ResumeCommand; Raw = '' }
}

Describe 'Invoke-ExternalStep' {
    It 'launch valido devuelve sus campos' {
        $json = '{"action":"launch","prompt":"/fad-next-ticket --ticket K --resume","effort":"medium","fingerprint":"f1","progress":{"label":"K · spec","done":1,"total":7},"add_dirs":["C:\\a b\\api"],"watch_paths":["C:\\a b\\.fad\\runs\\K\\state.json"]}'
        $cmd = New-FakeStep -Body "Write-Output '$json'"
        $s = Invoke-ExternalStep -Command $cmd -WorkingDirectory $TestDrive
        $s.Ok | Should Be $true
        $s.Action | Should Be 'launch'
        $s.Prompt | Should Be '/fad-next-ticket --ticket K --resume'
        $s.Effort | Should Be 'medium'
        $s.Fingerprint | Should Be 'f1'
        $s.Progress.total | Should Be 7
        $s.AddDirs[0] | Should Be 'C:\a b\api'
        $s.WatchPaths.Count | Should Be 1
    }
    It 'toma la ultima linea no vacia como JSON' {
        $cmd = New-FakeStep -Body "Write-Output 'warning: x'; Write-Output '{`"action`":`"done`",`"reason`":`"completed`",`"summary`":`"PR 1`"}'; Write-Output ''"
        $s = Invoke-ExternalStep -Command $cmd -WorkingDirectory $TestDrive
        $s.Action | Should Be 'done'
        $s.Summary | Should Be 'PR 1'
    }
    It 'accion desconocida es failed' {
        $cmd = New-FakeStep -Body "Write-Output '{`"action`":`"jump`"}'"
        $s = Invoke-ExternalStep -Command $cmd -WorkingDirectory $TestDrive
        $s.Ok | Should Be $false
        $s.Action | Should Be 'failed'
        $s.Reason | Should Match 'jump'
    }
    It 'salida no JSON es failed' {
        $cmd = New-FakeStep -Body "Write-Output 'Traceback (most recent call last)'"
        $s = Invoke-ExternalStep -Command $cmd -WorkingDirectory $TestDrive
        $s.Action | Should Be 'failed'
        $s.Reason | Should Match 'Traceback'
    }
    It 'JSON con error es failed' {
        $cmd = New-FakeStep -Body "Write-Output '{`"error`":`"run K-1 is not the current run`"}'"
        $s = Invoke-ExternalStep -Command $cmd -WorkingDirectory $TestDrive
        $s.Action | Should Be 'failed'
        $s.Reason | Should Be 'run K-1 is not the current run'
    }
    It 'codigo de salida distinto de 0 es failed' {
        $cmd = New-FakeStep -Body "Write-Output '{`"error`":`"x`"}'; exit 2"
        $s = Invoke-ExternalStep -Command $cmd -WorkingDirectory $TestDrive
        $s.Ok | Should Be $false
        $s.Action | Should Be 'failed'
    }
    It 'launch sin prompt es failed' {
        $cmd = New-FakeStep -Body "Write-Output '{`"action`":`"launch`",`"fingerprint`":`"f`"}'"
        $s = Invoke-ExternalStep -Command $cmd -WorkingDirectory $TestDrive
        $s.Action | Should Be 'failed'
        $s.Reason | Should Match 'prompt'
    }
    It 'un paso que no termina se mata y es failed' {
        $cmd = New-FakeStep -Body 'Start-Sleep 30'
        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        $s = Invoke-ExternalStep -Command $cmd -WorkingDirectory $TestDrive -TimeoutSeconds 2
        $sw.Stop()
        $s.Action | Should Be 'failed'
        $s.Reason | Should Be 'el paso no respondió en 2 s'
        ($sw.Elapsed.TotalSeconds -lt 15) | Should Be $true
    }
    It 'await trae resume_command' {
        $cmd = New-FakeStep -Body "Write-Output '{`"action`":`"await`",`"reason`":`"cp3`",`"resume_command`":`"/fad-next-ticket --ticket K --resume`"}'"
        $s = Invoke-ExternalStep -Command $cmd -WorkingDirectory $TestDrive
        $s.Action | Should Be 'await'
        $s.ResumeCommand | Should Be '/fad-next-ticket --ticket K --resume'
    }
}

Describe 'Invoke-ExternalStep: title, branch, cost_usd y git_bases' {
    It 'lee los campos nuevos' {
        $json = '{"action":"launch","prompt":"p","title":"FAD K completo","branch":"fix/K","cost_usd":3.5,"git_bases":{"C:\\r":"releaseCandidate","C:\\v":"","C:\\n":5}}'
        $cmd = New-FakeStep -Body "Write-Output '$json'"
        $s = Invoke-ExternalStep -Command $cmd -WorkingDirectory $TestDrive
        $s.Title | Should Be 'FAD K completo'
        $s.Branch | Should Be 'fix/K'
        $s.CostUsd | Should Be 3.5
        $s.CostUsd.GetType().Name | Should Be 'Double'
        $s.GitBases['C:\r'] | Should Be 'releaseCandidate'
        $s.GitBases.Count | Should Be 1
    }
    It 'cost_usd entero se convierte a double' {
        $cmd = New-FakeStep -Body "Write-Output '{`"action`":`"launch`",`"prompt`":`"p`",`"cost_usd`":2}'"
        $s = Invoke-ExternalStep -Command $cmd -WorkingDirectory $TestDrive
        $s.CostUsd.GetType().Name | Should Be 'Double'
        $s.CostUsd | Should Be 2
    }
    It 'sin los campos nuevos quedan vacios' {
        $cmd = New-FakeStep -Body "Write-Output '{`"action`":`"launch`",`"prompt`":`"p`"}'"
        $s = Invoke-ExternalStep -Command $cmd -WorkingDirectory $TestDrive
        $s.Title | Should Be ''
        $s.Branch | Should Be ''
        ($null -eq $s.CostUsd) | Should Be $true
        $s.GitBases.Count | Should Be 0
    }
    It 'cost_usd no numerico y git_bases no objeto dan null y vacio' {
        $cmd = New-FakeStep -Body "Write-Output '{`"action`":`"launch`",`"prompt`":`"p`",`"cost_usd`":`"x`",`"git_bases`":[1]}'"
        $s = Invoke-ExternalStep -Command $cmd -WorkingDirectory $TestDrive
        ($null -eq $s.CostUsd) | Should Be $true
        $s.GitBases.Count | Should Be 0
    }
    It 'cost_usd booleano da null' {
        $cmd = New-FakeStep -Body "Write-Output '{`"action`":`"launch`",`"prompt`":`"p`",`"cost_usd`":true}'"
        $s = Invoke-ExternalStep -Command $cmd -WorkingDirectory $TestDrive
        ($null -eq $s.CostUsd) | Should Be $true
    }
}

Describe 'Invoke-ExternalStep: codificacion UTF-8' {
    It 'los caracteres no ASCII de la salida llegan intactos' {
        $mid = [string][char]0x00B7; $ene = [string][char]0x00F1
        $json = '{"action":"done","reason":"Dise' + $ene + 'o ' + $mid + ' listo","summary":"a' + $ene + 'o"}'
        $body = '[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false); Write-Output ' + "'" + $json + "'"
        $cmd = New-FakeStep -Body $body
        $s = Invoke-ExternalStep -Command $cmd -WorkingDirectory $TestDrive
        $s.Action | Should Be 'done'
        $s.Reason | Should Be ('Dise' + $ene + 'o ' + $mid + ' listo')
        $s.Summary | Should Be ('a' + $ene + 'o')
    }
    It 'fija PYTHONIOENCODING y PYTHONUTF8 en el entorno del paso' {
        $cmd = New-FakeStep -Body 'Write-Output ("{`"action`":`"done`",`"reason`":`"" + $env:PYTHONIOENCODING + "/" + $env:PYTHONUTF8 + "`"}")'
        $s = Invoke-ExternalStep -Command $cmd -WorkingDirectory $TestDrive
        $s.Reason | Should Be 'utf-8/1'
    }
}

Describe 'Resolve-ExternalStepOutcome' {
    It 'launch con fingerprint nuevo sigue' {
        $o = Resolve-ExternalStepOutcome -Before (New-Step -Fingerprint 'f1') -After (New-Step -Fingerprint 'f2') -NoProgressStreak 0 -NoProgressRetries 1
        $o.ShouldContinue | Should Be $true
        $o.CountsAsNoProgress | Should Be $false
        $o.IsRetry | Should Be $false
    }
    It 'launch con el mismo fingerprint reintenta mientras quede margen' {
        $o = Resolve-ExternalStepOutcome -Before (New-Step -Fingerprint 'f1') -After (New-Step -Fingerprint 'f1') -NoProgressStreak 0 -NoProgressRetries 1
        $o.ShouldContinue | Should Be $true
        $o.IsRetry | Should Be $true
        $o.CountsAsNoProgress | Should Be $true
    }
    It 'launch con el mismo fingerprint sin margen es FAILED sin_avance' {
        $o = Resolve-ExternalStepOutcome -Before (New-Step -Fingerprint 'f1') -After (New-Step -Fingerprint 'f1') -NoProgressStreak 1 -NoProgressRetries 1
        $o.ShouldContinue | Should Be $false
        $o.GlobalStatus | Should Be 'FAILED'
        $o.Cause | Should Be 'sin_avance'
    }
    It 'done cierra DONE con summary' {
        $o = Resolve-ExternalStepOutcome -Before (New-Step -Fingerprint 'f1') -After (New-Step -Action 'done' -Summary 'PR 1') -NoProgressStreak 0 -NoProgressRetries 1
        $o.ShouldContinue | Should Be $false
        $o.GlobalStatus | Should Be 'DONE'
        $o.Summary | Should Be 'PR 1'
    }
    It 'await cierra AWAITING_HUMAN con resume_command' {
        $o = Resolve-ExternalStepOutcome -Before (New-Step -Fingerprint 'f1') -After (New-Step -Action 'await' -Reason 'cp3' -ResumeCommand '/fad-next-ticket --ticket K --resume') -NoProgressStreak 0 -NoProgressRetries 1
        $o.GlobalStatus | Should Be 'AWAITING_HUMAN'
        $o.Cause | Should Be 'espera_humana'
        $o.ResumeCommand | Should Be '/fad-next-ticket --ticket K --resume'
    }
    It 'failed conserva el resume_command del paso' {
        $o = Resolve-ExternalStepOutcome -Before (New-Step -Fingerprint 'f1') -After (New-Step -Action 'failed' -Reason 'boom' -ResumeCommand '/fad-next-ticket --ticket K --resume') -NoProgressStreak 0 -NoProgressRetries 1
        $o.GlobalStatus | Should Be 'FAILED'
        $o.ResumeCommand | Should Be '/fad-next-ticket --ticket K --resume'
    }
    It 'failed cierra FAILED con el motivo del paso' {
        $o = Resolve-ExternalStepOutcome -Before (New-Step -Fingerprint 'f1') -After (New-Step -Action 'failed' -Reason 'boom') -NoProgressStreak 0 -NoProgressRetries 1
        $o.GlobalStatus | Should Be 'FAILED'
        $o.Cause | Should Be 'paso_fallido'
        $o.Reason | Should Match 'boom'
    }
    It 'Before igual a After con done no cuenta sin avance' {
        $s = New-Step -Action 'done' -Summary 'ok'
        $o = Resolve-ExternalStepOutcome -Before $s -After $s -NoProgressStreak 5 -NoProgressRetries 1
        $o.GlobalStatus | Should Be 'DONE'
        $o.CountsAsNoProgress | Should Be $false
    }
}

Describe 'Get-WatchPathsSignature' {
    It 'cambia con el mtime y tolera rutas que no existen' {
        $f = Join-Path $TestDrive 'w.txt'
        Set-Content -LiteralPath $f -Value 'a'
        $paths = @($f, (Join-Path $TestDrive 'nope.txt'))
        $a = Get-WatchPathsSignature -Paths $paths
        $b = Get-WatchPathsSignature -Paths $paths
        $a | Should Be $b
        (Get-Item -LiteralPath $f).LastWriteTimeUtc = (Get-Date).AddMinutes(5).ToUniversalTime()
        $c = Get-WatchPathsSignature -Paths $paths
        ($c -ne $a) | Should Be $true
    }
}

Describe 'Test-StepProgressRefreshDue' {
    $now = [datetime]'2026-01-01T12:00:00'
    It 'a 59 s no esta vencido' {
        (Test-StepProgressRefreshDue -Now $now -LastRefreshAt $now.AddSeconds(-59) -IntervalSeconds 60) | Should Be $false
    }
    It 'a 60 s esta vencido' {
        (Test-StepProgressRefreshDue -Now $now -LastRefreshAt $now.AddSeconds(-60) -IntervalSeconds 60) | Should Be $true
    }
    It 'a 61 s esta vencido' {
        (Test-StepProgressRefreshDue -Now $now -LastRefreshAt $now.AddSeconds(-61) -IntervalSeconds 60) | Should Be $true
    }
    It 'MinValue cuenta como vencido' {
        (Test-StepProgressRefreshDue -Now $now -LastRefreshAt ([datetime]::MinValue) -IntervalSeconds 60) | Should Be $true
    }
    It 'IntervalSeconds 0 esta vencido' {
        (Test-StepProgressRefreshDue -Now $now -LastRefreshAt $now -IntervalSeconds 0) | Should Be $true
    }
}
