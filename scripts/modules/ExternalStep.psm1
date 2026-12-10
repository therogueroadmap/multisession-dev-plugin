# ExternalStep: logica pura del modo "paso externo" del driver.
#
# Un paso externo es un comando que decide que sesion lanzar a continuacion. Imprime
# un JSON en su ultima linea no vacia de stdout: { action, prompt, effort,
# fingerprint, progress, add_dirs, watch_paths, reason, summary, resume_command }
# o { error }. Este modulo ejecuta el comando con tope de tiempo, valida su salida y
# decide como sigue el driver comparando el paso antes y despues de una sesion.
# Todo fallo se devuelve como Action 'failed' (nunca lanza).

Import-Module (Join-Path $PSScriptRoot 'ProcessLauncher.psm1')
Import-Module (Join-Path $PSScriptRoot 'DriverInterrupt.psm1')

function New-FailedStep {
    param([string]$Reason, [string]$Raw = '')
    [pscustomobject]@{
        Ok = $false; Action = 'failed'; Prompt = ''; Effort = ''; Fingerprint = ''
        Progress = $null; AddDirs = [string[]]@(); WatchPaths = [string[]]@()
        Reason = $Reason; Summary = ''; ResumeCommand = ''; Raw = $Raw
        Title = ''; Branch = ''; CostUsd = $null; GitBases = @{}
    }
}

function Get-JsonString {
    param($Object, [string]$Name)
    $p = $Object.PSObject.Properties[$Name]
    if ($null -eq $p -or $null -eq $p.Value) { return '' }
    return [string]$p.Value
}

function Get-JsonStringArray {
    param($Object, [string]$Name)
    $p = $Object.PSObject.Properties[$Name]
    if ($null -eq $p -or $null -eq $p.Value) { return [string[]]@() }
    return [string[]]@(@($p.Value) | ForEach-Object { [string]$_ })
}

# Costo acumulado: solo numeros JSON (int o double); cualquier otro tipo da $null.
function Get-JsonDouble {
    param($Object, [string]$Name)
    $p = $Object.PSObject.Properties[$Name]
    if ($null -eq $p -or $null -eq $p.Value) { return $null }
    $v = $p.Value
    if ($v -is [bool] -or $v -isnot [ValueType] -or $v -is [char] -or $v -is [datetime]) { return $null }
    if ($v -is [int] -or $v -is [long] -or $v -is [double] -or $v -is [decimal] -or $v -is [single]) { return [double]$v }
    return $null
}

# Mapa ruta -> base: solo valores string no vacios; si no es objeto, queda vacio.
function Get-JsonStringMap {
    param($Object, [string]$Name)
    $map = @{}
    $p = $Object.PSObject.Properties[$Name]
    if ($null -eq $p -or $p.Value -isnot [pscustomobject]) { return $map }
    foreach ($e in $p.Value.PSObject.Properties) {
        if ($e.Value -is [string] -and $e.Value.Trim()) { $map[[string]$e.Name] = [string]$e.Value }
    }
    return $map
}

function Invoke-ExternalStep {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Command,
        [Parameter(Mandatory = $true)][string]$WorkingDirectory,
        [int]$TimeoutSeconds = 60
    )

    $outPath = [System.IO.Path]::GetTempFileName()
    $errPath = [System.IO.Path]::GetTempFileName()
    try {
        $launch = $null
        try {
            $launch = Start-HeadlessProcess -FilePath 'pwsh' -ArgumentList @('-NoProfile', '-Command', $Command) `
                -StdoutPath $outPath -StderrPath $errPath -WorkingDirectory $WorkingDirectory `
                -Environment @{ PYTHONIOENCODING = 'utf-8'; PYTHONUTF8 = '1' }
        }
        catch {
            return (New-FailedStep -Reason "no se pudo lanzar el paso: $($_.Exception.Message)")
        }

        $proc = $launch.Process
        $exited = $proc.WaitForExit($TimeoutSeconds * 1000)
        if (-not $exited) {
            [void](Stop-ProcessTree -ProcessId $proc.Id)
            [void]$proc.WaitForExit(5000)
            [void](& $launch.Cleanup)
            return (New-FailedStep -Reason "el paso no respondió en $TimeoutSeconds s")
        }
        $exitCode = $proc.ExitCode
        [void](& $launch.Cleanup)

        $stdout = [string](Get-Content -LiteralPath $outPath -Raw -ErrorAction SilentlyContinue)
        $stderr = [string](Get-Content -LiteralPath $errPath -Raw -ErrorAction SilentlyContinue)
        $lines = @($stdout -split "\r?\n" | Where-Object { $_.Trim() })
        $last = if ($lines.Count -gt 0) { $lines[-1].Trim() } else { '' }

        $obj = $null
        if ($last) { try { $obj = $last | ConvertFrom-Json -ErrorAction Stop } catch { $obj = $null } }

        $errMsg = if ($obj -is [pscustomobject]) { Get-JsonString $obj 'error' } else { '' }
        if ($errMsg) { return (New-FailedStep -Reason $errMsg -Raw $last) }
        if ($exitCode -ne 0) {
            $detail = if ($last) { $last } elseif ($stderr.Trim()) { $stderr.Trim() } else { 'sin salida' }
            return (New-FailedStep -Reason "el paso terminó con código $exitCode`: $detail" -Raw $last)
        }
        if ($obj -isnot [pscustomobject]) {
            $detail = if ($last) { $last } else { 'salida vacía' }
            return (New-FailedStep -Reason "la salida del paso no es JSON: $detail" -Raw $last)
        }

        $action = Get-JsonString $obj 'action'
        if ($action -notin @('launch', 'done', 'await', 'failed')) {
            return (New-FailedStep -Reason "acción desconocida del paso: '$action'" -Raw $last)
        }
        $prompt = Get-JsonString $obj 'prompt'
        if ($action -eq 'launch' -and -not $prompt) {
            return (New-FailedStep -Reason "el paso 'launch' no trae prompt" -Raw $last)
        }

        $progress = $null
        $pp = $obj.PSObject.Properties['progress']
        if ($pp) { $progress = $pp.Value }

        [pscustomobject]@{
            Ok            = ($action -ne 'failed')
            Action        = $action
            Prompt        = $prompt
            Effort        = Get-JsonString $obj 'effort'
            Fingerprint   = Get-JsonString $obj 'fingerprint'
            Progress      = $progress
            AddDirs       = [string[]](Get-JsonStringArray $obj 'add_dirs')
            WatchPaths    = [string[]](Get-JsonStringArray $obj 'watch_paths')
            Reason        = Get-JsonString $obj 'reason'
            Summary       = Get-JsonString $obj 'summary'
            ResumeCommand = Get-JsonString $obj 'resume_command'
            Raw           = $last
            Title         = Get-JsonString $obj 'title'
            Branch        = Get-JsonString $obj 'branch'
            CostUsd       = Get-JsonDouble $obj 'cost_usd'
            GitBases      = Get-JsonStringMap $obj 'git_bases'
        }
    }
    catch {
        return (New-FailedStep -Reason "error ejecutando el paso: $($_.Exception.Message)")
    }
    finally {
        Remove-Item -LiteralPath $outPath, $errPath -Force -ErrorAction SilentlyContinue
    }
}

function Resolve-ExternalStepOutcome {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Before,
        [Parameter(Mandatory = $true)]$After,
        [Parameter(Mandatory = $true)][int]$NoProgressStreak,
        [Parameter(Mandatory = $true)][int]$NoProgressRetries
    )

    function New-Outcome {
        param([bool]$ShouldContinue, [string]$GlobalStatus = '', [string]$Reason = '', [string]$Cause = '',
              [bool]$CountsAsNoProgress = $false, [bool]$IsRetry = $false, [string]$ResumeCommand = '', [string]$Summary = '')
        [pscustomobject]@{
            ShouldContinue = $ShouldContinue; GlobalStatus = $GlobalStatus; Reason = $Reason; Cause = $Cause
            CountsAsNoProgress = $CountsAsNoProgress; IsRetry = $IsRetry; ResumeCommand = $ResumeCommand; Summary = $Summary
        }
    }

    switch ($After.Action) {
        'done' {
            return (New-Outcome -ShouldContinue $false -GlobalStatus 'DONE' -Reason $After.Reason -Cause 'completado' -Summary $After.Summary)
        }
        'await' {
            return (New-Outcome -ShouldContinue $false -GlobalStatus 'AWAITING_HUMAN' -Reason $After.Reason -Cause 'espera_humana' `
                    -ResumeCommand $After.ResumeCommand -Summary $After.Summary)
        }
        'launch' {
            if ($Before.Action -eq 'launch' -and $After.Fingerprint -eq $Before.Fingerprint) {
                if (($NoProgressStreak + 1) -le $NoProgressRetries) {
                    return (New-Outcome -ShouldContinue $true -Reason 'la sesión no avanzó el paso; se reintenta' `
                            -CountsAsNoProgress $true -IsRetry $true)
                }
                return (New-Outcome -ShouldContinue $false -GlobalStatus 'FAILED' `
                        -Reason "la sesión no avanzó el paso tras $NoProgressRetries reintento(s)" -Cause 'sin_avance' -CountsAsNoProgress $true)
            }
            return (New-Outcome -ShouldContinue $true)
        }
        default {
            return (New-Outcome -ShouldContinue $false -GlobalStatus 'FAILED' -Reason "el paso falló: $($After.Reason)" -Cause 'paso_fallido' `
                    -ResumeCommand $After.ResumeCommand)
        }
    }
}

function Get-WatchPathsSignature {
    [CmdletBinding()]
    param([string[]]$Paths)

    $parts = foreach ($p in @($Paths | Sort-Object)) {
        $ticks = 0
        if (Test-Path -LiteralPath $p) { $ticks = (Get-Item -LiteralPath $p -Force).LastWriteTimeUtc.Ticks }
        "$p=$ticks"
    }
    return ($parts -join '|')
}

# Decide si toca refrescar el avance del dashboard: true cuando pasaron al menos IntervalSeconds desde
# LastRefreshAt. MinValue (nunca refrescado) cuenta como vencido. Pura; ante cualquier error devuelve true.
function Test-StepProgressRefreshDue {
    [CmdletBinding()]
    [OutputType([bool])]
    param([datetime]$Now, [datetime]$LastRefreshAt, [int]$IntervalSeconds)

    try {
        if ($LastRefreshAt -eq [datetime]::MinValue) { return $true }
        return [bool](($Now - $LastRefreshAt).TotalSeconds -ge $IntervalSeconds)
    }
    catch { return $true }
}

Export-ModuleMember -Function Invoke-ExternalStep, Resolve-ExternalStepOutcome, Get-WatchPathsSignature, Test-StepProgressRefreshDue
