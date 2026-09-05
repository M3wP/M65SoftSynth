# Watch the border colour and report when it first goes red.
#
# $D020 is rene's own instrument: black between IRQ entries, white while the
# IRQ works, RED and sticky from the first tick that ran late.  So the useful
# measurement is HOW LONG until red, not whether it is red right now.
#
# Read only.  Native IO base is $0FFD3000, so $D020 is 0ffd3020.

param(
    [int]$Seconds = 45,
    [string]$Label = ''
)

$port = New-Object System.IO.Ports.SerialPort 'COM4', 2000000, 'None', 8, 'One'
$port.ReadTimeout = 200
$port.Open()

try {
    Start-Sleep -Milliseconds 120
    $port.DiscardInBuffer()

    $t0  = Get-Date
    $red = $null
    $seen = @{}

    while (((Get-Date) - $t0).TotalSeconds -lt $Seconds) {
        $port.Write("m 0ffd3020`r")
        Start-Sleep -Milliseconds 120
        $r = ''
        try { $r = $port.ReadExisting() } catch {}

        if ($r -match ':0FFD3020:([0-9A-Fa-f]{2})') {
            $v = $matches[1].ToUpper()
            $seen[$v] = $true
            if ($v -eq '02' -and $red -eq $null) {
                $red = ((Get-Date) - $t0).TotalSeconds
            }
        }
        Start-Sleep -Milliseconds 400
    }

    $vals = ($seen.Keys | Sort-Object) -join ','
    if ($red -ne $null) {
        Write-Output ("{0}: RED after {1:N1}s   (border values seen: {2})" -f $Label, $red, $vals)
    } else {
        Write-Output ("{0}: no red in {1}s      (border values seen: {2})" -f $Label, $Seconds, $vals)
    }
} finally {
    $port.Close()
    $port.Dispose()
}
