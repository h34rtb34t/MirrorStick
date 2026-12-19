# Example plugin: remembers the plan, then writes a report when the sync is done.
Register-MSHook -Event PlanReady -Script {
    param($e)
    $global:MSReportPlan = $e
}
Register-MSHook -Event SyncDone -Script {
    param($e)
    $archive = $MirrorStick.Paths.Archive
    if (-not (Test-Path -LiteralPath $archive)) { return }
    $plan = $global:MSReportPlan
    $lines = @('# Sync report', '', ('Time: ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')), ('Result: ' + $e.Summary), '')
    if ($plan) {
        foreach ($pair in @(@('New', $plan.New), @('Changed', $plan.Changed), @('Removed', $plan.Removed))) {
            $lines += ('## ' + $pair[0] + ' (' + @($pair[1]).Count + ')')
            foreach ($f in @($pair[1]) | Select-Object -First 200) { $lines += ('- ' + $f) }
            $lines += ''
        }
    }
    [IO.File]::WriteAllLines((Join-Path $archive ('report-' + (Get-Date -Format 'yyyy-MM-dd_HHmmss') + '.md')), $lines)
}