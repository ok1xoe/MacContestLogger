# Radio does not connect

When CAT does not connect, or connects but the radio never answers, start with two tools:

- **Test spojení** (Connection test) in the **CAT log** window (Window → CAT log). It checks step by step: the serial
  port exists, rigctld answers, the radio answers, a frequency is read, and the model rigctld reports is the one set
  in MCL. Each failed step says what to check. The test only reads and never transmits.
- The **CAT log** itself: it shows rigctld's own output (`-vvv`), every command and reply, and what to check after a
  failed connect.

The radio is set up in Settings → Hardware → **Set**, or with the **Průvodce nastavením rádia** (Radio setup guide)
on the same tab. See [Settings](settings.md#rig-options-hardware--set).

## The radio is off or its CAT is off

rigctld runs, but the radio does not answer (the test stops at **Rádio odpovídá**, The radio answers; the CAT log
shows `RPRT -5` timeouts).

- Switch the radio on; some radios answer CAT only when fully on, not in standby.
- Check the radio's CAT menu: CAT/remote on, and on Icom the CI-V address (MCL's **Icom CI-V adresa** must match
  the radio's, or stay empty for hamlib's default) and **CI-V transceive** as you need it.

## Wrong port

The test stops at **Sériový port** (Serial port), or rigctld starts and the radio stays silent.

- Use the `/dev/cu.*` port of the radio (the drop-down lists them). A port marked with `*` was set up but is not
  there now: the USB cable or the adapter is unplugged.
- No port at all: connect the USB cable; some USB-serial adapters need their driver (Silicon Labs CP210x, FTDI,
  Prolific).
- Radios with a built-in USB interface often offer **two** serial ports; CAT works on only one of them (the radio's
  manual says which, e.g. „Enhanced" vs „Standard" on Yaesu). Try the other one.

## Wrong speed or line settings

rigctld starts, but the radio does not answer or answers garbage.

- The speed must be the one set in the radio's menu (CAT RATE, CI-V baud rate). Picking the model fills the line from
  hamlib with the **highest** speed the radio supports; if the radio is set lower, choose that speed.
- Data bits, parity, stop bits and flow control come from hamlib too; change them only when the radio's manual says
  otherwise. Some interfaces need DTR or RTS on (or off) to power the level converter.

## rigctld runs for another radio

Connecting to a rigctld you started yourself (**Připojit k běžícímu**, Connect to running), MCL compares the model
rigctld reports with the one set in MCL and warns in the status line: *rigctld is set to Kenwood TS-590SG, MCL to
Yaesu FTDX-101D*. The connection test shows the same as a warning at **Model rádia** (Radio model).

- Restart rigctld with the right model (`rigctld -m <model> …`), or let the app start it: Settings → Hardware → Set →
  **Spustit rigctld** (Launch rigctld).
- **rigctld v síti** (rigctld on the network) on the Hardware tab lists the running daemons with the rig each one
  reports.

## The port is busy

Only one program may open a serial port. If WSJT-X, fldigi, flrig, another logger or another rigctld already has the
radio's port, rigctld cannot open it (the CAT log shows rigctld's error).

- Close the other program, or share the radio: run one rigctld and connect every program to it (in MCL **Připojit
  k běžícímu**, host `localhost`, port 4532; in WSJT-X the rig „Hamlib NET rigctl").
- An older rigctld left over from a crash keeps the port: MCL adopts a rigctld that already listens on its port, and
  the CAT log says so; otherwise quit it (Activity Monitor, `rigctld`).

## rigctld is missing

MCL uses hamlib's `rigctld` from `/opt/homebrew/bin`, `/usr/local/bin` or the `PATH`. Without it the radio list holds
only a few models and nothing connects. Install hamlib, e.g. `brew install hamlib`.

## A rigctld on another computer

A rigctld on another computer must listen on the network (`rigctld … -T 0.0.0.0`), and the firewall must let port
4532 in. **Prohledat lokální síť** (Search the local network) on the Hardware tab finds it.
