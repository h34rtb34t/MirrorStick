# Example plugin: hooks. A hook is a script block that MirrorStick calls when something happens.
# Events: ConsoleStart, SyncStart, PlanReady, BeforeApply, SyncDone, SyncFailed, GuardRefused
Register-MSHook -Event SyncDone -Script {
    param($e)
    try { if ($e.ExitCode -eq 0) { [Console]::Beep(880, 150); [Console]::Beep(1175, 200) } else { [Console]::Beep(440, 400) } } catch { }
}
Register-MSHook -Event SyncFailed -Script {
    param($e)
    try { [Console]::Beep(220, 600) } catch { }
}