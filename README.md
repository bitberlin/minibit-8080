# minibit-8080

DIY Intel 8080A breadboard computer featuring KiCad schematics and a custom 8080 assembly toolchain.

## Project Structure

```text
minibit-8080/
├── hardware/        # KiCad project (schematic, symbols, layout)
├── src/             # 8080 assembly sources and Makefile
├── .gitattributes   # Consistent LF line endings in the repository
└── .gitignore
```

## Hardware Overview (v1)

* **CPU:** Intel/AMD/NS 8080A (`+5 V`, `+12 V`, `-5 V`)
* **Clock Generator:** `74LS04` RC oscillator + `74LS161` divider (÷16) + `7406` open-collector level shifter for `PHI1`/`PHI2` (12 V)
* **System Controller:** AMD `P8228` (`~BUSEN` driven by `SYNC`, 10 kΩ pull-ups on `~MEMR`/`~MEMW`)
* **Bus Multiplexing:** `74LS245` + `74LS00` + `74LS04` (generates `AD0–AD7` and a centered `ALE` window during T1)
* **ROM:** `28C256` (32 KB EEPROM)
* **RAM & I/O:** Intel `P8156` (256-byte SRAM, 3 I/O ports, 14-bit timer)

### Memory Map (v1)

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

### 3. Generated Output Files (`src/zout/`)

* **`counter.hex`** – Intel HEX format (ready for direct import into Xgpro)
* **`counter.bin`** – Raw binary image starting at `0x0000` (copy of `counter.cim`)
* **`counter.lst`** – Assembly listing with addresses, opcodes, and 8080 clock cycle counts

Verify the binary image:

```bash
hexdump -C zout/counter.bin
```

Expected output for `counter.asm` (31 bytes):

```text
00000000  31 00 81 3e 01 32 00 c0  06 00 78 32 01 c0 04 cd  |1..>.2....x2....|
00000010  15 00 c3 0a 00 11 ff ff  1b 7a b3 c2 18 00 c9     |.........z.....|
```

---

## Flashing the EEPROM (TL866II Plus / Xgpro)

1. Select the target device **`AT28C256`** in **Xgpro**.
2. Click **Load** and choose either:
   * `src/zout/counter.hex` with *File Format: Intel HEX*, **or**
   * `src/zout/counter.bin` with *File Format: Binary* at buffer address `0x0000`.
3. Leave unused memory filled with `0xFF` and click **Program**.

---

## Known Issues (v1)

* **Brief `PHI1` / `PHI2` Clock Overlap (`tD1 < 0`):** On the `74LS161` counter rollover (`15 → 0`), `PHI1` (falling) and `PHI2` (rising) briefly overlap by ~20–30 ns, crossing at around 8–9 V instead of meeting the 8080A datasheet requirement of `tD1 >= 0 ns`.
  * **Root Cause:** `PHI1` passes through two open-collector `7406` inverter stages (`U4A` with a 1 kΩ pull-up `R2`, followed by `U4B`), whereas `PHI2` only passes through a single `7406` stage (`U4C`).
  * **Impact:** Causes short shoot-through current spikes, visible ringing on the clock transitions, and slightly elevated CPU heat dissipation. The system runs stably at ~641 kHz, but this is out of spec.
  * **Planned Fix (v2):** Decode `PHI1` directly from counter state 14 (or 13) using a `74LS138` feeding `U4B` (removing `U4A` and `R2`), guaranteeing a synchronous, non-overlapping dead time (`tD1`) of at least one full master clock period.

---

## Planned Upgrades (v2+)

* Non-overlapping `PHI1`/`PHI2` dead time (`tD1`) via `74LS138`
* Replacing discrete glue logic and address decoding with an `ATF16V8CZ-15PU` (GAL16V8)
* Adding external 32 KB SRAM (`MT5C2568-20`)
* Serial interface using a `PC16550CN` (`NS16550AFN`) with a `1.8432 MHz` crystal and FT232 (5 V)
* Integration of `P8253` (PIT) and `P8259A` (PIC)
