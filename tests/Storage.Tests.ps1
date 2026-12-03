# [AUTO] Archivos de datos: guardado seguro, copias y recuperación de archivos dañados (carpeta temporal).
foreach ($m in $ZenTestModules) { . $m }
$dir = Get-ZenDataDir

Describe '[AUTO] Guardado de datos' {
    It 'guarda y vuelve a leer lo mismo' { Save-ZenJson 'prueba.json' @{ a = 1; b = @('x', 'y') }; $r = Read-ZenJson 'prueba.json'; Assert-Equal 1 $r.a; Assert-Equal @('x', 'y') $r.b }
    It 'no existe → devuelve el valor por defecto' { $r = Read-ZenJson 'no-existe.json' @{ z = 9 }; Assert-Equal 9 $r.z }
    It 'los archivos críticos guardan la versión anterior (.bak)' {
        Save-ZenJson 'backup.json' @{ tweaks = @{ A = @{ applied = $true } } }
        Save-ZenJson 'backup.json' @{ tweaks = @{ B = @{ applied = $true } } }
        Assert-True (Test-Path "$dir\backup.json.bak") 'no hay .bak'
        $old = [IO.File]::ReadAllText("$dir\backup.json.bak") | ConvertFrom-Json
        Assert-True ($null -ne $old.tweaks.A) 'el .bak no es la versión anterior'
    }
    It 'los no críticos no generan .bak' { Save-ZenJson 'lab.json' @(1); Save-ZenJson 'lab.json' @(2); Assert-False (Test-Path "$dir\lab.json.bak") }
}

Describe '[AUTO] Recuperación de archivos dañados' {
    It 'backup.json dañado se recupera de la copia anterior' {
        Save-ZenJson 'backup.json' @{ tweaks = @{ Uno = @{ applied = $true } } }
        Save-ZenJson 'backup.json' @{ tweaks = @{ Dos = @{ applied = $true } } }
        [IO.File]::WriteAllText("$dir\backup.json", '{"tweaks": {"Dos": ')   # corte de luz a mitad de escritura
        $b = Read-ZenJson 'backup.json' @{}
        Assert-True ($b.tweaks.ContainsKey('Uno')) 'no recuperó la versión anterior'
        Assert-True (@(Get-ChildItem $dir -Filter 'backup.json.danado-*').Count -ge 1) 'no guardó aparte el dañado'
    }
    It 'sin copia: devuelve vacío pero conserva el dañado aparte' {
        Remove-Item "$dir\gameflags.json*" -Force -ErrorAction SilentlyContinue
        [IO.File]::WriteAllText("$dir\gameflags.json", 'esto no es json')
        $g = Read-ZenJson 'gameflags.json' @{}
        Assert-Equal 0 $g.Count
        Assert-True (@(Get-ChildItem $dir -Filter 'gameflags.json.danado-*').Count -ge 1)
        Assert-False (Test-Path "$dir\gameflags.json") 'el dañado sigue en su sitio y se sobrescribiría'
    }
    It 'un archivo crítico vacío se trata como dañado' {
        Save-ZenJson 'settings.json' @{ Theme = 'dark' }; Save-ZenJson 'settings.json' @{ Theme = 'light' }
        [IO.File]::WriteAllText("$dir\settings.json", '')
        $s = Read-ZenJson 'settings.json' @{}
        Assert-Equal 'dark' $s.Theme
    }
    It 'un archivo no crítico dañado devuelve el valor por defecto' { [IO.File]::WriteAllText("$dir\games.json", '{roto'); $g = Read-ZenJson 'games.json' @('defecto'); Assert-Equal 'defecto' $g }
    It 'un archivo crítico bloqueado detiene la operación (no se sobrescribe)' {
        Save-ZenJson 'backup.json' @{ tweaks = @{} }
        $fs = [IO.File]::Open("$dir\backup.json", 'Open', 'ReadWrite', 'None')
        try { Assert-Throws { Read-ZenJson 'backup.json' @{} } } finally { $fs.Close() }
    }
}
