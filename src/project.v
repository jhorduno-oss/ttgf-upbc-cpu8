/*
 * UPBC 8-bit CPU for Tiny Tapeout (GlobalFoundries)
 * SPDX-License-Identifier: Apache-2.0
 *
 * Architecture: four 8-bit registers (R0..R3), 64-word x 16-bit ROM,
 * 2-phase cycle (fetch / execute). Flags: Z (zero) and C (carry/borrow).
 *
 * ui_in inputs:
 *   [1:0],[6] program select PROG[2:0] (sampled at reset): 0..3 demos,
 *             4 = ring-oscillator count (high byte), 5 = count (low byte)
 *   [2] run (1=free-running, 0=single-step)
 *   [3] step (rising edge = one instruction in single-step mode)
 *   [5:4] uo_out view: 00=OUT register, 01=PC, 10=IR[15:8], 11={phase,C,Z}
 * uio_in: data input port for the programs (IN instruction).
 *
 * Self-measurement: IN rd,3 starts a measurement. A ring oscillator runs for
 * exactly one clock period and a ripple counter counts its edges. The 16-bit
 * result is read with IN rd,1 (low byte) and IN rd,2 (high byte).
 */

`default_nettype none

// Timescale only for Icarus RTL simulation. Declaring it for every tool breaks the
// linter, because the PDK cell models in the GDS flow have no timescale.
`ifdef __ICARUS__
`timescale 1ns / 1ps
`endif

module tt_um_upbc_cpu8 (
    input  wire [7:0] ui_in,    // Dedicated inputs
    output wire [7:0] uo_out,   // Dedicated outputs
    input  wire [7:0] uio_in,   // IOs: Input path
    output wire [7:0] uio_out,  // IOs: Output path
    output wire [7:0] uio_oe,   // IOs: Enable path (active high: 0=input, 1=output)
    input  wire       ena,      // always 1 when the design is powered
    input  wire       clk,      // clock
    input  wire       rst_n     // reset_n - low to reset
);

  wire [2:0] prog_sel = {ui_in[6], ui_in[1:0]};
  wire       run      = ui_in[2];
  wire       step_in  = ui_in[3];
  wire [1:0] view     = ui_in[5:4];

  wire [5:0]  pc;
  wire [15:0] ir;
  wire [7:0]  out_reg;
  wire        z, c, phase;
  wire [15:0] rom_word;
  wire [5:0]  start_pc;
  wire        meas_go;
  wire [7:0]  meas_lo, meas_hi;

  // Ring-oscillator frequency meter (started by the IN rd,3 instruction)
  upbc_meas meter (
      .clk(clk), .rst_n(rst_n), .go(meas_go), .lo(meas_lo), .hi(meas_hi)
  );

  upbc_cpu8_rom rom (
      .addr(pc), .sel(prog_sel), .data(rom_word), .start_pc(start_pc)
  );

  upbc_cpu8_core core (
      .clk(clk), .rst_n(rst_n), .run(run), .step(step_in),
      .start_pc(start_pc), .in_port(uio_in),
      .meas_lo(meas_lo), .meas_hi(meas_hi), .meas_go(meas_go),
      .rom_word(rom_word),
      .pc(pc), .ir(ir), .out_reg(out_reg), .z(z), .c(c), .phase(phase)
  );

  wire [7:0] uo_mux = (view == 2'd0) ? out_reg :
                      (view == 2'd1) ? {2'b00, pc} :
                      (view == 2'd2) ? ir[15:8] :
                                       {5'b00000, phase, c, z};

  assign uo_out  = uo_mux;
  assign uio_out = 8'd0;
  assign uio_oe  = 8'd0;   // uio pins are data inputs

  wire _unused = &{ena, ui_in[7], 1'b0};

endmodule

// ---------------------------------------------------------------------------
// CPU core
// ---------------------------------------------------------------------------
module upbc_cpu8_core (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        run,
    input  wire        step,
    input  wire [5:0]  start_pc,
    input  wire [7:0]  in_port,
    input  wire [7:0]  meas_lo,
    input  wire [7:0]  meas_hi,
    output wire        meas_go,
    input  wire [15:0] rom_word,
    output reg  [5:0]  pc,
    output reg  [15:0] ir,
    output reg  [7:0]  out_reg,
    output reg         z,
    output reg         c,
    output reg         phase      // 0 = fetch, 1 = execute
);

  reg [7:0] rf [0:3];

  // Synchronized rising-edge detector for step
  reg [2:0] st_sync;
  always @(posedge clk) begin
    if (!rst_n) st_sync <= 3'b000;
    else        st_sync <= {st_sync[1:0], step};
  end
  wire step_pulse = st_sync[1] & ~st_sync[2];

  wire [3:0] op  = ir[15:12];
  wire [1:0] rd  = ir[11:10];
  wire [1:0] rs  = ir[9:8];
  wire [7:0] imm = ir[7:0];
  wire [7:0] a   = rf[rd];
  wire [7:0] b   = rf[rs];

  wire [8:0] sum_ab  = {1'b0, a} + {1'b0, b};
  wire [8:0] diff_ab = {1'b0, a} - {1'b0, b};
  wire [8:0] sum_ai  = {1'b0, a} + {1'b0, imm};

  // IN sources: 0 = uio_in, 1 = meter low byte, 2 = meter high byte, 3 = start meter
  wire [7:0] in_val = (imm[1:0] == 2'd0) ? in_port :
                      (imm[1:0] == 2'd1) ? meas_lo :
                      (imm[1:0] == 2'd2) ? meas_hi : 8'd0;
  assign meas_go = phase & (op == 4'hA) & (imm[1:0] == 2'd3);

  always @(posedge clk) begin
    if (!rst_n) begin
      pc      <= start_pc;
      ir      <= 16'h0000;
      out_reg <= 8'd0;
      z       <= 1'b0;
      c       <= 1'b0;
      phase   <= 1'b0;
      rf[0]   <= 8'd0;
      rf[1]   <= 8'd0;
      rf[2]   <= 8'd0;
      rf[3]   <= 8'd0;
    end else if (phase == 1'b0) begin
      // FETCH: only advances in free-running mode or when a step arrives
      if (run | step_pulse) begin
        ir    <= rom_word;
        pc    <= pc + 6'd1;
        phase <= 1'b1;
      end
    end else begin
      // EXECUTE
      phase <= 1'b0;
      case (op)
        4'h1: begin  // LDI
          rf[rd] <= imm;
          z      <= (imm == 8'd0);
        end
        4'h2: begin  // MOV
          rf[rd] <= b;
          z      <= (b == 8'd0);
        end
        4'h3: begin  // ADD
          rf[rd] <= sum_ab[7:0];
          z      <= (sum_ab[7:0] == 8'd0);
          c      <= sum_ab[8];
        end
        4'h4: begin  // SUB (C = borrow)
          rf[rd] <= diff_ab[7:0];
          z      <= (diff_ab[7:0] == 8'd0);
          c      <= diff_ab[8];
        end
        4'h5: begin  // AND
          rf[rd] <= a & b;
          z      <= ((a & b) == 8'd0);
          c      <= 1'b0;
        end
        4'h6: begin  // OR
          rf[rd] <= a | b;
          z      <= ((a | b) == 8'd0);
          c      <= 1'b0;
        end
        4'h7: begin  // XOR
          rf[rd] <= a ^ b;
          z      <= ((a ^ b) == 8'd0);
          c      <= 1'b0;
        end
        4'h8: begin  // SHL (C = bit 7 shifted out)
          rf[rd] <= {a[6:0], 1'b0};
          z      <= ({a[6:0], 1'b0} == 8'd0);
          c      <= a[7];
        end
        4'h9: begin  // SHR (C = bit 0 shifted out)
          rf[rd] <= {1'b0, a[7:1]};
          z      <= ({1'b0, a[7:1]} == 8'd0);
          c      <= a[0];
        end
        4'hA: begin  // IN: see in_val (source 3 only starts the meter)
          rf[rd] <= in_val;
          z      <= (in_val == 8'd0);
        end
        4'hB: out_reg <= a;                      // OUT
        4'hC: pc <= imm[5:0];                    // JMP
        4'hD: if (z) pc <= imm[5:0];             // JZ
        4'hE: if (c) pc <= imm[5:0];             // JC
        4'hF: begin  // ADDI
          rf[rd] <= sum_ai[7:0];
          z      <= (sum_ai[7:0] == 8'd0);
          c      <= sum_ai[8];
        end
        default: ;                               // NOP
      endcase
    end
  end

endmodule

// ---------------------------------------------------------------------------
// Ring-oscillator frequency meter
//   go (1 clk pulse) -> clear counter -> ring runs for ONE clk period ->
//   settle -> capture the 16-bit count into lo/hi.  Result ready 3 clocks
//   after the clock edge that sampled go.
// Gate delays only exist in Icarus RTL simulation;
// the real oscillator frequency is set by the silicon.
// ---------------------------------------------------------------------------
/* verilator lint_off UNOPTFLAT */
(* keep_hierarchy *)
module upbc_inv (input wire a, output wire y);
`ifdef __ICARUS__
  assign #0.5 y = ~a;   // RTL simulation only: a zero-delay loop would hang the simulator
`else
  assign y = ~a;
`endif
endmodule

(* keep_hierarchy *)
module upbc_nand2 (input wire a, input wire b, output wire y);
`ifdef __ICARUS__
  assign #0.5 y = ~(a & b);
`else
  assign y = ~(a & b);
`endif
endmodule

// N must be odd: one NAND (enable) + (N-1) inverters = N inversions.
module upbc_ring #(parameter N = 31) (
    input  wire en,
    output wire ring_out
);
  wire [N-1:0] n;
  upbc_nand2 u_nand (.a(en), .b(n[N-1]), .y(n[0]));
  genvar i;
  generate
    for (i = 1; i < N; i = i + 1) begin : g_inv
      upbc_inv u_inv (.a(n[i-1]), .y(n[i]));
    end
  endgenerate
  assign ring_out = n[N-1];
endmodule

/* verilator lint_on UNOPTFLAT */

// Toggle flip-flop with asynchronous clear (one instance per counter bit).
module upbc_tff (
    input  wire clk,
    input  wire clr_n,
    output reg  q
);
  always @(posedge clk or negedge clr_n)
    if (!clr_n) q <= 1'b0;
    else        q <= ~q;
endmodule

// Asynchronous (ripple) binary counter clocked by the ring, cleared by clr_n.
module upbc_ripple #(parameter W = 16) (
    input  wire         clk_in,
    input  wire         clr_n,
    output wire [W-1:0] q
);
  upbc_tff u_bit0 (.clk(clk_in), .clr_n(clr_n), .q(q[0]));
  genvar k;
  generate
    for (k = 1; k < W; k = k + 1) begin : g_bit
      upbc_tff u_bit (.clk(~q[k-1]), .clr_n(clr_n), .q(q[k]));
    end
  endgenerate
endmodule

module upbc_meas (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       go,
    output reg  [7:0] lo,
    output reg  [7:0] hi
);
  reg [2:0] st;      // st[0]=clear st[1]=count st[2]=settle (then capture)
  reg       en_q;    // ring enable (high for exactly one clock period)
  reg       clr_q;   // active-low counter clear
  wire [15:0] cnt;
  wire        ring;

  upbc_ring   #(.N(31)) u_ring (.en(en_q), .ring_out(ring));
  upbc_ripple #(.W(16)) u_cnt  (.clk_in(ring), .clr_n(clr_q), .q(cnt));

  always @(posedge clk) begin
    if (!rst_n) begin
      st    <= 3'b000;
      en_q  <= 1'b0;
      clr_q <= 1'b0;     // counter is cleared while in reset
      lo    <= 8'd0;
      hi    <= 8'd0;
    end else begin
      st    <= {st[1:0], go};
      clr_q <= ~go;
      en_q  <= st[0];
      if (st[2]) begin
        lo <= cnt[7:0];
        hi <= cnt[15:8];
      end
    end
  end
endmodule

// ROM-BEGIN (generated by tools/asm.py; do not edit by hand)
module upbc_cpu8_rom (
    input  wire [5:0]  addr,
    input  wire [2:0]  sel,
    output wire [15:0] data,
    output wire [5:0]  start_pc
);
  function [5:0] start_fn(input [2:0] s);
    case (s)
      3'd0: start_fn = 6'd0;
      3'd1: start_fn = 6'd7;
      3'd2: start_fn = 6'd18;
      3'd3: start_fn = 6'd29;
      3'd4: start_fn = 6'd48;
      3'd5: start_fn = 6'd54;
      3'd6: start_fn = 6'd48;
      3'd7: start_fn = 6'd54;
      default: start_fn = 6'd0;
    endcase
  endfunction
  function [15:0] rom_fn(input [5:0] a);
    case (a)
      6'd0: rom_fn = 16'h1000;
      6'd1: rom_fn = 16'hB000;
      6'd2: rom_fn = 16'hF001;
      6'd3: rom_fn = 16'h14FF;
      6'd4: rom_fn = 16'hF4FF;
      6'd5: rom_fn = 16'hD001;
      6'd6: rom_fn = 16'hC004;
      6'd7: rom_fn = 16'h1000;
      6'd8: rom_fn = 16'h1401;
      6'd9: rom_fn = 16'hB400;
      6'd10: rom_fn = 16'h2900;
      6'd11: rom_fn = 16'h3400;
      6'd12: rom_fn = 16'hE007;
      6'd13: rom_fn = 16'h2200;
      6'd14: rom_fn = 16'h1CFF;
      6'd15: rom_fn = 16'hFCFF;
      6'd16: rom_fn = 16'hD009;
      6'd17: rom_fn = 16'hC00F;
      6'd18: rom_fn = 16'hA000;
      6'd19: rom_fn = 16'h2400;
      6'd20: rom_fn = 16'h9000;
      6'd21: rom_fn = 16'h9000;
      6'd22: rom_fn = 16'h9000;
      6'd23: rom_fn = 16'h9000;
      6'd24: rom_fn = 16'h180F;
      6'd25: rom_fn = 16'h5600;
      6'd26: rom_fn = 16'h3100;
      6'd27: rom_fn = 16'hB000;
      6'd28: rom_fn = 16'hC012;
      6'd29: rom_fn = 16'hA400;
      6'd30: rom_fn = 16'h2900;
      6'd31: rom_fn = 16'h1C0F;
      6'd32: rom_fn = 16'h5B00;
      6'd33: rom_fn = 16'h9400;
      6'd34: rom_fn = 16'h9400;
      6'd35: rom_fn = 16'h9400;
      6'd36: rom_fn = 16'h9400;
      6'd37: rom_fn = 16'h1000;
      6'd38: rom_fn = 16'h2E00;
      6'd39: rom_fn = 16'hD02E;
      6'd40: rom_fn = 16'h9800;
      6'd41: rom_fn = 16'hE02C;
      6'd42: rom_fn = 16'h8400;
      6'd43: rom_fn = 16'hC026;
      6'd44: rom_fn = 16'h3100;
      6'd45: rom_fn = 16'hC02A;
      6'd46: rom_fn = 16'hB000;
      6'd47: rom_fn = 16'hC01D;
      6'd48: rom_fn = 16'hA003;
      6'd49: rom_fn = 16'h0000;
      6'd50: rom_fn = 16'h0000;
      6'd51: rom_fn = 16'hA402;
      6'd52: rom_fn = 16'hB400;
      6'd53: rom_fn = 16'hC030;
      6'd54: rom_fn = 16'hA003;
      6'd55: rom_fn = 16'h0000;
      6'd56: rom_fn = 16'h0000;
      6'd57: rom_fn = 16'hA401;
      6'd58: rom_fn = 16'hB400;
      6'd59: rom_fn = 16'hC036;
      default: rom_fn = 16'h0000;  // NOP
    endcase
  endfunction
  assign start_pc = start_fn(sel);
  assign data     = rom_fn(addr);
endmodule
// ROM-END
