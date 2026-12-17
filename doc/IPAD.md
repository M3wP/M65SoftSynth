## Using Delia with a Stock iPad (No Computer or MIDI Gear Required)

You can load `.syx` sound banks onto your MEGA65 and play Delia live—or play standard `.mid` song files—using a stock iPad over Wi-Fi. No jailbreak, adapters, or computer are needed.

> **Not yet tried on a real iPad.** Everything below is how it *should* work, from what `deliasend.py` and Delia do on other platforms. The app names and menu paths in particular have not been checked. If you try it, please report what actually happened—especially anything that differs from these steps.

### What You Need
1. **Your MEGA65** running Delia, connected to your home router via Ethernet.
2. **An iPad** connected to the **same Wi-Fi network**.
3. **Two free apps** from the iPad App Store:
   * **[a-Shell](https://apps.apple.com/app/a-shell/id1473805438)** — Used to send `.syx` patch banks to Delia at full network speed.
   * **A free MIDI Keyboard or Song Player app** — Such as **MIDI Designer Lite** (to play on-screen piano keys) or **Sweet MIDI Player** (to play `.mid` files).

---

### Step 1: Load a `.syx` Sound Bank onto Delia

With no bank loaded, MIDI channels 1 to 12 each play a plain sawtooth on one of the SID voices, so you can test the connection before loading anything. To load full multi-channel patch banks (`.syx` files) reliably without MIDI driver buffer limits, use `deliasend.py` inside **a-Shell**.

1. **Install a-Shell:** Download and open **a-Shell** (free) from the App Store once so it creates its folder on your iPad.
2. **Copy the files to a-Shell:**
   * Download `deliasend.py` and your `.syx` bank file (for example, `pulse1.syx`) onto your iPad.
   * Open the built-in Apple **Files** app.
   * Go to **Browse > On My iPad > a-Shell** and move both `deliasend.py` and `pulse1.syx` into that folder.
3. **Send the bank to Delia:**
   * Open **a-Shell**, type the following command, and tap **Return**:
     ```bash
     python3 deliasend.py pulse1.syx
     ```
   * The first time you run this, iPadOS will ask: *"a-Shell would like to find and connect to devices on your local network."* Tap **Allow**.
   * `deliasend.py` will automatically discover Delia on your network, stream the patch bank with full error-checking, and save Delia's address for next time.

> **If `deliasend.py` cannot find Delia, give it the address.**
> Finding Delia by name uses multicast (Bonjour), and that can fail in two ways. Some routers block it. And since iPadOS 14, an app needs special permission from Apple to use multicast at all—whether a-Shell has it is **unknown**. If it does not, auto-discovery will never work from a-Shell, and the address route below is the normal one rather than a fallback. Either way, type Delia's IP address once:
> ```bash
> python3 deliasend.py 192.168.1.50 pulse1.syx
> ```
> *(Replace `192.168.1.50` with the IP shown on your MEGA65 screen.)* Once that succeeds, `deliasend.py` remembers the address automatically for all future commands.

---

### Step 2: Connect Your iPad to Play Delia (rtpMIDI)

Because iPadOS has Apple Network MIDI (rtpMIDI) built in, your MEGA65 will appear automatically on your iPad once connected to the same network.

1. Open your MIDI app (for example, **MIDI Designer Lite** or **Sweet MIDI Player**).
2. Open the app's **Connections** or **Network MIDI** settings menu:
   * In *MIDI Designer Lite*, tap **Config** (gear/wrench icon) > **Connections** > **Network MIDI**.
3. Look under **Found on Network** (or **Directory**) for your MEGA65 (for example, `DELIA-3F2A`).
4. Tap **DELIA-XXXX** and tap **Connect**.
5. **Start playing!** Play keys on your screen or hit play on a `.mid` file—Delia will immediately play using the patch bank you loaded in Step 1.

---

### Swapping Sound Banks While Playing

You do **not** need to disconnect your MIDI app to load a new sound bank:
1. Switch back to **a-Shell**.
2. Run `python3 deliasend.py another_bank.syx`.
3. Switch back to your MIDI app and keep playing—your rtpMIDI connection stays active the entire time.

---

### Troubleshooting

* **"No synths found" or connection times out:**
  * Make sure your iPad is on your main Wi-Fi network and **not** a "Guest" Wi-Fi network (Guest networks isolate devices from Ethernet).
  * Check that you tapped **Allow** when iPadOS asked for Local Network permission. You can verify this in iPad **Settings > Privacy & Security > Local Network > a-Shell**.
* **Delia got a new IP address after moving routers:**
  * Run `python3 deliasend.py <NEW-IP-ADDRESS> pulse1.syx` once. As soon as it connects, `deliasend.py` updates its saved address automatically.
* **No sound when playing keys:**
  * Confirm your MIDI app is transmitting on a channel that has a voice: any of **1 to 12** with no bank loaded, or whichever channels your `.syx` bank maps.
