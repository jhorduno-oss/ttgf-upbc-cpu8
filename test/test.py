# SPDX-License-Identifier: Apache-2.0
# Pruebas cocotb del CPU de 8 bits UPBC (tt_um_upbc_cpu8)

import os

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles


def ui(prog=0, run=1, step=0, view=0):
    """Compone ui_in: [1:0],[6]=programa [2]=run [3]=step [5:4]=vista de uo_out."""
    return (prog & 3) | ((prog >> 2 & 1) << 6) | ((run & 1) << 2) | ((step & 1) << 3) | ((view & 3) << 4)


async def start(dut, prog, run=1, data=0, view=0):
    """Reloj de 10 us, reset y arranque del programa elegido."""
    cocotb.start_soon(Clock(dut.clk, 10, "us").start())
    dut.ena.value = 1
    dut.ui_in.value = ui(prog, run, 0, view)
    dut.uio_in.value = data
    dut.rst_n.value = 0
    await ClockCycles(dut.clk, 5)
    dut.rst_n.value = 1


async def wait_value(dut, expected, max_cycles):
    """Espera hasta que uo_out valga 'expected'."""
    for _ in range(max_cycles):
        await ClockCycles(dut.clk, 1)
        if dut.uo_out.value.is_resolvable and int(dut.uo_out.value) == expected:
            return True
    return False


@cocotb.test()
async def test_p0_contador(dut):
    dut._log.info("Programa 0: contador")
    await start(dut, 0)
    for n in (1, 2):
        assert await wait_value(dut, n, 4000), f"el contador no llegó a {n}"


@cocotb.test()
async def test_p1_fibonacci(dut):
    dut._log.info("Programa 1: Fibonacci")
    await start(dut, 1)
    for n in (1, 2, 3, 5, 8):
        assert await wait_value(dut, n, 4000), f"Fibonacci: no apareció {n}"


@cocotb.test()
async def test_p2_suma_nibbles(dut):
    dut._log.info("Programa 2: suma de nibbles de uio_in")
    for data, esperado in ((0xA7, 17), (0xFF, 30), (0x00, 0)):
        await start(dut, 2, data=data)
        await ClockCycles(dut.clk, 120)
        assert int(dut.uo_out.value) == esperado, f"{data:#04x} -> {int(dut.uo_out.value)} (esperado {esperado})"


@cocotb.test()
async def test_p3_multiplicador(dut):
    dut._log.info("Programa 3: multiplicador de nibbles")
    for data, esperado in ((0xA7, 70), (0xFF, 225), (0x1F, 15)):
        await start(dut, 3, data=data)
        await ClockCycles(dut.clk, 400)
        assert int(dut.uo_out.value) == esperado, f"{data:#04x} -> {int(dut.uo_out.value)} (esperado {esperado})"


@cocotb.test()
async def test_paso_a_paso(dut):
    dut._log.info("Modo paso a paso: cada pulso de step ejecuta 1 instrucción")
    await start(dut, 0, run=0, view=1)  # vista 1 = PC
    await ClockCycles(dut.clk, 10)
    assert int(dut.uo_out.value) == 0, "sin step el PC debe quedarse en 0"
    for k in (1, 2, 3):
        dut.ui_in.value = ui(0, 0, 1, 1)
        await ClockCycles(dut.clk, 6)
        dut.ui_in.value = ui(0, 0, 0, 1)
        await ClockCycles(dut.clk, 6)
        assert int(dut.uo_out.value) == k, f"tras {k} pulsos el PC debería ser {k}"


# En la simulacion a nivel de compuertas (GATES=yes) las celdas casi no tienen
# retardo: el anillo oscilaria en tiempo cero y el simulador se quedaria
# colgado. Esa prueba solo corre en RTL; en silicio se mide con el chip real.
EN_COMPUERTAS = os.environ.get("GATES", "") == "yes"


@cocotb.test(skip=EN_COMPUERTAS)
async def test_p4_p5_oscilador(dut):
    dut._log.info("Programas 4 y 5: autoconteo del oscilador en anillo")
    # En simulacion RTL cada compuerta tarda 0.5 ns: 31 etapas -> periodo ~31 ns.
    # Ventana = 1 ciclo de reloj (10 us) -> ~322 flancos = 0x0142.
    await start(dut, 4)
    await ClockCycles(dut.clk, 60)
    hi = int(dut.uo_out.value)
    await start(dut, 5)
    await ClockCycles(dut.clk, 60)
    lo = int(dut.uo_out.value)
    cuenta = (hi << 8) | lo
    dut._log.info(f"cuenta medida = {cuenta} (hi={hi}, lo={lo})")
    assert 300 <= cuenta <= 345, f"cuenta fuera de rango: {cuenta}"
    assert hi == 1, f"byte alto esperado 1, obtuve {hi}"
