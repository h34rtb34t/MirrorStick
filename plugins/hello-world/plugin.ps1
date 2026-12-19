# Example plugin: a console command.
# Register-MSCommand makes a command available in the console (and lists it under "from plugins" in help).
Register-MSCommand -Name 'hello' -Description 'says hello (example plugin)' -Script {
    param([string]$Name = 'there')
    Write-MSLine ('  Hello, ' + $Name + '!   MirrorStick ' + $MirrorStick.Version + ' is running in the ' + $MirrorStick.Context) 'accent'
}