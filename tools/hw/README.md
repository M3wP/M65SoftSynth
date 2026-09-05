# Hardware scripts

Three PowerShell scripts for driving a MEGA65 over COM4 while it is running
Rene or Delia. They live here rather than in a scratch directory because
losing them means going looking for them in the middle of a test.

| script | what it does |
|---|---|
| `mon.ps1` | **Read only.** Sends monitor commands and prints what comes back. Refuses anything matching `^\s*[tTbBwWsSfFgGeE#]`, so it can never write memory, set a breakpoint, fill, or resume |
| `drive.ps1` | Types keys into Rene's key buffer. **Writes exactly one byte, at `$9F`**, and nothing else |
| `watch.ps1` | Polls a screen row so a long test can be followed without a key press |

The read/write split is deliberate. `mon.ps1` is the one used constantly and it
is incapable of changing the machine; anything that writes lives in
`drive.ps1`, which writes one address.

## Usage

    .\tools\hw\mon.ps1   -Commands "m 0000E780"
    .\tools\hw\mon.ps1   -Commands "m 0000E0A0","m 0000E140"
    .\tools\hw\drive.ps1 -Keys @('F1','43','43','31','2E','4D','4D','41','0D')

`drive.ps1` handshakes rather than guessing at timing: it pokes a key, then
waits for the program to zero the byte before poking the next, so a key can
never be lost by overwriting one that has not been read yet.

## The COM4 monitor

2,000,000 baud, plain text, and **28-bit addresses want eight hex digits**.
`m <addr>` returns 16 bytes. Native IO base is `$0FFD3000`.

Useful rows on Rene's screen:

| address | row |
|---|---|
| `0000E0A0` | the load prompt, and where `ERROR OPENING FILE!` lands |
| `0000E780` | the bottom row - `CLOCK: MEASURED` when `quincyAutoCal` has finished |

## Loading a file, start to finish

`mega65_ftp`'s `quit` **resets the machine**, so uploads have to come before
the `etherload`, never after.

    C:\TOOLS\mega65_ftp.exe -e -c "lcd <dir>" -c "put <file>.mma" -c "quit"
    C:\TOOLS\etherload.exe -r -4 obj/rene.prg

Then wait for `CLOCK: MEASURED` on the bottom row - an F1 sent before
`quincyAutoCal` finishes is swallowed - and:

    .\tools\hw\drive.ps1 -Keys @('F1')          # load prompt, $A0 is the cursor
    .\tools\hw\drive.ps1 -Keys @(<name>,'0D')   # the name, then RETURN
    .\tools\hw\drive.ps1 -Keys @('20')          # SPACE plays

**The name is typed literally and no extension is appended.** `CC1` fails with
`ERROR OPENING FILE!`; `CC1.MMA` works. The card holds DOS 8.3 names, so
uppercase.
