# =============================================================================
# Makefile - Project UAS SoC PicoRV32 (oss-cad-suite)
#
#   make syn   : sintesis RTL -> netlist (Yosys, script tcl/top_soc_picorv32.tcl)
#   make sim   : simulasi testbench (Icarus Verilog / iverilog + vvp)
#   make pnr   : place & route netlist (nextpnr-ice40)
#   make bit   : generate bitstream (icepack)
#   make prog  : flashing bitstream ke iCESugar v1.5 (icesprog)
#
#   make all   : syn + pnr + bit
#   make wave  : buka hasil simulasi di GTKWave
#   make fw    : (opsional) compile ulang firmware C -> fw/firmware.hex
#                butuh toolchain riscv64-unknown-elf-gcc dan python
#   make clean : hapus folder build dan hasil simulasi
#
# Jalankan dari folder ini setelah environment oss-cad-suite aktif
# (Windows: jalankan setenv-oss.bat dulu).
# =============================================================================

export PROJECT_NAME      = soc_picorv32
export TOP_LEVEL_PROJECT = top_$(PROJECT_NAME)
export BOARD             = icesugarv15

export DIR_RTL   = rtl
export DIR_TB    = tb
export DIR_FW    = fw
export DIR_SIM   = sim
export DIR_TCL   = tcl
export DIR_PCF   = cons/pcf
export DIR_BUILD = build
export DIR_OUT   = $(DIR_BUILD)/build_$(PROJECT_NAME)

export FIRMWARE_HEX = $(DIR_FW)/firmware.hex

RTL_DIR  = $(DIR_RTL)/$(PROJECT_NAME)
PCF_FILE = $(DIR_PCF)/$(TOP_LEVEL_PROJECT)_$(BOARD).pcf
NETLIST  = $(DIR_OUT)/$(TOP_LEVEL_PROJECT)_netlist.json
ASC_FILE = $(DIR_OUT)/$(TOP_LEVEL_PROJECT).asc
BIN_FILE = $(DIR_OUT)/$(TOP_LEVEL_PROJECT)_$(BOARD).bin

# FPGA iCESugar v1.5 : iCE40UP5K-SG48, clock 12 MHz
FPGA_DEVICE  = --up5k
FPGA_PACKAGE = sg48
FPGA_FREQ    = 12

RTL_SRC = \
	$(RTL_DIR)/picorv32/picorv32.v \
	$(RTL_DIR)/picorv32/picorv32_pcpi_mul.v \
	$(RTL_DIR)/picorv32/picorv32_pcpi_fastmul.v \
	$(RTL_DIR)/picorv32/picorv32_pcpi_div.v \
	$(RTL_DIR)/picorv32/picorv32_axi_adapter.v \
	$(RTL_DIR)/picorv32/picorv32_axi.v \
	$(RTL_DIR)/interconnect/axi4_lite_interconnect_m1s4.v \
	$(RTL_DIR)/peripherals/axi_rom.v \
	$(RTL_DIR)/peripherals/axi_ram.v \
	$(RTL_DIR)/peripherals/axi_gpio.v \
	$(RTL_DIR)/peripherals/axi_tm1638.v \
	$(RTL_DIR)/$(TOP_LEVEL_PROJECT).v

TB_SRC = \
	$(DIR_TB)/$(TOP_LEVEL_PROJECT)_tb.v \
	$(DIR_TB)/tm1638_model.v

SIM_VVP = $(TOP_LEVEL_PROJECT)_tb.vvp
SIM_VCD = $(TOP_LEVEL_PROJECT)_tb.vcd

# ---- perintah yang berbeda antara Windows (cmd) dan Linux/macOS (sh) ----
ifeq ($(OS),Windows_NT)
    RMDIR   = if exist $(subst /,\,$(1)) rmdir /S /Q $(subst /,\,$(1))
    RMFILE  = if exist $(subst /,\,$(1)) del /Q $(subst /,\,$(1))
    PYTHON ?= python
else
    RMDIR   = rm -rf $(1)
    RMFILE  = rm -f $(1)
    PYTHON ?= python3
endif

.PHONY: all build syn sim pnr bit prog wave fw clean cleanall help

all: syn pnr bit

build: all

help:
	@echo "make syn | sim | pnr | bit | prog | all | wave | fw | clean"

# -----------------------------------------------------------------------------
# (1) Sintesis - Yosys
# -----------------------------------------------------------------------------
syn:
	@echo ===== Sintesis menggunakan Yosys =====
	yosys -c $(DIR_TCL)/$(TOP_LEVEL_PROJECT).tcl

# -----------------------------------------------------------------------------
# (2) Simulasi - Icarus Verilog
# -----------------------------------------------------------------------------
sim:
	@echo ===== Simulasi menggunakan Icarus Verilog =====
	iverilog -g2012 -o $(DIR_SIM)/$(SIM_VVP) -s $(TOP_LEVEL_PROJECT)_tb $(TB_SRC) $(RTL_SRC)
	cd $(DIR_SIM) && vvp -n $(SIM_VVP)

wave:
	gtkwave $(DIR_SIM)/$(SIM_VCD)

# -----------------------------------------------------------------------------
# (3) Place & route - nextpnr-ice40
# -----------------------------------------------------------------------------
pnr:
	@echo ===== Place and Route menggunakan nextpnr-ice40 =====
	nextpnr-ice40 $(FPGA_DEVICE) --package $(FPGA_PACKAGE) --freq $(FPGA_FREQ) \
		--json $(NETLIST) \
		--pcf $(PCF_FILE) \
		--asc $(ASC_FILE) \
		--report $(DIR_OUT)/report/pnr_report.json \
		--log $(DIR_OUT)/report/pnr.log

# -----------------------------------------------------------------------------
# (4) Bitstream - icepack
# -----------------------------------------------------------------------------
bit:
	@echo ===== Generate bitstream menggunakan icepack =====
	icepack $(ASC_FILE) $(BIN_FILE)
	@echo Bitstream: $(BIN_FILE)

# -----------------------------------------------------------------------------
# (5) Program FPGA - icesprog (iCESugar)
# -----------------------------------------------------------------------------
prog:
	@echo ===== Flashing bitstream ke iCESugar v1.5 =====
	icesprog $(BIN_FILE)

# -----------------------------------------------------------------------------
# Firmware (opsional): fw/main.c -> fw/firmware.hex & fw/firmware_sim.hex
# -----------------------------------------------------------------------------
RISCV_PREFIX ?= riscv64-unknown-elf-
FW_CFLAGS = -march=rv32i -mabi=ilp32 -Os -ffreestanding -nostdlib -Wall -Wl,--no-relax
FW_SRC    = $(DIR_FW)/start.S $(DIR_FW)/main.c

fw:
	$(RISCV_PREFIX)gcc $(FW_CFLAGS) -T $(DIR_FW)/link.ld $(FW_SRC) -lgcc -o $(DIR_FW)/firmware.elf
	$(RISCV_PREFIX)objcopy -O binary $(DIR_FW)/firmware.elf $(DIR_FW)/firmware.bin
	$(PYTHON) $(DIR_FW)/makehex.py $(DIR_FW)/firmware.bin 1024 > $(DIR_FW)/firmware.hex
	$(RISCV_PREFIX)gcc $(FW_CFLAGS) -DTICK_MS=1 -T $(DIR_FW)/link.ld $(FW_SRC) -lgcc -o $(DIR_FW)/firmware_sim.elf
	$(RISCV_PREFIX)objcopy -O binary $(DIR_FW)/firmware_sim.elf $(DIR_FW)/firmware_sim.bin
	$(PYTHON) $(DIR_FW)/makehex.py $(DIR_FW)/firmware_sim.bin 1024 > $(DIR_FW)/firmware_sim.hex

# -----------------------------------------------------------------------------
clean:
	@echo menghapus hasil build dan simulasi
	$(call RMDIR,$(DIR_BUILD))
	$(call RMFILE,$(DIR_SIM)/$(SIM_VVP))
	$(call RMFILE,$(DIR_SIM)/$(SIM_VCD))

cleanall: clean
