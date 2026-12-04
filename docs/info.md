<!---
This file is used to generate your project datasheet. Please fill in the information below and delete any unused sections.
--->

## How it works

An **educational 8-bit CPU** designed at Universidad Politécnica de Baja California (UPBC), fitting in a single Tiny Tapeout tile with no external memory. It can also **measure itself**: a ring oscillator on the same die is counted by the CPU.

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
| A | `IN rd, src` | rd = `uio_in` (src 0), meter low byte (1), meter high byte (2); src 3 starts a measurement |
| B | `OUT rd` | Writes rd to the output register |
| C | `JMP addr` | Jump |
| D | `JZ addr` | Jump if Z = 1 |
| E | `JC addr` | Jump if C = 1 |
| F | `ADDI rd, imm` | rd = rd + imm (imm = 255 acts as decrement) |

### Programs stored in the ROM

The program is chosen with `PROG[2:0]` (ui[1:0] and ui[6]) **at the moment of reset**. Values 6 and 7 repeat programs 4 and 5.

| PROG | Program |
|---|---|
| 0 | Up-counter on `OUT` |
| 1 | Fibonacci series (restarts when it overflows 8 bits) |
| 2 | Sum of the high nibble and low nibble of `DATA` |
| 3 | Product of the high nibble and low nibble of `DATA` |
| 4 | Ring-oscillator self-measurement, **high byte** of the edge count on `OUT` |
| 5 | Ring-oscillator self-measurement, **low byte** of the edge count on `OUT` |

### Control inputs

| Pin | Function |
|---|---|
| `PROG[1:0]` (ui[1:0]), `PROG2` (ui[6]) | Program to run (sampled on reset) |
| `RUN` (ui[2]) | 1 = free-running; 0 = single-step mode |
| `STEP` (ui[3]) | In single-step mode, each rising edge executes one instruction |
| `VIEW[1:0]` (ui[5:4]) | What `OUT` shows: 0 = program output, 1 = PC, 2 = IR[15:8], 3 = {phase, C, Z} |
| `DATA[7:0]` (uio) | Data input port used by the programs |

### Self-measurement

`IN rd,3` starts a measurement: a 31-stage ring oscillator (one NAND for enable plus 30 inverters) runs for **exactly one clock period** and a 16-bit ripple counter counts its edges. The result is ready 3 clocks later and is read with `IN rd,1` (low byte) and `IN rd,2` (high byte). The count is roughly `f_ring / f_clk`, so it changes with clock frequency, temperature and supply voltage. Programs 4 and 5 loop on this and show one byte on `OUT`. Use a slow clock (about 1 kHz to 100 kHz) so the count fits in 16 bits, and use program 5 for faster clocks where the high byte stays 0.

## How to test

1. Select a program with `PROG[1:0]`, then **reset** the design (`rst_n` low, then high).
2. With `RUN = 1` and a slow clock (for example 1 Hz to 10 kHz), watch `OUT[7:0]` on LEDs or a 7-segment display.
3. For programs 2 and 3, put a byte on `DATA[7:0]` before reset (for example `0xA7`): program 2 shows 17 and program 3 shows 70.
4. For the self-measurement, select program 4 or 5, reset, and read `OUT`. Together the two bytes give the number of ring-oscillator edges in one clock period. Change the clock frequency and watch the count scale inversely.
5. To watch the CPU work, set `RUN = 0` and `VIEW = 1` (PC), then pulse `STEP`: the PC advances one instruction per pulse.

## External hardware

None required. LEDs or a 7-segment display on `OUT`, and switches on `DATA` and the control inputs, are recommended.
