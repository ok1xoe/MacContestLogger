# SO2V — two entry windows on one rig

Equivalent of N1MM+ **SO2V** (Single Operator 2 VFO). To turn it on: **"Nastavení →
Hardware → SO2V"** (Settings → Hardware → SO2V; the choice is saved as `radioMode`
in `config.json`).

- Next to the main window (VFO A), an **"Zadávací okno — VFO B"** (Entry window —
  VFO B) opens with the same fields, keys and F-keys.
- **Active window = active VFO**: a click or focus into a window switches the rig
  over CAT (`V VFOA` / `V VFOB`) — that VFO both receives and transmits. The top
  row of the window shows "VFO A — aktivní (vysílá)" (active, transmitting).
- Each window has its own callsign, exchange and frequency; the frequency and mode
  from the rig, a click on a spot and exchange prefill are taken only by the active
  window. The frequency of the inactive VFO stays as it was and is restored on
  return.
- Typical use: Run on VFO A, hunting multipliers on VFO B — switching with one
  click between the windows.

- **Sub receiver** (rigs with two receivers and "Sub receiver always on" in the rig's settings): **Alt+F12** switches
  the dual watch on / off. **Ctrl+Alt+D** starts the CQ repeat on VFO A with the sub receiver on, so you tune the
  sub receiver on the rig between the CQs; a caller there is worked from the VFO B window (`\`, Pause). Ctrl+Alt+D
  again stops the repeat and switches the sub receiver back off (unless it is always on). MCL does not read the sub
  receiver's knob over hamlib: the VFO B window shows its frequency once VFO B is selected.
- The spectrum window draws the other VFO as a line in the accent colour.

Switching back to SO1V closes the VFO B window. The rig must support VFO selection
through hamlib (most transceivers with CAT).

# SO2R — two rigs

Equivalent of N1MM+ **SO2R** with an **OTRSP** controller (SO2RDuino, YCCC SO2R
Box+, microHAM in OTRSP mode). To turn it on: **"Nastavení → Hardware → SO2R"**
(Settings → Hardware → SO2R).

- **Rig 1** is the main rig from Settings. **Rig 2** connects to a running
  `rigctld` (host and port in the Hardware tab, default `localhost:4534`), e.g.
  `rigctld -m <model> -r /dev/cu.usbserial-… -t 4534`. Each window has its own CAT
  button and LED.
- The window **"Zadávací okno — rig 2"** (Entry window — rig 2) works with rig 2;
  tuning, split, RIT and spots go to the rig of the window with the **entry focus**.
- **Two foci, as in N1MM.** The **entry (RX) focus** — the green LED in the window's top row — is the window you
  type in (and, with an OTRSP box, the radio in your headphones). The **transmit focus** — the red LED, orange while
  transmitting — is the radio the keyer, the voice keyer, the paddle, the footswitch PTT and a plugin's PTT key.
  `\` and a click into a window move only the entry focus; an F-key, ESM Enter, `;`, `'`, typed CW (Ctrl+K) or
  Ctrl+T sent from a window first move the transmit focus there. So you can type a call on the S&P radio while the
  CQ still goes out on the run radio, and pressing Enter sends on the S&P radio.
- **OTRSP controller** (serial port in Settings): the entry focus sends `RX1`/`RX2` (stereo `RX1S`/`RX2S`), the
  transmit focus `TX1`/`TX2`.
- **microHAM controller** (Settings → Hardware → SO2R → *SO2R controller protocol* → *microHAM (MK2R over USB)*, with
  the control port of the box in the serial port field): the transmit focus sends `FT1`/`FT2`, the entry focus
  `FR1`/`FR2` (stereo `FRS`), the antenna output `AS1dd`/`AS2dd` (`dd` = 00-15), each command ended by CR. A command
  the box rejects comes back as `E` plus the command; the program reads these replies and shows
  "SO2R: microHAM rejected the command …" in the status line. The box has to be set to TX / RX auto focus and, for the
  antenna output, to protocol control in the microHAM router. The `{OTRSP cmd}` macros send `cmd` as written, so with
  this protocol they take microHAM commands (e.g. `{OTRSP SA2}` recalls function 2). The control port is a USB virtual serial
  port, so its speed is only nominal (8N1 at 9600 is used, no flow control). The `FRD` mask is twelve 0/1 digits
  for the headphone source LEDs (the manual's example `100000000010` puts the main receiver of rig 1 in the left ear
  and that of rig 2 in the right ear); the focus switching does not use it. Not verified on a real box: the
  two-digit `dd` of `AS` (the manual only says "decimal value"), whether the `SA` function digit counts from 0 or 1
  (the manual says functions 1-8), and the order of the `FRD` digits beyond that example.
- **Radio swap times** (Nastavení → SO2R, N1MM Config → SO2R): the *tail time* delays the switch to the other radio
  after a transmission you interrupted there (an aborted CQ), the *lead time* is the pause between the switch and the
  first keying (station accessories see the change). Both default to 0 ms and apply to CW and voice messages.
- **Winkeyer second output** (Nastavení → SO2R → *Winkeyer: rádio 2 na druhém výstupu*): radio 1 is keyed on
  KEY OUT 1, radio 2 on KEY OUT 2 (WinKeyer 2 and later); the pin configuration follows the transmit focus before
  each message. Without it both radios share KEY OUT 1 and the SO2R box switches the key line.
- In SO2R the sent CW is always echoed in the status line with its radio (`CW R2: …`), as N1MM does.

| Key | Action |
|---|---|
| **\\** | the entry (RX) focus to the other window (rig / VFO) — N1MM "\\"; in SO2R the transmit focus stays |
| **Pause** (**F15** on a Mac) | both foci to the other window; when they are split, the transmit focus joins the entry focus |
| **Cmd+Alt+← / →** | both foci to VFO A / rig 1 or VFO B / rig 2 (N1MM Ctrl+←/→); in a digital mode with its Digital Interface |
| **Ctrl+F1 … F12** | the other window's F-key message, sent on its radio; the entry focus stays here (N1MM Ctrl+Fn) |
| **Ctrl+Enter** | the other window's next ESM step on its radio (with ESM on; a frequency in the call field still sets split) |
| **Alt+F5** | frequency, mode and call swapped between the radios (SO2R) or VFOs (SO2V); the entry focus moves to the other window |
| **Alt+F6** | SO2R: the same swap, the focus stays |
| **`** | SO2R stereo listening on / off |
| **Cmd+Shift+↓ / ↑** | the other radio / VFO to the next spot higher / lower (N1MM Ctrl+Shift+↓/↑); on the active radio's band its frequency is skipped |
| **Ctrl+Alt+Shift+↓ / ↑** | the other radio / VFO to the next multiplier spot higher / lower |
| **Ctrl+Shift+PgUp / PgDn** | the other radio / VFO one band up / down |
| **Alt+Shift+Q** | the other radio / VFO to the CQ frequency of its band |
| **Alt+PgUp / PgDn** | CW: the speed of the radio without the transmit focus (each radio keeps its own speed) |
| **Ctrl+B** | SO2R: Dueling CQs on / off |
| **Ctrl+Shift+K** | SO2R: FocusOther on / off |
| **Ctrl+Shift+L** | the `{CTRLFx}` macro on / off |
| **Ctrl+`** | the stereo / OTRSP RX macros on / off |

All of them can be remapped in "Nastavení → Klávesy" (Settings → Keys), except Ctrl+F1–F12 and Ctrl+Enter, which
follow the F-keys and Enter. macOS keeps some Control+F-key combinations for keyboard navigation (System Settings →
Keyboard → Keyboard Shortcuts → Keyboard); turn those off to use Ctrl+F1–F8. A PC keyboard's Pause key reaches a Mac
as F15. In SO2V one rig has one transmitter, so both foci always sit in the same window: Ctrl+F1–F12 make the other
VFO active for the message and come back once it has been sent when this window's call field holds a call.

- **The other radio from the band map and the call field:** **Shift+click** on a spot (or a frequency) in the band map
  tunes the other radio / VFO and puts the call into its window; `/14030` in the call field tunes the other radio in
  SO2R (VFO B of the rig in SO1V / SO2V). The focus stays where it is.
- **Rotor of the focused radio:** Alt+J / Alt+L turn the rotors of the antenna in use; when that antenna was chosen
  by the other radio on another band, the first antenna of the focused radio's band (Settings → Antennas) and its
  rotors are used.
- **Software band lockout:** in SO2R Ctrl+PgUp/PgDn of either radio skips the band the other radio is on. It is no
  substitute for a hardware lockout.
- **The caret in the inactive window** stays marked (a thin bar), so after `\` you see where typing continues.

## Radio number of a QSO

As in N1MM, every QSO keeps the radio it was logged on (`RadioNr`): in SO2R the radio of its entry window, in SO2V
the window's VFO (A = 1, B = 2), with one radio 1. QSOs from older logs and from imports without it have none. The
number goes out with the QSO to the N1MM UDP broadcast (`radionr` / `run1run2` of `contactinfo`), into the ADIF
export (`APP_N1MM_RADIO_NR`, `APP_N1MM_RUN1RUN2`), to the other stations of a multi-op network, and decides the
transmitter number of a Multi-Two Cabrillo logged on one computer (see [Import and export](import-export.md#cabrillo)).

## Nastavení → SO2R (N1MM Config → SO2R)

The options are remembered between runs ("sticky", as in N1MM).

- **Dueling CQ** (Ctrl+B): the CQ key (F1, or the ESM CQ key) goes out on one radio, and when it has been sent and
  the *Pauza Dueling CQ* (default 100 ms) is over, on the other one — alternately, starting on the radio with the entry
  focus; both radios are run radios. A call typed in either window pauses it, clearing it resumes it. It ends with
  Esc, Ctrl+B, either radio moving more than 200 Hz, a failed send, the network TX lockout, post-contest entry and
  the CQ repeat's maximum duration ("Max Repeat / Dueling CQ duration"). It never starts by itself.
- **FocusOther — fokus na druhé rádio** (Ctrl+Shift+K): while the run radio (the one that sent the last CQ)
  transmits, the entry focus moves to the other radio, so you can type the call heard there; when the run radio
  stops, the focus returns — unless an unworked call has been typed in the S&P window. **FocusOther: vždy přepnout**
  (Always Swap): every transmission moves the focus to the other radio and back, whatever was typed.
- **Makro {CTRLFx}** (Ctrl+Shift+L): off = `{CTRLF1}`…`{CTRLF12}` in the messages are ignored.
- **Makra stereo / OTRSP RX** (Ctrl+`): off = `{STEREOON}`, `{STEREOOFF}`, `{OTRSP RX}` and `{OTRSPOTHER RX}` are
  ignored (e.g. while you use only one entry window for a while).
- **Čas po vysílání / Předstih při přepnutí rádia** and **Winkeyer: rádio 2 na druhém výstupu** — see above.
- **SO2V: zápis do okna VFO B ukončí opakované CQ** (N1MM "Repeating CQ Ends With VFOB Window Entry"): typing a call
  in the VFO B window switches the CQ repeat off.

In SO2R the CQ repeat (Alt+R) stays on the radio it was switched on in, so the run radio keeps calling CQ while you
type on the S&P radio. A message sent on the other radio ends it (N1MM: "CQ-repeat is terminated when a message is
sent on the other radio") — you have started a QSO there.

## Two keyboards

N1MM's Config → SO2R → *Two Keyboards*: **Nastavení → SO2R → Dvě klávesnice** (off by default). With two entry
windows on screen, each of two keyboards drives its own window — a key typed on keyboard 1 goes to the left
window (rig 1 / VFO A), a key typed on keyboard 2 to the right one (rig 2 / VFO B), whichever window has the focus.

- **Which keyboard is which:** as in N1MM, the first keyboard you type on after starting drives window 1 and the
  next other keyboard window 2. To fix the assignment, open **Nastavení → SO2R → Dvě klávesnice: přiřazení…**: it
  lists the attached keyboards, lets you pick the one for *Okno 1* and *Okno 2*, and shows which keyboard the last
  key came from (keys are not moved between the windows while it is open). Two keyboards of the same model are told
  apart by the USB port they are plugged into.
- `\` typed on a keyboard only moves the focus to that keyboard's window; the Pause key (F15) does nothing — with
  two keyboards neither is needed to switch windows.
- Keys stay where they are while a dialog or a sheet is open, and while you type into a text field of another
  window (the cluster command line, a dialog).
- **macOS Input Monitoring:** telling the keyboards apart needs it. macOS asks when you switch the option on; if
  you refused, allow MacContestLogger in System Settings → Privacy & Security → Input Monitoring (the setup window
  has a button for it) and switch the option off and on again. Without the permission the keys simply stay with
  the focused window. The app only reads which keyboard a key came from; nothing is sent to any device.
- Keyboard remapping tools that send keys of their own (Karabiner and the like) may confuse the matching, as N1MM
  warns for AutoHotKey.

## 2BSIQ — two QSOs at once

Two band split interleaved QSOs (N1MM 2BSIQ) need nothing to switch on: with ESM on, both entry windows run their own
QSO side by side.

- Each window keeps its own ESM sequence (what has been sent in its QSO), Run / S&P state and last sent message
  (`=` repeats the window's own last message, not the one the other radio sent meanwhile).
- Typing in one window never interrupts a transmission on the other radio. AutoSend (CW) waits while the other
  radio transmits; Enter then sends the whole call as usual.
- Pressing Enter or an F-key in a window moves the transmit focus there and stops what the other radio was sending
  (N1MM "changing transmit focus stops sending"); the radio swap times, the F-key stacking and the digital TX lockout
  (Multi-TX / first wins / last wins) decide what happens when both radios want to transmit.
- A CQ repeat ends when the other radio transmits.
- The sent CW is echoed in each window's status line, so you can see where each QSO is.

N2IC's suggested setup: [two keyboards](#two-keyboards), ESM on, the stereo / OTRSP macros on, no Dueling CQs and no FocusOther, a short CQ, and the
CQ on each radio started by hand with Enter once the other radio has finished.

In digital modes each entry window can have its own Digital Interface and fldigi — see
[Digital modes → SO2V / SO2R](digital-modes.md#so2v--so2r-two-digital-interfaces).
