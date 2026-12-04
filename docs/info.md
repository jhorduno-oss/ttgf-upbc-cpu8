<!---
This file is used to generate your project datasheet. Please fill in the information below and delete any unused sections.
--->

## How it works

An **educational 8-bit CPU** designed at Universidad Politécnica de Baja California (UPBC), fitting in a single Tiny Tapeout tile with no external memory.

- **Four 8-bit registers** (R0 to R3), a **64-word x 16-bit ROM** holding four demo programs, and two flags: **Z** (zero) and **C** (carry / borrow).
- Every instruction takes **2 clock cycles**: *fetch* and *execute*.
- Instruction format: `op[15:12] rd[11:10] rs[9:8] imm[7:0]`.

| Opcode | Instruction | Effect |
|---|---|---|
| 0 | `NOP` | Does nothing |
| 1 | `LDI rd, imm` | rd = imm |
| 2 | `MOV rd, rs` | rd = rs |
| 3 | `ADD rd, rs` | rd = rd + rs (C = carry out) |
| 4 | `SUB rd, rs` | rd = rd - rs (C = borrow) |
| 5, 6, 7 | `AND`, `OR`, `XOR` | rd = rd op rs (C cleared) |
| 8 | `SHL rd` | Shift left (C = bit 7 shifted out) |
| 9 | `SHR rd` | Shift right (C = bit 0 shifted out) |
| A | `IN rd, src` | rd = `uio_in` (src 0) or the measurement counter (src 1) |
| B | `OUT rd` | Writes rd to the output register |
| C | `JMP addr` | Jump |
| D | `JZ addr` | Jump if Z = 1 |
| E | `JC addr` | Jump if C = 1 |
| F | `ADDI rd, imm` | rd = rd + imm (imm = 255 acts as decrement) |

### Programs stored in the ROM

The program is chosen with `PROG[1:0]` **at the moment of reset**:

| PROG | Program |
|---|---|
| 0 | Up-counter on `OUT` |
| 1 | Fibonacci series (restarts when it overflows 8 bits) |
| 2 | Sum of the high nibble and low nibble of `DATA` |
| 3 | Product of the high nibble and low nibble of `DATA` |

### Control inputs

| Pin | Function |
|---|---|
| `PROG[1:0]` (ui[1:0]) | Program to run (sampled on reset) |
| `RUN` (ui[2]) | 1 = free-running; 0 = single-step mode |
| `STEP` (ui[3]) | In single-step mode, each rising edge executes one instruction |
| `VIEW[1:0]` (ui[5:4]) | What `OUT` shows: 0 = program output, 1 = PC, 2 = IR[15:8], 3 = {phase, C, Z} |
| `DATA[7:0]` (uio) | Data input port used by the programs |

## How to test

1. Select a program with `PROG[1:0]`, then **reset** the design (`rst_n` low, then high).
2. With `RUN = 1` and a slow clock (for example 1 Hz to 10 kHz), watch `OUT[7:0]` on LEDs or a 7-segment display.
3. For programs 2 and 3, put a byte on `DATA[7:0]` before reset (for example `0xA7`): program 2 shows 17 and program 3 shows 70.
4. To watch the CPU work, set `RUN = 0` and `VIEW = 1` (PC), then pulse `STEP`: the PC advances one instruction per pulse.

## External hardware

None required. LEDs or a 7-segment display on `OUT`, and switches on `DATA` and the control inputs, are recommended.
