# =============================================================================
#  MancoLab - Asistente con IA (Gemini) a través del intermediario de Cloudflare.
#
#  MancoLab NO conoce la clave de Gemini: solo la dirección del Worker (src\ai.json).
#  El Worker guarda la clave como secreto, añade las instrucciones y limita a 30
#  preguntas por PC y por día. A la IA se le envía la pregunta y un resumen de solo
#  lectura del PC (sin nombre de usuario ni rutas de carpetas). La IA no ejecuta nada.
# =============================================================================

$script:ZenAiDailyLimit = 30

function Get-ZenAiConfig {
    $p = Join-Path $ZenRoot 'src\ai.json'
    $cfg = @{ Url = '' }
    if ($script:AiUrlOverride) { $cfg.Url = $script:AiUrlOverride; return $cfg }   # solo vista previa
    try {
        if (Test-Path -LiteralPath $p) {
            $j = [IO.File]::ReadAllText($p, [Text.Encoding]::UTF8) | ConvertFrom-Json
            if ([string]$j.url -match '^https://[A-Za-z0-9.-]+\.workers\.dev/?$' -or [string]$j.url -match '^http://(127\.0\.0\.1|localhost):\d+/?$') { $cfg.Url = ([string]$j.url).TrimEnd('/') }
        }
    } catch { }
    return $cfg
}

# Identificador anónimo del PC (para el límite diario): huella del MachineGuid, no se puede revertir
function Get-ZenPcId {
    $g = ''
    try { $g = [string](Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Cryptography' -Name MachineGuid -ErrorAction Stop).MachineGuid } catch { $g = "$env:COMPUTERNAME" }
    $sha = [Security.Cryptography.SHA256]::Create()
    $h = $sha.ComputeHash([Text.Encoding]::UTF8.GetBytes("mancolab:$g"))
    return ([BitConverter]::ToString($h) -replace '-', '').Substring(0, 20).ToLower()
}

# Envía la pregunta al Worker. Devuelve @{ Ok; Answer; Error; Status }
function Invoke-ZenAiAsk([string]$Url, [string]$Question, [string]$Context, [string]$Pc) {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    # tz = diferencia con UTC en minutos: el Worker cuenta las 30 preguntas por día LOCAL (se reinician a las 00:00 de cada PC)
    $tz = [int][TimeZoneInfo]::Local.GetUtcOffset([DateTime]::Now).TotalMinutes
    $body = @{ question = $Question; context = $Context; pc = $Pc; tz = $tz } | ConvertTo-Json -Compress
    $bytes = [Text.Encoding]::UTF8.GetBytes($body)
    $req = [Net.HttpWebRequest]::Create($Url)
    $req.Method = 'POST'; $req.ContentType = 'application/json; charset=utf-8'; $req.Timeout = 45000
    $req.UserAgent = 'MancoLab'; $req.Headers.Add('X-MancoLab', '1')
    $req.ContentLength = $bytes.Length
    try {
        $s = $req.GetRequestStream(); $s.Write($bytes, 0, $bytes.Length); $s.Close()
        $resp = $req.GetResponse()
        $status = [int]$resp.StatusCode
    } catch [Net.WebException] {
        $resp = $_.Exception.Response
        if (-not $resp) { return @{ Ok = $false; Status = 0; Error = 'No hay conexión con el servidor de la IA.' } }
        $status = [int]$resp.StatusCode
    }
    $rd = New-Object IO.StreamReader ($resp.GetResponseStream(), [Text.Encoding]::UTF8)
    $txt = $rd.ReadToEnd(); $rd.Close(); $resp.Close()
    $j = $null
    try { $j = $txt | ConvertFrom-Json } catch { }
    if ($status -eq 200 -and $j -and $j.answer) { return @{ Ok = $true; Status = 200; Answer = [string]$j.answer } }
    $msg = $(if ($j -and $j.error) { [string]$j.error } else { "Error $status del servidor de la IA." })
    return @{ Ok = $false; Status = $status; Error = $msg }
}
