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
| **Airspy HF+ over SpyServer** | The FFT lines of a SpyServer (Airspy's streaming server for the Airspy HF+ and the other Airspy and RTL-SDR devices) over TCP. See [SpyServer](#spyserver). |
| **Demo band (no radio)** | A band generated in software: a noise floor with carriers on a grid, some keyed on and off. Needs no radio, no sound card and no network; useful to try the display, its options and the tuning, and for screenshots. |

Whatever the source, the same pipeline draws it: the decaying line, the noise floor and the signal threshold, signal
detection and markers, zoom, the waterfall palette, the spots from the cluster, and tuning by click.

A source that is not the receiver audio carries frequencies on the band, so the display marks the rig's receive
frequency (yellow line) and the transmit frequency of a split (red line) in every mode, and shows the whole span the
source covers; the zoom (**−** / **+**) narrows it around the receive frequency.

The window shows the source's own problems in the line above the panes: a source that cannot start, or that loses
its connection, is named there in red, and the window stays open.

### Span of a source

For a source that can change its span (the demo band and SpyServer), the options offer **Source span** (50 kHz …
5 MHz). The band is centred on the rig's receive frequency; without a frequency from the rig it sits on 14.100 MHz.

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
