# =============================================================================
#  MancoLab - Herramientas de red: ping/jitter, DNS, reinicio de pila TCP/IP
# =============================================================================

$script:ZenDnsProviders = [ordered]@{
    cloudflare = @{ Name = 'Cloudflare'; Servers = @('1.1.1.1', '1.0.0.1', '2606:4700:4700::1111', '2606:4700:4700::1001') }
    google     = @{ Name = 'Google'; Servers = @('8.8.8.8', '8.8.4.4', '2001:4860:4860::8888', '2001:4860:4860::8844') }
    quad9      = @{ Name = 'Quad9'; Servers = @('9.9.9.9', '149.112.112.112', '2620:fe::fe', '2620:fe::9') }
    opendns    = @{ Name = 'OpenDNS'; Servers = @('208.67.222.222', '208.67.220.220') }
    adguard    = @{ Name = 'AdGuard'; Servers = @('94.140.14.14', '94.140.15.15') }
}

function Invoke-ZenPing([string]$Target, [int]$Count = 25) {
    $ping = New-Object System.Net.NetworkInformation.Ping
    $samples = New-Object System.Collections.ArrayList
    $ZenSync.PingLive = @()
    for ($i = 0; $i -lt $Count; $i++) {
        $v = -1
        try {
            $r = $ping.Send($Target, 1500)
            if ($r.Status -eq [System.Net.NetworkInformation.IPStatus]::Success) { $v = [int]$r.RoundtripTime }
        } catch { }
        [void]$samples.Add($v)
        $ZenSync.PingLive = @($samples)
        Start-Sleep -Milliseconds 180
    }
    $ping.Dispose()
    $ok = @($samples | Where-Object { $_ -ge 0 })
    $res = @{ Target = $Target; Samples = @($samples); Sent = $Count; Received = $ok.Count; Loss = [math]::Round((1 - $ok.Count / $Count) * 100, 1) }
    if ($ok.Count -gt 0) {
        $res.Avg = [math]::Round(($ok | Measure-Object -Average).Average, 1)
        $res.Min = ($ok | Measure-Object -Minimum).Minimum
        $res.Max = ($ok | Measure-Object -Maximum).Maximum
        $diffs = @(); for ($j = 1; $j -lt $ok.Count; $j++) { $diffs += [math]::Abs($ok[$j] - $ok[$j - 1]) }
        $res.Jitter = if ($diffs.Count) { [math]::Round(($diffs | Measure-Object -Average).Average, 1) } else { 0 }
    }
    Write-ZenLog ("Ping a {0}: {1} ms de media, jitter {2} ms, pérdida {3}%" -f $Target, $res.Avg, $res.Jitter, $res.Loss) 'info'
    return $res
}

function Get-ZenActiveAdapters { @(Get-ZenNetAdapters -UpOnly) }

function Get-ZenDnsCurrent {
    $out = @()
    foreach ($a in Get-ZenActiveAdapters) {
        $s = @(Get-DnsClientServerAddress -InterfaceIndex $a.ifIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue | ForEach-Object { $_.ServerAddresses })
        $out += @{ Adapter = $a.Name; Servers = $s }
    }
    return $out
}

# Copia del DNS actual de cada adaptador activo: si era fijo (puesto a mano) o automático (DHCP)
function Get-ZenDnsBackup {
    $out = @()
    foreach ($a in Get-ZenActiveAdapters) {
        try {
            $na = Get-NetAdapter -InterfaceIndex $a.ifIndex -ErrorAction Stop
            $guid = [string]$na.InterfaceGuid
            $v4 = [string](Read-ZenReg "HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces\$guid" 'NameServer').Value
            $v6 = [string](Read-ZenReg "HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip6\Parameters\Interfaces\$guid" 'NameServer').Value
            $servers = @(($v4 + ',' + $v6) -split '[,\s]+' | Where-Object { $_ })
            $out += @{ Name = $a.Name; Guid = $guid; Static = ($servers.Count -gt 0); Servers = $servers }
        } catch { }
    }
    return $out
}

function Restore-ZenDns($Backup) {
    $labels = @()
    try {
        foreach ($b in @($Backup)) {
            if (-not $b) { continue }
            $na = Get-NetAdapter -ErrorAction Stop | Where-Object { [string]$_.InterfaceGuid -eq [string]$b.Guid } | Select-Object -First 1
            if (-not $na) { continue }
            if ($b.Static -and @($b.Servers).Count) { Set-DnsClientServerAddress -InterfaceIndex $na.ifIndex -ServerAddresses @($b.Servers) -ErrorAction Stop; $labels += "$($b.Name): $(@($b.Servers)[0])" }
            else { Set-DnsClientServerAddress -InterfaceIndex $na.ifIndex -ResetServerAddresses -ErrorAction Stop; $labels += "$($b.Name): automático" }
        }
        Clear-DnsClientCache -ErrorAction SilentlyContinue
        Write-ZenLog "DNS restaurado ($($labels -join '; '))" 'ok'
        return @{ Ok = $true; Label = $(if ($labels.Count) { $labels -join '; ' } else { 'sin cambios' }) }
    } catch { return @{ Ok = $false; Error = $_.Exception.Message } }
}

function Set-ZenDns([string]$Provider) {
    $servers = $null
    if ($Provider -and $script:ZenDnsProviders.Contains($Provider)) { $servers = $script:ZenDnsProviders[$Provider].Servers }
    foreach ($a in Get-ZenActiveAdapters) {
        if ($servers) { Set-DnsClientServerAddress -InterfaceIndex $a.ifIndex -ServerAddresses $servers -ErrorAction Stop }
        else { Set-DnsClientServerAddress -InterfaceIndex $a.ifIndex -ResetServerAddresses -ErrorAction Stop }
    }
    Clear-DnsClientCache -ErrorAction SilentlyContinue
    $label = if ($servers) { $script:ZenDnsProviders[$Provider].Name } else { 'automático (DHCP)' }
    Write-ZenLog "DNS cambiado a $label" 'ok'
    return @{ Ok = $true; Label = $label }
}

function Test-ZenDnsSpeed {
    $domains = @('google.com', 'youtube.com', 'steampowered.com', 'epicgames.com', 'riotgames.com', 'discord.com', 'twitch.tv', 'ea.com')
    $targets = New-Object System.Collections.ArrayList
    foreach ($k in $script:ZenDnsProviders.Keys) { [void]$targets.Add(@{ Key = $k; Name = $script:ZenDnsProviders[$k].Name; Ip = $script:ZenDnsProviders[$k].Servers[0] }) }
    $cur = @(Get-ZenDnsCurrent | ForEach-Object { $_.Servers } | Where-Object { $_ }) | Select-Object -First 1
    if ($cur -and -not ($targets | Where-Object { $_.Ip -eq $cur })) { [void]$targets.Add(@{ Key = 'current'; Name = 'Tu DNS actual'; Ip = $cur }) }
    $results = @()
    foreach ($t in $targets) {
        $ZenSync.DnsStep = $t.Name
        $times = @()
        foreach ($d in $domains) {
            $sw = [Diagnostics.Stopwatch]::StartNew()
            try {
                Resolve-DnsName -Name $d -Server $t.Ip -DnsOnly -NoHostsFile -QuickTimeout -Type A -ErrorAction Stop | Out-Null
                $sw.Stop(); $times += $sw.Elapsed.TotalMilliseconds
            } catch { $sw.Stop(); $times += 1000 }
        }
        $sorted = @($times | Sort-Object)
        $median = $sorted[[int][math]::Floor($sorted.Count / 2)]
        $results += @{ Key = $t.Key; Name = $t.Name; Ip = $t.Ip; Ms = [math]::Round($median, 0) }
    }
    $ZenSync.DnsStep = $null
    return @($results | Sort-Object { $_.Ms })
}

function Invoke-ZenNetTool([string]$Tool) {
    switch ($Tool) {
        'flushdns' { Clear-DnsClientCache; & ipconfig.exe /flushdns | Out-Null; Write-ZenLog 'Caché DNS vaciada' 'ok'; return @{ Ok = $true; Msg = 'Caché DNS vaciada.'; Reboot = $false } }
        'renew' { & ipconfig.exe /release | Out-Null; & ipconfig.exe /renew | Out-Null; Write-ZenLog 'Dirección IP renovada' 'ok'; return @{ Ok = $true; Msg = 'Dirección IP renovada.'; Reboot = $false } }
        'winsock' { & netsh.exe winsock reset | Out-Null; Write-ZenLog 'Winsock restablecido (requiere reinicio)' 'ok'; return @{ Ok = ($LASTEXITCODE -eq 0); Msg = 'Winsock restablecido. Reinicia para completar.'; Reboot = $true } }
        'tcpip' { & netsh.exe int ip reset | Out-Null; Write-ZenLog 'Pila TCP/IP restablecida (requiere reinicio)' 'ok'; return @{ Ok = $true; Msg = 'TCP/IP restablecido. Reinicia para completar.'; Reboot = $true } }
    }
    return @{ Ok = $false; Msg = 'Herramienta desconocida' }
}

# ----------------------------------------------------------------------------- test de velocidad (Cloudflare)
function Invoke-ZenSpeedTest {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $res = @{ Down = 0.0; Up = 0.0; Ping = $null; Jitter = $null; Loss = $null; Server = 'Cloudflare' }
    # latencia
    $ZenSync.SpeedStep = 'Midiendo latencia…'; $ZenSync.SpeedValue = 0
    $p = Invoke-ZenPing '1.1.1.1' 10
    $res.Ping = $p.Avg; $res.Jitter = $p.Jitter; $res.Loss = $p.Loss
    # descarga: hasta 3 bloques de 25 MB o 12 segundos
    $ZenSync.SpeedStep = 'Midiendo descarga…'
    $total = 0L; $sw = [Diagnostics.Stopwatch]::StartNew()
    $buf = New-Object byte[] 65536
    try {
        for ($i = 0; $i -lt 3 -and $sw.Elapsed.TotalSeconds -lt 12; $i++) {
            $req = [Net.HttpWebRequest]::Create("https://speed.cloudflare.com/__down?bytes=25000000")
            $req.Timeout = 15000; $req.UserAgent = 'MancoLab'
            $resp = $req.GetResponse(); $st = $resp.GetResponseStream()
            while (($n = $st.Read($buf, 0, $buf.Length)) -gt 0) {
                $total += $n
                if ($sw.ElapsedMilliseconds -gt 200) { $ZenSync.SpeedValue = [math]::Round($total * 8 / $sw.Elapsed.TotalSeconds / 1e6, 1) }
                if ($sw.Elapsed.TotalSeconds -gt 14) { break }
            }
            $st.Close(); $resp.Close()
        }
        $res.Down = [math]::Round($total * 8 / $sw.Elapsed.TotalSeconds / 1e6, 1)
    } catch { $res.DownError = $_.Exception.Message }
    # subida: 3 envíos de 5 MB
    $ZenSync.SpeedStep = 'Midiendo subida…'; $ZenSync.SpeedValue = 0
    try {
        $data = New-Object byte[] 5000000
        (New-Object Random).NextBytes($data)
        $sent = 0L; $sw = [Diagnostics.Stopwatch]::StartNew()
        for ($i = 0; $i -lt 3 -and $sw.Elapsed.TotalSeconds -lt 12; $i++) {
            $req = [Net.HttpWebRequest]::Create('https://speed.cloudflare.com/__up')
            $req.Method = 'POST'; $req.ContentType = 'application/octet-stream'; $req.Timeout = 20000; $req.UserAgent = 'MancoLab'
            $req.ContentLength = $data.Length; $req.AllowWriteStreamBuffering = $false
            $rs = $req.GetRequestStream()
            for ($o = 0; $o -lt $data.Length; $o += 65536) {
                $len = [math]::Min(65536, $data.Length - $o)
                $rs.Write($data, $o, $len); $sent += $len
                if ($sw.ElapsedMilliseconds -gt 200) { $ZenSync.SpeedValue = [math]::Round($sent * 8 / $sw.Elapsed.TotalSeconds / 1e6, 1) }
            }
            $rs.Close(); $req.GetResponse().Close()
        }
        $res.Up = [math]::Round($sent * 8 / $sw.Elapsed.TotalSeconds / 1e6, 1)
    } catch { $res.UpError = $_.Exception.Message }
    $ZenSync.SpeedStep = $null
    Write-ZenLog ("Test de velocidad: ↓ {0} Mbps · ↑ {1} Mbps · ping {2} ms" -f $res.Down, $res.Up, $res.Ping) 'info'
    return $res
}

# ============================================================================= centro de red para juegos (2.7)
# Diagnostica la conexión en vez de tocar ajustes TCP: router vs internet, pérdida, jitter,
# bufferbloat (latencia con la línea cargada), Wi-Fi y adaptador. No cambia nada.

function Measure-ZenPingSeries([string]$Target, [int]$Count = 20, [int]$GapMs = 100) {
    $p = New-Object System.Net.NetworkInformation.Ping
    $ok = New-Object System.Collections.ArrayList
    for ($i = 0; $i -lt $Count; $i++) {
        try { $r = $p.Send($Target, 1000); if ($r.Status -eq 'Success') { [void]$ok.Add([double]$r.RoundtripTime) } } catch { }
        Start-Sleep -Milliseconds $GapMs
    }
    $p.Dispose()
    $res = @{ Target = $Target; Sent = $Count; Received = $ok.Count; Loss = [math]::Round((1 - $ok.Count / [double]$Count) * 100, 1); Avg = $null; Jitter = $null; Max = $null }
    if ($ok.Count) {
        $res.Avg = [math]::Round(($ok | Measure-Object -Average).Average, 1)
        $res.Max = ($ok | Measure-Object -Maximum).Maximum
        $d = @(); for ($j = 1; $j -lt $ok.Count; $j++) { $d += [math]::Abs($ok[$j] - $ok[$j - 1]) }
        $res.Jitter = $(if ($d.Count) { [math]::Round(($d | Measure-Object -Average).Average, 1) } else { 0 })
    }
    return $res
}

function Get-ZenGateway {
    try {
        $c = Get-NetIPConfiguration -ErrorAction Stop | Where-Object { $_.IPv4DefaultGateway -and $_.NetAdapter.Status -eq 'Up' } | Select-Object -First 1
        if ($c) { return @{ Ip = [string]$c.IPv4DefaultGateway.NextHop; Alias = [string]$c.InterfaceAlias; Index = [int]$c.InterfaceIndex } }
    } catch { }
    return $null
}

function Get-ZenBufferbloatGrade([double]$Added) {
    if ($Added -lt 5) { return 'A+' } elseif ($Added -lt 30) { return 'A' } elseif ($Added -lt 60) { return 'B' } elseif ($Added -lt 200) { return 'C' } elseif ($Added -lt 400) { return 'D' } else { return 'F' }
}

# Conclusiones a partir de las mediciones (separado para poder probarlo con datos de ejemplo)
function Get-ZenNetFindings($R) {
    $f = @()
    $wifi = (($R.Adapter -and $R.Adapter.Wifi) -or $R.Wifi)
    $ro = $R.Router; $in = $R.Internet
    $localBad = $false
    if ($ro -and $ro.Received) {
        $lim = $(if ($wifi) { 20 } else { 5 })
        if ($ro.Loss -ge 2 -or $ro.Avg -gt $lim -or $ro.Jitter -gt $(if ($wifi) { 10 } else { 3 })) {
            $localBad = $true
            $f += @{ Sev = 'warn'; Where = 'Red local'; Title = 'Tu red local añade latencia o pierde paquetes'; Text = "Hasta el router hay $($ro.Avg) ms de media, $($ro.Jitter) ms de variación y $($ro.Loss) % de pérdida; en una red local sana es casi 0. $(if ($wifi) { 'Es típico del Wi-Fi: interferencias, distancia o banda de 2,4 GHz.' } else { 'Revisa el cable de red o el puerto del router.' })"; Conf = 'alta' }
        }
    } else { $f += @{ Sev = 'info'; Where = 'Red local'; Title = 'No se pudo medir el router'; Text = 'Tu router no responde al ping (algunos lo bloquean). El resto de las pruebas sigue siendo válido.'; Conf = 'media' } }
    if ($in -and $in.Received -eq 0) { $f += @{ Sev = 'error'; Where = 'Internet'; Title = 'Sin respuesta de internet'; Text = 'No hubo respuesta de 1.1.1.1. Puede que no haya conexión o que tu red bloquee el ping.'; Conf = 'media' } }
    elseif ($in) {
        if ($in.Loss -ge 2 -and -not $localBad) { $f += @{ Sev = 'error'; Where = 'Proveedor'; Title = "Pérdida de paquetes en internet ($($in.Loss) %)"; Text = 'La red local está bien pero se pierden paquetes más allá del router: el problema está en tu proveedor o en la línea. Si se repite, llama a tu proveedor con este dato.'; Conf = 'media' } }
        if ($in.Jitter -gt 15 -and -not $localBad) { $f += @{ Sev = 'warn'; Where = 'Proveedor'; Title = "Ping inestable en internet ($($in.Jitter) ms de variación)"; Text = 'Con la red local estable, la variación viene de la línea o del proveedor. En juegos se nota como saltos de latencia.'; Conf = 'media' } }
    }
    if ($R.Bloat -in 'C', 'D', 'F') { $f += @{ Sev = $(if ($R.Bloat -eq 'C') { 'warn' } else { 'error' }); Where = 'Router / línea'; Title = "Bufferbloat: nota $($R.Bloat) (+$($R.BloatMs) ms con la línea ocupada)"; Text = 'Cuando alguien descarga, sube o ve vídeos en tu casa, tu ping sube mucho. Se arregla activando SQM / QoS / «Smart Queue» en el router (si lo tiene) o limitando la velocidad de las descargas.'; Conf = 'alta' } }
    if ($R.Wifi) {
        if ($R.Wifi.Signal -lt 50) { $f += @{ Sev = 'warn'; Where = 'Wi-Fi'; Title = "Señal Wi-Fi débil ($($R.Wifi.Signal) %)"; Text = 'Acerca el PC al router, quita obstáculos o usa un cable. Con señal débil el ping sube y se pierden paquetes.'; Conf = 'alta' } }
        if ($R.Wifi.Band -like '2,4*') { $f += @{ Sev = 'info'; Where = 'Wi-Fi'; Title = "Conectado en 2,4 GHz (canal $($R.Wifi.Channel))"; Text = 'La banda de 2,4 GHz tiene más interferencias. Si tu router tiene 5 GHz, conéctate a esa red para jugar.'; Conf = 'alta' } }
    } elseif ($wifi) { $f += @{ Sev = 'info'; Where = 'Wi-Fi'; Title = 'Conectado por Wi-Fi'; Text = 'Un cable Ethernet da menos ping y menos variación que cualquier Wi-Fi.'; Conf = 'alta' } }
    $ad = $R.Adapter
    if ($ad -and -not $ad.Wifi -and $ad.Bits -gt 0 -and $ad.Bits -lt 1e9 -and $ad.Desc -match 'Gigabit|GbE|2\.5G|I2[12]\d|8125|8111|8168|Killer') { $f += @{ Sev = 'info'; Where = 'Cable'; Title = "El enlace va a $($ad.Speed)"; Text = 'Tu tarjeta admite 1 Gbps o más. Un enlace a 100 Mbps suele indicar un cable dañado o de categoría antigua (CAT5).'; Conf = 'media' } }
    if ($R.Internet -and $R.Internet.Received -and -not $R.BloatValid) { $f += @{ Sev = 'info'; Where = 'Bufferbloat'; Title = 'No se pudo medir el bufferbloat'; Text = 'No se consiguió cargar la línea con la prueba de descarga/subida (servidor de prueba inaccesible o conexión muy limitada). El resto del diagnóstico es válido.'; Conf = 'alta' } }
    if (-not @($f | Where-Object { $_.Sev -in 'warn', 'error' })) {
        $f = @(@{ Sev = 'ok'; Where = 'Conexión'; Title = 'Tu conexión está bien para jugar'; Text = "Red local estable, sin pérdida$(if ($R.Bloat) { " y bufferbloat $($R.Bloat)" }). Si aun así notas lag en un juego concreto, el problema está en el servidor del juego o en la ruta hasta él (eso no se puede medir desde aquí)."; Conf = 'alta' }) + @($f)
    }
    return $f
}

function Invoke-ZenNetDiagnosis {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $r = @{ Date = (Get-Date).ToString('s'); Findings = @(); Wifi = $null; Adapter = $null }
    $ZenSync.NetStep = 'Buscando el router…'
    $gw = Get-ZenGateway
    $r.Gateway = $gw
    try {
        $a = $(if ($gw) { Get-NetAdapter -InterfaceIndex $gw.Index -ErrorAction Stop } else { Get-NetAdapter -ErrorAction Stop | Where-Object { $_.Status -eq 'Up' } | Select-Object -First 1 })
        if ($a) {
            $isWifi = ([string]$a.InterfaceDescription -match 'Wi-?Fi|Wireless|WLAN|802\.11') -or ([string]$a.NdisPhysicalMedium -match 'Native802_11|^9$')
            $dd = ''; try { $dd = ([datetime]$a.DriverDate).ToString('dd/MM/yyyy') } catch { }
            $r.Adapter = @{ Name = [string]$a.Name; Desc = [string]$a.InterfaceDescription; Speed = [string]$a.LinkSpeed; Bits = [double]$a.ReceiveLinkSpeed; Wifi = [bool]$isWifi; Driver = [string]$a.DriverVersionString; DriverDate = $dd }
        }
    } catch { }
    try { $w = @([MancoLab.Wifi]::Query()) | Select-Object -First 1; if ($w) { $r.Wifi = @{ Ssid = $w.Ssid; Signal = $w.Signal; Channel = $w.Channel; Band = $w.Band; Phy = $w.Phy; RxMbps = [math]::Round($w.RxKbps / 1000) } } } catch { }
    $ZenSync.NetStep = 'Midiendo el router…'
    $r.Router = $(if ($gw) { Measure-ZenPingSeries $gw.Ip 25 80 } else { $null })
    $ZenSync.NetStep = 'Midiendo internet…'
    $r.Internet = Measure-ZenPingSeries '1.1.1.1' 25 80
    # bufferbloat: ping mientras la línea descarga y mientras sube
    $loaded = @{}
    foreach ($dir in 'down', 'up') {
        $ZenSync.NetStep = $(if ($dir -eq 'down') { 'Midiendo el ping con la línea descargando…' } else { 'Midiendo el ping con la línea subiendo…' })
        try {
            $url = $(if ($dir -eq 'down') { 'https://speed.cloudflare.com/__down?bytes=25000000' } else { 'https://speed.cloudflare.com/__up' })
            [MancoLab.LoadGen]::Start($url, 4, ($dir -eq 'up'))
            Start-Sleep -Milliseconds 1500                     # que la línea llegue a saturarse
            $b0 = [MancoLab.LoadGen]::Bytes; $sw = [Diagnostics.Stopwatch]::StartNew()
            $ps = Measure-ZenPingSeries '1.1.1.1' 25 150
            $mbps = ([MancoLab.LoadGen]::Bytes - $b0) * 8 / [math]::Max(0.5, $sw.Elapsed.TotalSeconds) / 1e6
            $ps.Mbps = [math]::Round($mbps, 1)
            $ps.Valid = ($mbps -ge 2)                          # sin tráfico real la prueba no vale
            $loaded[$dir] = $ps
        } catch { $loaded[$dir] = $null }
        finally { [MancoLab.LoadGen]::Stop() }
        Start-Sleep -Milliseconds 800
    }
    $r.LoadedDown = $loaded.down; $r.LoadedUp = $loaded.up
    if ($null -ne $r.Internet.Avg) {
        $adds = @()
        if ($loaded.down -and $loaded.down.Valid -and $null -ne $loaded.down.Avg) { $r.AddedDown = [math]::Round($loaded.down.Avg - $r.Internet.Avg, 1); $adds += $r.AddedDown }
        if ($loaded.up -and $loaded.up.Valid -and $null -ne $loaded.up.Avg) { $r.AddedUp = [math]::Round($loaded.up.Avg - $r.Internet.Avg, 1); $adds += $r.AddedUp }
        $r.BloatValid = ($adds.Count -gt 0)
        if ($adds.Count) { $m = ($adds | Measure-Object -Maximum).Maximum; $r.BloatMs = [math]::Max(0, [math]::Round($m)); $r.Bloat = Get-ZenBufferbloatGrade $r.BloatMs }
    }
    $ZenSync.NetStep = $null
    $r.Findings = @(Get-ZenNetFindings $r)
    Write-ZenLog ("Diagnóstico de red: router {0} ms · internet {1} ms · bufferbloat {2}" -f $(if ($r.Router) { $r.Router.Avg } else { '—' }), $r.Internet.Avg, $(if ($r.Bloat) { $r.Bloat } else { '—' })) 'info'
    return $r
}
