# =============================================================================
# top_soc_picorv32.tcl
# Script Yosys: sintesis RTL SoC PicoRV32 -> netlist iCE40 (iCESugar v1.5)
#
# Dipanggil dari Makefile (target "syn") di folder utama project:
#     yosys -c tcl/top_soc_picorv32.tcl
# Variabel lingkungan (di-export oleh Makefile) bisa menimpa nilai default.
# Hasil: <DIR_OUT>/top_soc_picorv32_netlist.json (masukan nextpnr-ice40)
#        <DIR_OUT>/top_soc_picorv32_netlist.v    (netlist gerbang iCE40)
#        <DIR_OUT>/report/*.txt                  (laporan utilisasi)
# =============================================================================
yosys -import

proc getenv {name default} {
    if {[info exists ::env($name)]} { return $::env($name) }
    return $default
}

set project_name      [getenv PROJECT_NAME      soc_picorv32]
set top_level         [getenv TOP_LEVEL_PROJECT top_soc_picorv32]
set dir_rtl           [getenv DIR_RTL           rtl]
set dir_fw            [getenv DIR_FW            fw]
set dir_out           [getenv DIR_OUT           build/build_soc_picorv32]
set dir_report        ${dir_out}/report
set firmware_hex      [getenv FIRMWARE_HEX      ${dir_fw}/firmware.hex]

set rtl_dir "${dir_rtl}/${project_name}"

puts "=============================================="
puts " project      : ${project_name}"
puts " top level    : ${top_level}"
puts " rtl dir      : ${rtl_dir}"
puts " firmware hex : ${firmware_hex}"
puts " output dir   : ${dir_out}"
puts "=============================================="

file mkdir $dir_out
file mkdir $dir_report

# -----------------------------------------------------------------------------
# 1. Baca RTL
# -----------------------------------------------------------------------------
# path firmware dikirim ke axi_rom.v lewat macro FIRMWARE_HEX
verilog_defines -DFIRMWARE_HEX="${firmware_hex}"

set rtl_files [list \
    ${rtl_dir}/picorv32/picorv32.v \
    ${rtl_dir}/picorv32/picorv32_pcpi_mul.v \
    ${rtl_dir}/picorv32/picorv32_pcpi_fastmul.v \
    ${rtl_dir}/picorv32/picorv32_pcpi_div.v \
    ${rtl_dir}/picorv32/picorv32_axi_adapter.v \
    ${rtl_dir}/picorv32/picorv32_axi.v \
    ${rtl_dir}/interconnect/axi4_lite_interconnect_m1s4.v \
    ${rtl_dir}/peripherals/axi_rom.v \
    ${rtl_dir}/peripherals/axi_ram.v \
    ${rtl_dir}/peripherals/axi_gpio.v \
    ${rtl_dir}/peripherals/axi_tm1638.v \
    ${rtl_dir}/${top_level}.v \
]

foreach f $rtl_files {
    puts "read_verilog $f"
    read_verilog $f
}

# -----------------------------------------------------------------------------
# 2. Elaborasi & cek hierarki
# -----------------------------------------------------------------------------
hierarchy -check -top ${top_level}
tee -o ${dir_report}/hierarchy.txt ls

# -----------------------------------------------------------------------------
# 3. Sintesis untuk FPGA iCE40 (UP5K) -> netlist JSON untuk nextpnr
# -----------------------------------------------------------------------------
synth_ice40 -top ${top_level} -json ${dir_out}/${top_level}_netlist.json

# -----------------------------------------------------------------------------
# 4. Laporan & netlist Verilog (standard logic gates iCE40)
# -----------------------------------------------------------------------------
tee -o ${dir_report}/${top_level}_stat.txt stat
check
write_verilog -noattr ${dir_out}/${top_level}_netlist.v

puts "Sintesis selesai: ${dir_out}/${top_level}_netlist.json"
