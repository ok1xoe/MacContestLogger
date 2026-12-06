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
| **Demo band (no radio)** | A band generated in software: a noise floor with carriers on a grid, some keyed on and off. Needs no radio, no sound card and no network; useful to try the display, its options and the tuning, and for screenshots. |

Whatever the source, the same pipeline draws it: the decaying line, the noise floor and the signal threshold, signal
detection and markers, zoom, the waterfall palette, the spots from the cluster, and tuning by click.

A source that is not the receiver audio carries frequencies on the band, so the display marks the rig's receive
frequency (yellow line) and the transmit frequency of a split (red line) in every mode, and shows the whole span the
source covers; the zoom (**−** / **+**) narrows it around the receive frequency.

The window shows the source's own problems in the line above the panes: a source that cannot start, or that loses
its connection, is named there in red, and the window stays open.

### Span of the demo band

For a source that can change its span (today the demo band), the options offer **Source span** (50 kHz … 5 MHz). The
band is centred on the rig's receive frequency; without a frequency from the rig it sits on 14.100 MHz.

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
