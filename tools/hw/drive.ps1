# Drive rene through the key buffer at valRenKeyIn ($9F).
#
# This one DOES write to the machine - deliberately, and separately from
# mon.ps1, which stays read-only.  It writes exactly one byte, at $9F, and
# nothing else.
#
# The handshake is the point: poke a key, then wait until the program has
# zeroed the byte again before poking the next.  No timing guesswork, and
# a key can never be lost by overwriting one that has not been read.

param(
    [Parameter(Mandatory=$true)][string[]]$Keys,   # hex bytes, e.g. F1 44 45
    [int]$Tries = 50
)

$KEYADDR = '0000009f'
$ROWADDR = '00000090'                              # $9F is byte 15 of this row

$port = New-Object System.IO.Ports.SerialPort 'COM4', 2000000, 'None', 8, 'One'
$port.ReadTimeout  = 200
$port.WriteTimeout = 500

function Send-Line {
    param($cmd, $waitMs = 120)
    $port.Write("$cmd`r")
    Start-Sleep -Milliseconds $waitMs
    $buf = ''
    try { $buf = $port.ReadExisting() } catch {}
    return $buf
}

function Get-KeyByte {
    $r = Send-Line "m $ROWADDR" 120
    if ($r -match ":$ROWADDR`:([0-9A-Fa-f]{32})") {
        return $matches[1].Substring(30, 2).ToUpper()
    }
    return $null
}

function Wait-Consumed {
    for ($i = 0; $i -lt $Tries; $i++) {
        $v = Get-KeyByte
        if ($v -eq '00') { return $true }
        Start-Sleep -Milliseconds 60
    }
    return $false
}

$port.Open()
try {
    Start-Sleep -Milliseconds 120
    $port.DiscardInBuffer()

    if (-not (Wait-Consumed)) {
        Write-Output "ABORT: key buffer never cleared before starting (reads $(Get-KeyByte))"
        exit 1
    }

    foreach ($k in $Keys) {
        $h = $k.Trim().ToLower()
        Send-Line "s $KEYADDR $h" 120 | Out-Null

        if (Wait-Consumed) {
            Write-Output "sent $h  ok"
        } else {
            Write-Output "sent $h  NOT CONSUMED (still $(Get-KeyByte)) - stopping"
            exit 2
        }
    }
    Write-Output "all keys consumed"
} finally {
    $port.Close()
    $port.Dispose()
}
