# Stop, step and resume the CPU on the MEGA65 Matrix Mode monitor on COM4.
#
# SEPARATE FROM mon.ps1 ON PURPOSE.  mon.ps1 refuses t, b, w, s, f and g so
# that the script used constantly is incapable of changing the machine, and
# that guarantee is worth more than the convenience of one script.  This is
# the other half, and it is meant to be reached for deliberately.
#
# Register reads on a RUNNING cpu are a sample of wherever it happened to be.
# To read anything meaningful, stop it first:
#
#     .\tools\hw\dbg.ps1 -Stop                    t1, then r
#     .\tools\hw\dbg.ps1 -Step 20                 single step, showing each
#     .\tools\hw\dbg.ps1 -Go                      t0, let it run again
#
# LEAVING IT STOPPED LEAVES THE MACHINE STOPPED.  -Go is what puts it back,
# and a session that ends without one has parked the user's hardware.
param(
    [switch]$Stop,
    [switch]$Go,
    [int]$Step = 0,
    [string]$Break = '',
    [int]$BreakWaitMs = 3000,
    [string[]]$Commands = @(),
    [int]$WaitMs = 300
)

$port = New-Object System.IO.Ports.SerialPort 'COM4', 2000000, 'None', 8, 'One'
$port.ReadTimeout  = 200
$port.WriteTimeout = 500
$port.NewLine      = "`r"

function Send-Cmd([string]$c, [int]$wait, [switch]$Quiet) {
    $port.Write("$c`r")
    Start-Sleep -Milliseconds $wait
    $buf = ''
    try { $buf = $port.ReadExisting() } catch {}
    if (-not $Quiet) { Write-Output $buf.Trim() }
    return $buf
}

try {
    $port.Open()
} catch {
    Write-Error "Could not open COM4: $($_.Exception.Message)"
    exit 2
}

try {
    Start-Sleep -Milliseconds 100
    $port.DiscardInBuffer()

    if ($Stop) {
        Send-Cmd 't1' $WaitMs -Quiet | Out-Null
        Write-Output '--- stopped ---'
        Send-Cmd 'r' $WaitMs
    }

    if ($Step -gt 0) {
#       t1 first whether or not -Stop was given.  Stepping a running CPU
#       is what "goes wild" means.
        Send-Cmd 't1' $WaitMs -Quiet | Out-Null

        for ($i = 1; $i -le $Step; $i++) {
#           A bare CR is one instruction while stopped.  t0 then t1
#           is NOT a step - it resumes and re-halts, and the CPU can
#           cover thousands of instructions in between.
            $r = Send-Cmd '' 60 -Quiet

            $line = ($r -split "`n" | Where-Object { $_ -match '^\s*[0-9A-F]{4}\s' } | Select-Object -First 1)
            if (-not $line) { $line = ($r -split "`n" | Where-Object { $_.Trim() } | Select-Object -Last 1) }
            Write-Output ("{0,4}  {1}" -f $i, $line.Trim())
        }
    }

    if ($Break) {
#       Breakpoint, then let it run into it.  The monitor reports when
#       it is hit; poll r until the PC settles on the address.
        Send-Cmd "b$Break" $WaitMs -Quiet | Out-Null
        Send-Cmd 't0' $WaitMs -Quiet | Out-Null
        Start-Sleep -Milliseconds $BreakWaitMs
        Send-Cmd 't1' $WaitMs -Quiet | Out-Null
        Write-Output "--- after break $Break ---"
        Send-Cmd 'r' $WaitMs
    }

    foreach ($c in $Commands) {
        Write-Output "===> $c"
        Send-Cmd $c $WaitMs
    }

    if ($Go) {
        Send-Cmd 't0' $WaitMs -Quiet | Out-Null
        Write-Output '--- running ---'
    }
} finally {
    $port.Close()
    $port.Dispose()
}
