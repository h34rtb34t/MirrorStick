# plugins.ps1 - hooks, plugin commands and the plugin loader.
#
# A plugin is a folder in plugins\ with a plugin.json and a plugin.ps1. It only loads when its id is listed in
# config  plugins.enabled  (turn it on with the console command  plugins enable <id>).
# A plugin runs with the same rights as MirrorStick. Only enable plugins you have read and trust.

$script:MSHooks = @{}
$script:MSPluginCommands = [ordered]@{}
$script:MSLoadedPlugins = @()
$script:MSPluginErrors = @()
$script:MSContext = 'console'          # 'console' or 'sync'
$script:MSHookEvents = 'ConsoleStart', 'SyncStart', 'PlanReady', 'BeforeApply', 'SyncDone', 'SyncFailed', 'GuardRefused'

function Set-MSContext([string]$ctx) { $script:MSContext = $ctx }

function Register-MSHook {
    param([Parameter(Mandatory)][string]$Event, [Parameter(Mandatory)][scriptblock]$Script)
    if ($script:MSHookEvents -notcontains $Event) { throw ('Unknown event "' + $Event + '". Events: ' + ($script:MSHookEvents -join ', ')) }
    if (-not $script:MSHooks.ContainsKey($Event)) { $script:MSHooks[$Event] = @() }
    $script:MSHooks[$Event] += $Script
}

function Invoke-MSHook {
    param([string]$Event, $Data = @{})
    if (-not $script:MSHooks.ContainsKey($Event)) { return }
    foreach ($h in @($script:MSHooks[$Event])) {
        try { & $h $Data } catch { $script:MSPluginErrors += ('hook ' + $Event + ': ' + $_.Exception.Message); Write-Host ('  plugin hook ' + $Event + ' failed: ' + $_.Exception.Message) -ForegroundColor DarkYellow }
    }
}

function Register-MSCommand {
    param([Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][scriptblock]$Script, [string]$Description = '')
    if ($script:MSContext -ne 'console') { return }
    Set-Item -Path ('function:global:' + $Name) -Value $Script
    $script:MSPluginCommands[$Name] = $Description
}

function Get-MSPluginsDir { return (Join-Path (Get-MSRoot) 'plugins') }

function Get-MSPlugins {
    $enabled = @((Get-MSConfig).plugins.enabled)
    $list = @()
    $dir = Get-MSPluginsDir
    if (-not (Test-Path -LiteralPath $dir)) { return $list }
    foreach ($d in (Get-ChildItem -LiteralPath $dir -Directory | Sort-Object Name)) {
        $mf = Join-Path $d.FullName 'plugin.json'
        if (-not (Test-Path -LiteralPath $mf)) { continue }
        try { $j = [IO.File]::ReadAllText($mf, [Text.Encoding]::UTF8) | ConvertFrom-Json } catch { $list += [pscustomobject]@{ Id = $d.Name; Name = $d.Name; Version = ''; Description = 'plugin.json is not valid JSON'; Enabled = $false; Valid = $false; Path = $d.FullName }; continue }
        $id = [string]$j.id; if (-not $id) { $id = $d.Name }
        $list += [pscustomobject]@{ Id = $id; Name = [string]$j.name; Version = [string]$j.version; Description = [string]$j.description; MinVersion = [string]$j.minVersion; Enabled = ($enabled -contains $id); Valid = (Test-Path -LiteralPath (Join-Path $d.FullName 'plugin.ps1')); Path = $d.FullName }
    }
    return $list
}

function Import-MSPlugins {
    param([string]$Context = 'console')
    Set-MSContext $Context
    $cfg = Get-MSConfig
    $script:MSLoadedPlugins = @()
    $safe = @{ Version = (Get-MSVersion); Root = (Get-MSRoot); Context = $Context; Paths = (Get-MSPaths); AppName = [string]$cfg.appName }
    $global:MirrorStick = $safe
    foreach ($p in (Get-MSPlugins)) {
        if (-not $p.Enabled) { continue }
        if (-not $p.Valid) { $script:MSPluginErrors += ($p.Id + ': plugin.ps1 is missing'); continue }
        if ($p.MinVersion) { try { if ([version]$p.MinVersion -gt [version](Get-MSVersion)) { $script:MSPluginErrors += ($p.Id + ': needs MirrorStick ' + $p.MinVersion + ' or newer'); continue } } catch { } }
        try { . (Join-Path $p.Path 'plugin.ps1'); $script:MSLoadedPlugins += $p.Id }
        catch { $script:MSPluginErrors += ($p.Id + ': ' + $_.Exception.Message); Write-Host ('  plugin ' + $p.Id + ' failed to load: ' + $_.Exception.Message) -ForegroundColor DarkYellow }
    }
}

function Set-MSPluginEnabled {
    param([string]$Id, [bool]$On)
    $known = @(Get-MSPlugins | ForEach-Object { $_.Id })
    if ($known -notcontains $Id) { throw ('No plugin with id "' + $Id + '". Installed: ' + ($known -join ', ')) }
    $cfg = Get-MSConfig
    $list = @($cfg.plugins.enabled | Where-Object { $_ -ne $Id })
    if ($On) { $list += $Id }
    $cfg.plugins.enabled = $list
    Save-MSConfig $cfg
}