## PYNQ-Z2 constraints for pynq_z2_top

## 125 MHz board clock (pin H16, comes from the Ethernet PHY chip on the board)
set_property -dict { PACKAGE_PIN H16 IOSTANDARD LVCMOS33 } [get_ports { clk }]
create_clock -name sys_clk -period 8.000 -waveform {0.000 4.000} [get_ports { clk }]

## Slide switch SW0, used as reset_n (down = 0 = held in reset, up = 1 = run)
set_property -dict { PACKAGE_PIN M20 IOSTANDARD LVCMOS33 } [get_ports { sw0 }]
