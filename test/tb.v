`default_nettype none
`timescale 1ns / 1ps

/* Banco de pruebas de la plantilla: instancia el diseño y expone sus señales a cocotb. */
module tb ();

  // Volcado de ondas para GTKWave
  initial begin
    $dumpfile("tb.fst");
    $dumpvars(0, tb);
    #1;
  end

  // Señales que controla cocotb
  reg clk;
  reg rst_n;
  reg ena;
  reg [7:0] ui_in;
  reg [7:0] uio_in;
  wire [7:0] uo_out;
  wire [7:0] uio_out;
  wire [7:0] uio_oe;

`ifdef GL_TEST
  wire VPWR = 1'b1;
  wire VGND = 1'b0;
`endif

  // Nuestro diseño
  tt_um_upbc_cpu8 user_project (

`ifdef GL_TEST
      .VPWR(VPWR),
      .VGND(VGND),
`endif

      .ui_in  (ui_in),    // Entradas dedicadas
      .uo_out (uo_out),   // Salidas dedicadas
      .uio_in (uio_in),   // IOs: ruta de entrada
      .uio_out(uio_out),  // IOs: ruta de salida
      .uio_oe (uio_oe),   // IOs: habilitación (activo en alto)
      .ena    (ena),      // siempre 1 cuando hay energía
      .clk    (clk),      // reloj
      .rst_n  (rst_n)     // reset activo en bajo
  );

endmodule
