# minibit-8080

DIY Intel 8080A breadboard computer featuring KiCad schematics, programmable glue logic (`ATF16V8CZ`), and a reproducible 8080 assembly toolchain.

> **Branch note:** This branch tracks the **v2** redesign (GAL glue logic, 28 KB SRAM, 16550 UART, and non-overlapping clock fix). For the original discrete-logic proof of concept, see tag [`v1.0`](../../tree/v1.0).

![minibit-8080 v1.1 breadboard proof of concept](images/minibit-8080-v1.1.jpg)
![minibit-8080 v1 breadboard proof of concept](images/minibit-8080.jpg)

## Project Structure

```text
minibit-8080/
├── hardware/        # KiCad project (schematic, custom symbols, layout)
├── images/          # Breadboard photos, probes, and oscilloscope captures
├── pld/             # ATF16V8CZ-15PU source (.pld) and GALasm Makefile
├── src/             # 8080 assembly sources and zmac Makefile
├── LICENSE          # MIT License
├── .gitattributes   # Consistent LF line endings in the repository
└── .gitignore
```

## Hardware Overview (v2)

- **CPU:** Intel/AMD/NS 8080A (`+5 V`, `+12 V`, `-5 V`)
- **Clock Generator:** `74LS04` RC oscillator + `74LS161` ÷16 counter + `74LS138` 3-to-8 decoder (non-overlapping `PHI1`/`PHI2` with guaranteed dead-time) + `7406` open-collector level shifters (`+12 V`)
- **System Controller:** AMD `P8228` (`~BUSEN` driven by `SYNC`; `10 kΩ` pull-ups on `~MEMR`, `~MEMW`, `~I/OR`, `~I/OW`)
- **Glue Logic & Address Decoding:** Atmel/Microchip `ATF16V8CZ-15PU` SPLD (generates `~STSTB`, `~OE_245`, `ALE_8156`, `CE_8156`, `~CE_SRAM`, and `~CS_UART`)
- **Bus Multiplexing:** `74LS245` (multiplexes `A0–A7` onto `AD0–AD7` for the `P8156` during T1, controlled by `~OE_245`)
- **ROM:** `28C256` (32 KB parallel EEPROM)
- **RAM:** `HM62256BLP` (32 KB CMOS SRAM, 28 KB mapped)
- **Parallel I/O & Timer:** Intel `P8156` (256-byte SRAM, 3 I/O ports, 14-bit timer)
- **Serial I/O (UART):** `PC16550D` (`16550`) with `1.8432 MHz` crystal oscillator and 3-pin FT232 TTL serial header (`TXD`, `RXD`, `GND`)

### Memory & I/O Map (v2)

| Space | Address Range | Size | Device | Selection / Notes |
|---|---|---|---|---|
| Memory | `0x0000 – 0x7FFF` | 32 KB | `28C256` | Boot EEPROM (`~CS = A15` directly, `~WE` tied to `+5 V`) |
| Memory | `0x8000 – 0xEFFF` | 28 KB | `HM62256` | Main SRAM (`~CE_SRAM` from GAL) |
| Memory | `0xF000 – 0xF7FF` | 2 KB window (256 B) | `P8156` | Internal SRAM (`CE_8156` from GAL, `IO/~M = A11 = 0`) |
| Memory | `0xF800 – 0xFFFF` | 2 KB window | `P8156` | I/O & Timer registers (`CE_8156` from GAL, `IO/~M = A11 = 1`) |
| I/O | `0x00 – 0x07` | 8 ports | `16550` | UART registers (`~CS_UART` from GAL, `~I/OR`, `~I/OW`) |

## Clock Architecture & v1 Overlap Fix

In **v1**, `PHI1` was derived from the `74LS161` `RCO` output (state 15) through two `7406` inverter stages while `PHI2` went through a single stage, causing a slight phase overlap (`tD1 < 0`) at the `PHI1↓ → PHI2↑` transition:

![v1 oscilloscope capture of PHI1, PHI2, and SYNC at 643 kHz](images/scope-clocks.jpg)

*v1 reference capture: CH1 (Yellow) = `PHI1`, CH2 (Cyan) = `PHI2` (~643 kHz), CH3 (Magenta) = `SYNC` (overlaid HIGH/LOW states due to triggering on every `PHI2` rising edge).*

In **v1.1**, a `74LS138` decodes counter state `13` (`O5`) for `PHI1`, so both `PHI1` and `PHI2` pass through a single `7406` inverter stage with two full master clock cycles of guaranteed dead-time before `PHI2` rises:

| `74LS161` State | `PHI2` (`~Q3`) | `PHI1` (`~O5`) | `RCO` (`~STSTB`) | Function |
|---|---|---|---|---|
| `0 – 7` | **HIGH** | LOW | LOW | Active `PHI2` phase |
| `8 – 12` | LOW | LOW | LOW | Inter-phase pause |
| `13` | LOW | **HIGH** | LOW | Active `PHI1` pulse |
| `14` | LOW | LOW | LOW | Non-overlapping dead-time |
| `15` | LOW | LOW | **HIGH** | Dead-time + `8228` status latch (`~STSTB` during T1) |

![Oscilloscope capture of PHI1, PHI2 and Clock](images/scope-clocks-v1.1.jpg)

*Trace legend: CH1 (Yellow) = `PHI1`, CH2 (Cyan) = `PHI2` (\~1.13 MHz; non overlapping and `PHI1` well above 9 Volts), CH3 (Magenta) = `Clock at Pin 4 from U2` (\~ 17.2 MHz).*

## Toolchain & Build

### 1. Glue Logic (`ATF16V8CZ-15PU`)

Requires [`GALasm`](https://github.com/daveho/GALasm) in your `PATH`:

```bash
cd pld
make
```

This generates `pld/minibit-8080.jed` (2194 fuses). When programming with a TL866II Plus / Xgpro:
- Select exact device **`ATF16V8CZ @DIP20`** (not `GAL16V8` or `ATF16V8B`).
- Disable **`LOCK Bit`** (Security Fuse) so the chip remains readable and verifiable.

### 2. Firmware (8080 Assembly)

Requires [`zmac`](http://48k.ca/zmac.html) in your `PATH`:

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

- **Transistor:** `BC172C` NPN (high gain, $h_{FE} \approx 420\text{–}800$) wired as an emitter follower (Collector to `+5 V`)
- **Input Biasing:** Voltage divider at the Base (`+5 V` to Base, Base to `GND`), with the flying probe lead connected directly to the Base:
  - **Red / Yellow / Green LEDs:** `100 kΩ` / `100 kΩ` (~2.5 V midpoint, ~50 kΩ input impedance)
  - **Blue / White LEDs:** `50 kΩ` upper / `100 kΩ` lower (~3.3 V midpoint) to compensate for their higher forward voltage ($V_F$) so they also glow dimly in Hi-Z
- **Output Stage:** Emitter → LED → `330 Ω` current-limiting resistor → `GND`

| Input State | Base Voltage | LED Behavior |
|---|---|---|
| **LOW** (`0 V`) | `0 V` | Off |
| **Hi-Z / Floating** | `~2.5 V` (`~3.3 V` for Blue/White) | Dimly lit |
| **HIGH** (`+5 V`) | `+5 V` | Bright |

> **Note:** Intended for 5 V logic levels only—do not probe the `+12 V` clock rails or `-5 V` bias rail directly without adding a series protection resistor to the base lead.

## Planned Upgrades (v2+)

* Replacing discrete glue logic and address decoding with an `ATF16V8CZ-15PU` (GAL16V8)
* Adding external 32 KB SRAM (`MT5C2568-20`)
* Serial interface using a `PC16550CN` (`NS16550AFN`) with a `1.8432 MHz` crystal and FT232 (5 V)
* Clock generation with a quartz crytal
* Integration of `P8253` (PIT) and `P8259A` (PIC)

## License

This project is licensed under the MIT License—see the [LICENSE](LICENSE) file for details.
