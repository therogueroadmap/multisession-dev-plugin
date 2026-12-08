# DriverProfile: perfil de permisos "plan" para las sesiones que lanza el driver (Ola 3).
#
# El perfil vive en scripts\profiles\plan.settings.json y se pasa a claude con --settings.
# Los hooks de plugins y el settings.json del usuario o del proyecto se suman al perfil;
# el perfil no intenta anularlos. Resolve-DriverProfile solo calcula la ruta (no toca el
# disco) y Test-DriverProfile valida el archivo antes de lanzar nada.

function New-ProfileResult {
    param([bool]$Ok, [string]$Reason = $null)

    [pscustomobject]@{ ok = $Ok; reason = $Reason }
}

# Ruta absoluta del perfil. Con -ProfilePath (perfil externo) devuelve esa ruta completa; sin el,
# la del perfil plan dentro del runner. No comprueba que exista.
function Resolve-DriverProfile {
    param(
        [Parameter(Mandatory = $true)][string]$ScriptRoot,
        [string]$ProfilePath = ''
    )

    if (-not [string]::IsNullOrWhiteSpace($ProfilePath)) {
        return [System.IO.Path]::GetFullPath($ProfilePath)
    }
    return [System.IO.Path]::GetFullPath((Join-Path $ScriptRoot 'profiles\plan.settings.json'))
}

# Elementos de una lista de cadenas del perfil; $null si la propiedad falta, es null o algun
# elemento no es cadena (una lista vacia devuelve un arreglo vacio, no $null).
# Una lista de un solo elemento puede llegar de ConvertFrom-Json como escalar: @() la normaliza.
function Get-ProfileList {
    param($Object, [string]$Name)

    $p = $null
    if ($null -ne $Object) { $p = $Object.PSObject.Properties[$Name] }
    if ($null -eq $p -or $null -eq $p.Value) { return $null }

    $items = @($p.Value)
    foreach ($item in $items) {
        if ($item -isnot [string]) { return $null }
    }
    # La coma evita que una lista vacia desaparezca al salir de la funcion.
    return , $items
}

function Test-DriverProfile {
    param(
        [AllowNull()][AllowEmptyString()][string]$Path
    )

    if ([string]::IsNullOrWhiteSpace($Path) -or -not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        return New-ProfileResult -Ok $false -Reason 'no existe el perfil'
    }

    try {
        $text = [System.IO.File]::ReadAllText($Path)
    }
    catch {
        return New-ProfileResult -Ok $false -Reason 'no existe el perfil'
    }

    if ($text -match '(?i)bypassPermissions|dangerously') {
        return New-ProfileResult -Ok $false -Reason 'el perfil contiene bypassPermissions o dangerously'
    }

    try {
        $json = $text | ConvertFrom-Json -ErrorAction Stop
    }
    catch {
        return New-ProfileResult -Ok $false -Reason 'JSON inválido'
    }

    $permissions = $null
    if ($null -ne $json) {
        $pp = $json.PSObject.Properties['permissions']
        if ($null -ne $pp) { $permissions = $pp.Value }
    }

    $allow = Get-ProfileList -Object $permissions -Name 'allow'
    $deny = Get-ProfileList -Object $permissions -Name 'deny'
    if ($null -eq $allow -or $null -eq $deny) {
        return New-ProfileResult -Ok $false -Reason 'faltan permissions.allow o permissions.deny'
    }

    if (@($allow).Count -eq 0 -or @($deny).Count -eq 0) {
        return New-ProfileResult -Ok $false -Reason 'permissions.allow o permissions.deny vacía'
    }

    return New-ProfileResult -Ok $true
}

# Nombres de servidor MCP que permite el perfil: de cada entrada de permissions.allow que empieza
# por mcp__, el segmento hasta el siguiente __ (o el final). Sin duplicados. Perfil ilegible: nada
# (envuelve la llamada en @() para tener siempre un arreglo).
function Get-ProfileMcpAllowed {
    param([Parameter(Mandatory = $true)][string]$Path)

    $names = [System.Collections.Generic.List[string]]::new()
    try {
        $json = [System.IO.File]::ReadAllText($Path) | ConvertFrom-Json -ErrorAction Stop
    }
    catch {
        return
    }

    $permissions = $null
    if ($null -ne $json) {
        $pp = $json.PSObject.Properties['permissions']
        if ($null -ne $pp) { $permissions = $pp.Value }
    }
    $allow = Get-ProfileList -Object $permissions -Name 'allow'
    foreach ($entry in @($allow)) {
        if ($entry -isnot [string] -or -not $entry.StartsWith('mcp__', [System.StringComparison]::Ordinal)) { continue }
        $rest = $entry.Substring(5)
        $i = $rest.IndexOf('__', [System.StringComparison]::Ordinal)
        $name = if ($i -ge 0) { $rest.Substring(0, $i) } else { $rest }
        if ($name -and -not $names.Contains($name)) { $names.Add($name) }
    }
    return [string[]]$names.ToArray()
}

Export-ModuleMember -Function Resolve-DriverProfile, Test-DriverProfile, Get-ProfileMcpAllowed
