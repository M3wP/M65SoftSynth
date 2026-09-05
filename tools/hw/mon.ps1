# Send one or more monitor commands to the MEGA65 Matrix Mode monitor on COM4
# and print what comes back.  READ COMMANDS ONLY - this script must never be
# used to send t, b, w, s, f, g or anything else that changes the machine.
param(
    [Parameter(Mandatory=$true)][string[]]$Commands,
    [int]$WaitMs = 400
)

$deny = '^\s*[tTbBwWsSfFgGeE#]'
foreach ($c in $Commands) {
    if ($c -match $deny) {
        Write-Error "REFUSED (not a read command): $c"
        exit 1
    }
}

$port = New-Object System.IO.Ports.SerialPort 'COM4', 2000000, 'None', 8, 'One'
$port.ReadTimeout  = 200
$port.WriteTimeout = 500
$port.NewLine      = "`r"

try {
    $port.Open()
} catch {
    Write-Error "Could not open COM4: $($_.Exception.Message)"
    exit 2
}

try {
    Start-Sleep -Milliseconds 100
    $port.DiscardInBuffer()

    foreach ($c in $Commands) {
        $port.Write("$c`r")
        Start-Sleep -Milliseconds $WaitMs
        $buf = ''
        try { $buf = $port.ReadExisting() } catch {}
        Write-Output "===> $c"
        Write-Output $buf
    }
} finally {
    $port.Close()
    $port.Dispose()
}
