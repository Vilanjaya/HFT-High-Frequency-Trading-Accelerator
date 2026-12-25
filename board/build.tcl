# Run from the project folder:  gw_sh board/build.tcl
set root [pwd]
file mkdir build
create_project -name gowin -dir build -pn GW1NR-LV9QN88PC6/I5 -device_version C -force
cd $root
foreach pattern {rtl/*.sv rtl/*.v rtl/usb/*.sv rtl/usb/*.v rtl/video/*.sv rtl/video/*.v} {
    foreach file [glob $root/$pattern] { add_file -type verilog $file }
}
add_file -type cst $root/board/tangnano9k.cst
add_file -type sdc $root/board/timing.sdc
set_option -top_module top
set_option -output_base_name market_data
set_option -verilog_std sysv2017
set_option -gen_text_timing_rpt 1
set_option -place_option 1
set_option -timing_driven 1
run all
