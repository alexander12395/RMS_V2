# ax7035.xdc
# Pin and timing constraints for the Alinx AX7035 (Kintex-7) board.

# ---------------------------------------------------------------------------
# System clock: 50 MHz on Y18
# ---------------------------------------------------------------------------
set_property PACKAGE_PIN  Y18      [get_ports clk50]
set_property IOSTANDARD   LVCMOS33 [get_ports clk50]
create_clock -period 20.000 -name sys_clk [get_ports clk50]

# ---------------------------------------------------------------------------
# UART
# ---------------------------------------------------------------------------
set_property PACKAGE_PIN  G16      [get_ports uart_txd]
set_property IOSTANDARD   LVCMOS33 [get_ports uart_txd]

set_property PACKAGE_PIN  G15      [get_ports uart_rxd]
set_property IOSTANDARD   LVCMOS33 [get_ports uart_rxd]

# The UART lines are asynchronous to the internal clock domain.
# Treat them as unconstrained paths to avoid false timing failures.
set_false_path -from [get_ports uart_rxd]
set_false_path -to   [get_ports uart_txd]

# ---------------------------------------------------------------------------
# Configuration / bank voltage
# ---------------------------------------------------------------------------
set_property CFGBVS        VCCO [current_design]
set_property CONFIG_VOLTAGE 3.3  [current_design]
