# ZUBoard 1CG user RGB LED D4. The board's transistor drivers are active-high.
# status_rgb_led[0] = red, [1] = green, [2] = blue.
set_property PACKAGE_PIN A7 [get_ports {status_rgb_led[0]}]
set_property PACKAGE_PIN B6 [get_ports {status_rgb_led[1]}]
set_property PACKAGE_PIN B5 [get_ports {status_rgb_led[2]}]
set_property IOSTANDARD LVCMOS18 [get_ports {status_rgb_led[*]}]
