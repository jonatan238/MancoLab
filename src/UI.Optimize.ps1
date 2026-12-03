# =============================================================================
#  MancoLab - Optimización (Etapa 6): tres modos, resumen antes de aplicar y ficha de cada ajuste
#  Equilibrado: lo que tiene evidencia y le conviene a tu PC (predeterminado).
#  Rendimiento máximo: todo lo compatible; tú decides qué sacrificar.
#  Personalizado: la biblioteca completa, ajuste por ajuste.
# =============================================================================

function Initialize-ZenOptModes {
    if (-not $ui.OptModes) { return }
    $ui.OptModes.Children.Clear()
    $defs = @(
        @{ Key = 'balanced'; Icon = 'E9E9'; Title = 'Equilibrado'; Desc = 'Lo que tiene evidencia y le conviene a tu PC. Sin tocar la apariencia ni funciones que usas.'; Tag = 'Recomendado para empezar' }
        @{ Key = 'max'; Icon = 'E945'; Title = 'Rendimiento máximo'; Desc = 'Todo lo compatible, incluidos los ajustes pequeños. Antes de aplicar ves qué ganas y qué sacrificas.'; Tag = 'Para exprimir el equipo' }
        @{ Key = 'custom'; Icon = 'E70F'; Title = 'Personalizado'; Desc = 'Elige ajuste por ajuste en la biblioteca de abajo. Cada uno tiene su ficha con todos los detalles.'; Tag = 'Control total' }
    )
    foreach ($d in $defs) {
        $b = New-ZenUi @"
<Button Style="{DynamicResource BtnCard}" Margin="7" HorizontalContentAlignment="Stretch" Padding="18,16">
  <StackPanel>
    <StackPanel Orientation="Horizontal"><TextBlock Text="&#x$($d.Icon);" FontFamily="{DynamicResource IconFont}" FontSize="15" VerticalAlignment="Center" Margin="0,0,10,0"/><TextBlock Text="$(X $d.Title)" FontSize="14.5" FontWeight="SemiBold" VerticalAlignment="Center"/></StackPanel>
    <TextBlock Text="$(X $d.Desc)" FontSize="12" Foreground="{DynamicResource Text2Brush}" TextWrapping="Wrap" Margin="0,8,0,8"/>
    <TextBlock Text="$(X $d.Tag)" FontSize="11" Foreground="{DynamicResource Text3Brush}"/>
  </StackPanel>
</Button>
"@
        $b.Tag = $d.Key
        Add-ZenClick $b { param($s) Start-ZenOptMode ([string]$s.Tag) }
        [void]$ui.OptModes.Children.Add($b)
    }
}

function Start-ZenOptMode([string]$Mode) {
    if ($Mode -eq 'custom') { $ui.OptTabs.BringIntoView(); Show-ZenToast 'Elige los ajustes uno a uno en la biblioteca. Pulsa «Ficha» en cualquiera para ver todos sus detalles.' 'info'; return }
    if (-not $script:IsAdmin) { Show-ZenToast 'Abre MancoLab como administrador para aplicar ajustes.' 'warn'; return }
    if ($script:TweakStates.Count -eq 0) { Show-ZenToast 'Espera a que termine el análisis inicial…' 'info'; return }
    $threads = $(if ($script:Inventory) { [int]$script:Inventory.Cpu.Threads } else { 8 })
    $smart = $(if ($Mode -eq 'balanced' -and $script:Inventory) { @((Get-ZenSmartPlan $script:Inventory $script:TweakStates $script:Games).Items) } else { $null })
    $plan = @(Get-ZenModePlan $Mode $script:TweakStates $threads $smart)
    if (-not $plan.Count) { Show-ZenToast $(if ($Mode -eq 'balanced') { 'Ya tienes todo lo recomendado para tu PC.' } else { 'No quedan ajustes compatibles sin aplicar.' }) 'ok'; return }
    Show-ZenPlanReview $Mode $plan
}

# Resumen antes de aplicar + lista revisable (cada ajuste se puede desmarcar)
function Show-ZenPlanReview([string]$Mode, $Plan) {
    $checked = @($Plan | Where-Object { $_.Checked } | ForEach-Object { $_.Id })
    $s = Get-ZenPlanSummary $checked
    $rows = @(
        @('Qué se va a hacer', "$($s.Count) cambio(s) marcados de $(@($Plan).Count) disponibles. Áreas: $(@($s.Cats) -join ', ').", 'what'),
        @('Riesgo', "$($s.L1) de nivel 1 (bajo) · $($s.L2) de nivel 2 (moderado) · $($s.L3) de nivel 3 (avanzado).$(if ($s.Reboot) { " $($s.Reboot) necesita(n) reiniciar." })", $(if ($s.L2 + $s.L3) { 'warn' } else { 'ok' })),
        @('Qué puedes ganar', "$(@($s.Gain) -join '. ')." + ' No es una garantía de más FPS: compruébalo con el Laboratorio.', 'feel'))
    if (@($s.Lose).Count) { $rows += , @('Qué sacrificas', (@($s.Lose) -join "`n"), 'warn') }
    $rows += , @('Cómo deshacerlo', 'Cada cambio guarda su valor original. Puedes revertirlo uno a uno, por sección o todo junto desde Configuración.', 'undo')
    $items = @($Plan | ForEach-Object {
            $t = Get-ZenTweak $_.Id
            @{ Text = $t.Name; Sub = "$($script:ZenLevelNames[(Get-ZenTweakLevel $t)]) · $($script:ZenImpactNames[(Get-ZenTweakImpact $t)]) · $($_.Why)"; Checked = [bool]$_.Checked; Value = $_.Id } })
    $title = $(if ($Mode -eq 'balanced') { 'Modo equilibrado' } else { 'Modo rendimiento máximo' })
    Show-ZenDialog -Title $title -Text 'Revisa el resumen y la lista: puedes desmarcar lo que no quieras (o marcar lo que venga desmarcado).' -Details $rows -Items $items `
        -Ok 'Aplicar seleccionados' -Kind 'bolt' -Context @{ Mode = $Mode; Title = $title } -OnOk {
        param($c)
        $sel = @($c.Selected); if (-not $sel.Count) { return }
        Start-ZenBatch -Ids $sel -Apply $true -Title "$($c.Context.Title)…" -RestorePoint ([bool]$script:Settings.RestorePointBeforeOptimize)
    }
}

# Ficha completa de un ajuste: qué es, qué modifica, beneficio, evidencia, riesgo, compatibilidad, valores y reversión
function Show-ZenTweakSheet([string]$Id) {
    $t = Get-ZenTweak $Id; if (-not $t) { return }
    $ev = Get-ZenEvidence $Id; $d = $script:ZenTweakDetails[$Id]; $lvl = Get-ZenTweakLevel $t
    $st = [string]$script:TweakStates[$Id]
    $b = Read-ZenBackup; $entry = $b.tweaks[$Id]
    $rows = @(, @('Qué es', $t.Desc, 'what'))
    if ($d -and $d.What) { $rows += , @('Qué modifica', $d.What, 'what') }
    $rows += , @('Beneficio esperado', "$(Get-ZenTweakBenefit $t). $($script:ZenImpactNames[(Get-ZenTweakImpact $t)]).", 'feel')
    if ($d -and $d.Feel) { $rows += , @('Qué vas a notar', $d.Feel, 'feel') }
    $rows += , @("Evidencia: $($ev.Label)", $ev.Note, $(if ($ev.Level -in 'harmful', 'experimental', 'none') { 'warn' } else { 'what' }))
    $rows += , @($script:ZenLevelNames[$lvl], $(if ($d -and $d.Risk) { $d.Risk } else { 'Cambio normalmente reversible y con consecuencias limitadas.' }), $(if ($lvl -ge 2) { 'warn' } else { 'ok' }))
    $rows += , @('Compatibilidad', $(if ($st -eq 'na') { Get-ZenNaReason $t } elseif ($t.CpuCaution -and $script:Inventory -and $script:Inventory.Cpu.Threads -le 4) { "Compatible, pero no recomendado con $($script:Inventory.Cpu.Threads) hilos de procesador." } else { 'Compatible con este PC.' }), $(if ($st -eq 'na') { 'warn' } else { 'ok' }))
    $rows += , @('Estado', $(switch ($st) { 'on' { "Aplicado$(if ($entry -and $entry.date) { " el $($entry.date)" })." } 'na' { 'No disponible en este PC.' } default { 'Sin aplicar (Windows tiene su valor original).' } }), 'what')
    $rows += , @('Cómo se revierte', $(if ($entry) { 'Vuelve exactamente al valor que tenía tu Windows antes de aplicarlo (guardado en la copia de MancoLab).' } elseif ($st -eq 'on') { 'Se aplicó fuera de MancoLab o antes de tener copia: al revertir se usa el valor por defecto de Windows.' } else { 'Al aplicarlo, MancoLab guarda primero el valor actual para poder volver a él.' }), 'undo')
    if (Test-ZenAdvanced) {
        $reg = @(Get-ZenTweakRegistry $t | Where-Object { $_ })
        if ($reg.Count) {
            $lines = @($reg | ForEach-Object {
                    $cur = Read-ZenReg $_.P $_.N
                    "$($_.P)\$($_.N) → aplicado: $($_.V) · ahora: $(if ($cur.Exists) { @($cur.Value) -join ',' } else { '(no existe)' })"
                })
            $rows += , @('Registro (avanzado)', ($lines -join "`n"), 'what')
        }
        if ($entry -and @($entry.reg).Count) { $rows += , @('Valores originales guardados', ((@($entry.reg | Where-Object { $_ }) | ForEach-Object { "$($_.N) = $(if ($_.Existed) { @($_.Value) -join ',' } else { '(no existía)' })" }) -join "`n"), 'undo') }
        foreach ($s in @($t.Services | Where-Object { $_ })) { $rows += , @("Servicio $($s.N)", "Modo de inicio ahora: $(Get-ZenServiceStart $s.N)", 'what') }
    }
    Show-ZenDialog -Title $t.Name -Text "$($script:ZenCategories[[string]$t.Cat].Title) · $($script:ZenLevelNames[$lvl])" -Details $rows -Ok 'Cerrar' -Cancel '' -Kind 'info'
}
