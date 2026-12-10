# Paso externo falso para las pruebas de punta a punta del modo paso externo del driver
# (-StepCommand "pwsh -NoProfile -File <este script>").
#
# Guion: $env:FAKE_STEP_SCENARIO es un JSON con la lista de respuestas, o la ruta de un
# archivo con ese JSON. Cada respuesta es un objeto (se imprime compacto en una linea) o
# un texto (se imprime tal cual, para probar salidas que no son JSON).
# $env:FAKE_STEP_COUNTER es la ruta del archivo con el indice de la proxima respuesta
# (0 si no existe). Cada llamada imprime la respuesta del indice actual e incrementa el
# contador; cuando se acaban, repite la ultima. Si la respuesta es un objeto con sleepSeconds > 0,
# duerme esos segundos antes de imprimirla (el campo no se imprime).

$ErrorActionPreference = 'Stop'

$raw = $env:FAKE_STEP_SCENARIO
if (-not $raw) {
    [Console]::Error.WriteLine('fake-step: falta FAKE_STEP_SCENARIO')
    exit 98
}
$counterPath = $env:FAKE_STEP_COUNTER
if (-not $counterPath) {
    [Console]::Error.WriteLine('fake-step: falta FAKE_STEP_COUNTER')
    exit 98
}

if (Test-Path -LiteralPath $raw -PathType Leaf) { $raw = Get-Content -LiteralPath $raw -Raw -Encoding utf8 }
$responses = @($raw | ConvertFrom-Json -NoEnumerate | ForEach-Object { $_ })
if ($responses.Count -eq 0) {
    [Console]::Error.WriteLine('fake-step: el guion no tiene respuestas')
    exit 97
}

$index = 0
if (Test-Path -LiteralPath $counterPath) { $index = [int](Get-Content -LiteralPath $counterPath -Raw).Trim() }
Set-Content -LiteralPath $counterPath -Value ([string]($index + 1)) -Encoding ascii -NoNewline

$response = $responses[[Math]::Min($index, $responses.Count - 1)]
if ($response -isnot [string] -and $response.PSObject.Properties['sleepSeconds']) {
    $sleepSeconds = [int]$response.sleepSeconds
    $response.PSObject.Properties.Remove('sleepSeconds')
    if ($sleepSeconds -gt 0) { Start-Sleep -Seconds $sleepSeconds }
}
$line = if ($response -is [string]) { $response } else { $response | ConvertTo-Json -Compress -Depth 8 }
[Console]::Out.WriteLine($line)
exit 0
