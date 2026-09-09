# Listen to the MEGA65 debug TTY on COM4 and print what arrives.
#
# The hypervisor's $D643 trap puts a character on the same serial port the
# monitor uses, so a program built with DEF_SYN_TTY=1 reports its own
# progress without anything having to stop the machine or time a breakpoint
# against a boot.
#
# Sends NOTHING.  Start it, then etherload in another window.
#
#     .\tools\hw\tty.ps1 -Seconds 15
param(
    [int]$Seconds = 15
)

$port = New-Object System.IO.Ports.SerialPort 'COM4', 2000000, 'None', 8, 'One'
$port.ReadTimeout = 200

try {
    $port.Open()
} catch {
    Write-Error "Could not open COM4: $($_.Exception.Message)"
    exit 2
}

try {
    $port.DiscardInBuffer()
    $end = (Get-Date).AddSeconds($Seconds)
    $acc = ''

    while ((Get-Date) -lt $end) {
        try { $acc += $port.ReadExisting() } catch {}
        Start-Sleep -Milliseconds 50
    }

    Write-Output $acc
} finally {
    $port.Close()
    $port.Dispose()
}
