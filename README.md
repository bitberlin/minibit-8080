# minibit-8080

DIY Intel 8080A breadboard computer featuring KiCad schematics and a custom 8080 assembly toolchain.

## Project Structure

```text
minibit-8080/
├── hardware/        # KiCad project (schematic, symbols, layout)
├── images/          # Breadboard photos and oscilloscope captures
├── src/             # 8080 assembly sources and Makefile
├── .gitattributes   # Consistent LF line endings in the repository
└── .gitignore
```

## Hardware Overview (v1.1)

* **CPU:** Intel/AMD/NS 8080A (`+5 V`, `+12 V`, `-5 V`)
* **Clock Generator:** `74LS04` RC oscillator + `74LS161` divider (÷16) + `74LS138` 3-Line-to-8-Line-Decoder + `7406` open-collector level shifter for `PHI1`/`PHI2` (12 V)
* **System Controller:** AMD `P8228` (`~BUSEN` driven by `SYNC`, 10 kΩ pull-ups on `~MEMR`/`~MEMW`)
* **Bus Multiplexing:** `74LS245` + `74LS00` + `74LS04` (generates `AD0–AD7` and a centered `ALE` window during T1)
* **ROM:** `28C256` (32 KB EEPROM)
* **RAM & I/O:** Intel `P8156` (256-byte SRAM, 3 I/O ports, 14-bit timer) used for 8 LEDs and Bit-Banging UART

![minibit-8080 v1.1 breadboard proof of concept](images/minibit-8080-v1.1.jpg)

![Oscilloscope capture of PHI1, PHI2 and Clock](images/scope-clocks-v1.1.jpg)

*Trace legend: CH1 (Yellow) = `PHI1`, CH2 (Cyan) = `PHI2` (\~1.13 MHz; non overlapping and `PHI1` well above 9 Volts), CH3 (Magenta) = `Clock at Pin 4 from U2` (\~ 17.2 MHz).*

### Memory Map (v1.1)

| Address Range | Device | Description |
|---|---|---|
| `0x0000 – 0x7FFF` | `28C256` | Boot EEPROM (`~CS = A15`) |
| `0x8000 – 0x80FF` | `P8156` | Internal 256-byte SRAM (`CE = A15`, `IO/~M = A14`) |
| `0xC000 – 0xC005` | `P8156` | Command/Status, Port A/B/C, and Timer registers |

---

## Build Process (8080 Assembly)

The firmware is assembled on Linux or WSL2 (Debian) using the **[`zmac`](https://github.com/gp48k/zmac)** cross-assembler in native Intel 8080 mode (`-8`).

### 1. One-Time Prerequisites

```bash
sudo apt update && sudo apt install build-essential bison
git clone [https://github.com/gp48k/zmac.git](https://github.com/gp48k/zmac.git)
cd zmac/src
make
sudo cp zmac /usr/local/bin/
```

### 2. Build Firmware

```bash
cd src
make
```

To clean build artifacts:

```bash
make clean
```

### 3. Generated Output Files

* **`counter.cim`** – Counter on Port A
* **`minibit-mon.cim`** – POST, Boot LED-Chaser & Wozmon-Style Hex Monitor
* **`*.hex`** in `src/zout/` – Intel HEX format
* **`*.cim`** in `src/zout/` – Raw binary image starting at `0x0000` (copied to src)
* **`*.lst`** in `src/zout/` – Assembly listing with addresses, opcodes, and 8080 clock cycle counts

Expected output for `counter.asm` (31 bytes):

```text
00000000  31 00 81 3e 01 32 00 c0  06 00 78 32 01 c0 04 cd  |1..>.2....x2....|
00000010  15 00 c3 0a 00 11 ff ff  1b 7a b3 c2 18 00 c9     |.........z.....|
```

Flash either `counter` or `minibit-mon` to the EEPROM.

---

## Flashing the EEPROM (TL866II Plus / Xgpro)

1. Select the target device **`AT28C256`** in **Xgpro**.
2. Click **Load** and choose either:
   * `src/counter.cim` with *File Format: Binary* at buffer address `0x0000` **or**
   * `src/zout/counter.hex` with *File Format: Intel HEX*.
3. Leave unused memory filled with `0xFF` and click **Program**.

---

## Wozmon-Style Hex Monitor (Bit-Bang Serial on Port B & C)

Connect `RXD` (`PB0` on `U7`) to `TXD`, `TXD` (`PC0` on `U7`) to `RXD`, and `GND` to `GND` on your serial adapter (e.g. FT232). Make sure logic levels are set to **5 V** — **never connect VCC!**

Set your terminal program to **2400 baud, 8N1**.

| Command | Description |
|---|---|
| `ADDR` | Examine byte at `ADDR` (sets examine & store pointer) |
| `ADDR1.ADDR2` | Hex dump from `ADDR1` through `ADDR2` (8 bytes/line) |
| `.ADDR2` | Continue hex dump from last address through `ADDR2` |
| `ADDR: B1 B2 ...` | Write hex bytes starting at `ADDR` |
| `: B1 B2 ...` | Continue writing from last store address |
| `ADDR R` / `R` | `CALL` code at `ADDR` (`RET` returns cleanly to monitor) |

*(Input controls: `Backspace` deletes last character, `ESC` cancels the current line.)*

---

## Diagnostic 3-State LED Logic Probes

To monitor the 8-bit `PA0–PA7` output (and bus signals during debugging) without loading the TTL/NMOS outputs, I built a set of compact discrete 3-state logic probes. Each probe is free-form (dead-bug) soldered, potted in hot glue for insulation and strain relief, and terminated with two color-coded pins at the base so it plugs straight into the breadboard's `+5 V` and `GND` power rails.

<img src="images/3-state-led-probe.jpg" alt="DIY free-form soldered 3-state LED logic probe potted in hot glue" width="280">

* **Transistor:** `BC172C` NPN (high gain, $h_{FE} \approx 420\text{–}800$) wired as an emitter follower (Collector to `+5 V`)
* **Input Biasing:** Voltage divider at the Base (`+5 V` to Base, Base to `GND`), with the flying probe lead connected directly to the Base:
  * **Red / Yellow / Green LEDs:** `100 kΩ` / `100 kΩ` (~2.5 V midpoint, ~50 kΩ input impedance)
  * **Blue / White LEDs:** `50 kΩ` upper / `100 kΩ` lower (~3.3 V midpoint) to compensate for their higher forward voltage ($V_F$) so they also glow dimly in Hi-Z
* **Output Stage:** Emitter → LED → `330 Ω` current-limiting resistor → `GND`

| Input State | Base Voltage | LED Behavior |
|---|---|---|
| **LOW** (`0 V`) | `0 V` | Off |
| **Hi-Z / Floating** | `~2.5 V` (`~3.3 V` for Blue/White) | Dimly lit |
| **HIGH** (`+5 V`) | `+5 V` | Bright |

> **Note:** Intended for 5 V logic levels only—do not probe the `+12 V` clock rails or `-5 V` bias rail directly without adding a series protection resistor to the base lead.

---

## Planned Upgrades (v2+)

* Replacing discrete glue logic and address decoding with an `ATF16V8CZ-15PU` (GAL16V8)
* Adding external 32 KB SRAM (`MT5C2568-20`)
* Serial interface using a `PC16550CN` (`NS16550AFN`) with a `1.8432 MHz` crystal and FT232 (5 V)
* Clock generation with a quartz crytal
* Integration of `P8253` (PIT) and `P8259A` (PIC)
