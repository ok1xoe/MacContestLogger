# Spectrum display and spectrum sources

The spectrum display is the window opened by **Okno → Vodopád** (Window → Waterfall): a spectrum pane on top and a
waterfall below it. Its panes, mouse actions, signal markers, spots and options are described in
[Waterfall and receiver audio](waterfall.md). This page describes where the lines of the display come from.

## Sources

The display draws lines of levels (dB per bin, each bin on a frequency). **Options → Source and network → Spectrum
source** picks where they come from:

| Source | What it is |
|---|---|
| **Receiver audio** | The 0–3 kHz FFT of the receiver's audio input (the default). |
| **External over UDP** | Wide spectrum sent by another program in N1MM's spectrum format (CW Skimmer, an SDR program, another logger). |
| **Icom scope over CI-V** | The spectrum scope of an IC-7300, IC-7610 or IC-785x, read over a CI-V serial port of its own (see below). |
| **Flex SmartSDR (panadapter)** | The panadapter of a FlexRadio on the network (see [below](#flex-smartsdr-panadapter)). |
| **Airspy HF+ over SpyServer** | The FFT lines of a SpyServer (Airspy's streaming server for the Airspy HF+ and the other Airspy and RTL-SDR devices) over TCP. See [SpyServer](#spyserver). |
| **Demo band (no radio)** | A band generated in software: a noise floor with carriers on a grid, some keyed on and off. Needs no radio, no sound card and no network; useful to try the display, its options and the tuning, and for screenshots. |

Whatever the source, the same pipeline draws it: the decaying line, the noise floor and the signal threshold, signal
detection and markers, zoom, the waterfall palette, the spots from the cluster, and tuning by click.

A source that is not the receiver audio carries frequencies on the band, so the display marks the rig's receive
frequency (yellow line) and the transmit frequency of a split (red line) in every mode, and shows the whole span the
source covers; the zoom (**−** / **+**) narrows it around the receive frequency.

The window shows the source's own problems in the line above the panes: a source that cannot start, or that loses
its connection, is named there in red, and the window stays open.

### Flex SmartSDR panadapter

Pick **Flex SmartSDR (panadapter)** and enter the radio's address in **Flex radio address** (`192.168.1.50`, or
`host:port` when the command port is not the usual 4992). MCL then

1. opens the radio's TCP command channel and registers itself as a client (`client gui`);
2. opens a UDP socket on a free port and tells the radio about it (`client udpport`);
3. subscribes to panadapter status (`sub pan all`) and creates a panadapter (`display panafall create …`) centred on
   the rig's receive frequency with the span of **Source span**, then sets its size and level range
   (`display panafall set …`);
4. reads the panadapter's FFT data from the UDP stream (VITA-49 packets) and puts the lines of one frame, which the
   radio may split over several datagrams, back together. A line that lost a datagram on the way is dropped, not
   shown half; the next complete one replaces it.

The panadapter follows the rig: when the receive frequency leaves the middle half of the span, the centre is set to
it again, and a changed **Source span** is sent to the radio. The window shows the lines with the same display,
markers, spots and tuning as every other source; a click tunes the rig through MCL's CAT path (the radio's own
panadapter is not tuned). Closing the window or picking another source removes the panadapter and closes both
connections. A refused command, a lost connection or a radio that removed the panadapter is named in red in the
line above the panes.

Notes:

- The radio must be reachable on the network and the UDP port MCL opens must not be blocked by a firewall.
- The levels are the radio's own rendering: the radio sends each bin as a pixel row of its panadapter, which MCL
  maps linearly onto the level range it asked for (−130 … −50 dBm, 700 rows). Absolute dBm are therefore
  approximate; relative levels, signals and the noise floor are right.
- Nothing is transmitted on the air. SmartSDR version 3 or newer is expected (several GUI clients at once).

### Span of a source

For a source that can change its span (the demo band, the Flex panadapter and SpyServer; the Icom scope uses the span set on the radio), the options offer **Source span** (50 kHz … 5 MHz). The
band is centred on the rig's receive frequency; without a frequency from the rig it sits on 14.100 MHz. The widest span a Flex radio accepts depends on its model.

## Icom scope over CI-V

The IC-7300, IC-7610 and IC-785x send the picture of their spectrum scope over CI-V: command `27 00` carries one
line, split into numbered frames (the first describes the line — centre mode with the centre frequency and half
span, or fixed mode with the lower and upper edge, and an out-of-range flag — the others carry the waveform, one
byte 0…160 per point), after the scope and its data output have been switched on with `27 10 01` and `27 11 01`.
MCL decodes these frames and shows the line in the display like any other band source: the radio's span and mode
are used as they are, so the span is set on the radio (the display's *Source span* is not offered).

**Its own serial port.** `rigctld` owns the CAT port and the rig commands MCL uses do not expose the scope, so
this source opens a second CI-V connection. It must be a port `rigctld` does not use:

- IC-7610 and IC-785x have two USB serial ports; give CAT one and the scope the other (set that port's *CI-V USB
  Port* / baud rate in the radio's menu accordingly).
- The IC-7300 has a single USB serial port. If `rigctld` uses it, the scope needs the REMOTE jack with a CI-V level
  converter on a second serial port, or the scope cannot be read by MCL at the same time as CAT.

In **Options → Source and network**, after picking *Icom scope over CI-V*:

- **Scope serial port**: the port (the **Ports** menu lists the ports found; the field takes any path). Without one
  the source does not start and says so in the line above the panes.
- **Scope port speed (baud)**: default 115200; it must match the radio's setting for that port.
- **Radio CI-V address (hex)**: `94` IC-7300, `98` IC-7610, `8E` IC-7850 / IC-7851 (the **Radio preset** menu fills the
  address and 115200 baud); change it if the radio's *CI-V Address* was changed. Only the main scope is read.

Changing the port, speed or address restarts the connection. Starting the source switches the radio's scope on and its
data output on; picking another source or closing the window switches the data output off and closes the port.

What the display shows: the levels are the radio's display heights (0…160), mapped to 0.5 dB per unit, so signal
heights are relative (the noise floor and the threshold work as for every source) and not calibrated dB. The
waterfall and the signal markers work on them as on any band source. A line that arrives with a frame missing is
dropped and the last good line stays; in fixed mode with the dial outside the edges the radio sends no waveform and the
line above the panes says so. If the cable is pulled or the port fails, the source stops and shows the reason; pick
the source again (or reopen the window) to restart it.

Not verified against a radio: the frame layout follows the radios' CI-V documentation and was tested on
synthetic and hand-assembled frames only. Open points are the exact scope on/off and span behaviour of each model,
the default speed and CI-V address of a particular unit, and how fast lines arrive over a real link.

## SpyServer

Pick **Airspy HF+ over SpyServer** as the source and enter the server's **host** and **port** (5555 by default) in
the same section of the options. The window must be open: the connection is made when the source is picked and the
window is open, and closed with the window or when another source is picked. Changing the host or the port moves a
running session to the new address. The connection is made on a lane of its own, so the window never waits for
it; a refused connection, a server that is busy or has no device, a server speaking another protocol version and a
connection that goes silent are named in the line above the panes. With `MCL_INERT_NETWORK=1` no connection is made.

- **Where the FFT comes from.** The server computes the FFT; MCL asks for its 8-bit FFT stream with 1024 bins per
  line and decodes the bytes to dB. The server's stream mode that carries the FFT also carries a small IQ stream;
  MCL reads and drops it. MCL does not compute an FFT of its own from IQ.
- **Window and span.** The server's FFT window is the device's bandwidth halved any number of times (660 kHz,
  330 kHz, 165 kHz, … for an Airspy HF+). The source asks for the narrowest window that covers **Source span** (a span
  wider than the device offers shows the whole bandwidth) and puts the 1024 bins on the band around the rig's receive
  frequency.
- **Following the rig.** The window is moved when the receive frequency leaves the middle half of the window, and at
  most eight times a second; a change of the span moves it at once. The first lines after a move may still be of
  the old window, so the display clears its history on a move.
- **Control.** MCL never changes the device's gain and sets only its own FFT window. When the server has another
  client with control of the device, the window can slide only inside what the device receives; the source keeps it
  there.
- **Levels.** The bytes are mapped linearly onto 140 dB below the device's full scale; the levels are not
  calibrated, the display uses the shape and the noise floor.
- **Frame rate.** Set by the server's operator (15 lines a second by default); the display measures it.

## Display options of the source-independent part

- **Hold peaks (orange line)**: the highest level of every bin is kept as a line over the spectrum until it is
  cleared with **Clear peaks** (or until the source, the number of bins or, with *Clear the spectrum while tuning*,
  the frequency changes). The decaying (blue) line still falls with the **Signal decay speed**.
- **Reference level**, **threshold** and **dB range**: the mouse wheel over the spectrum (see
  [Mouse](waterfall.md#mouse)).
- The colour palette of the waterfall is the same for every source.

## Tuning and spots

A click on the spectrum or the waterfall tunes the rig through MCL's normal CAT path (the same as for the receiver
audio; with *Snap to signal* on, onto the centre of the nearest signal within ±2 kHz). Spots from the cluster and
local spots in the shown range are drawn at their frequency; a click on a call goes to the spot. Nothing in the
window transmits.

## Adding a source (for developers)

A source implements the `SpectrumSource` protocol in `MCLCore`:

- `latestFrame(tuning:)` returns the newest line (`SpectrumFrame`: start frequency, bin step in Hz, levels in dB)
  with a serial that grows with every new line, and `waterfallRows()` the recent lines normalised to 0…1;
- `secondsPerFrame` is the time between lines (the refresh rate is its reciprocal);
- `start()` / `stop()` open and close what the source needs (a connection, a port); `start()` may throw and
  `lastError` reports a later failure;
- `supportsSpan` and `configure(spanHz:)` for sources whose span can be asked for.

It is then added to the `SpectrumSourceRegistry` with a `SpectrumSourceDescriptor` (the id stored in the options, the
name in the picker, and a factory). The display, its options and the tests that use the demo band work on it
without further changes. A source must be testable without hardware: give it its transport as a port and use a fake
one in tests, as the demo band takes its clock as a parameter.
