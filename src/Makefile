# SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
# Required Notice: Copyright (c) 2026 Antonio Kantek (https://github.com/akantek/zexar)

OUT_DIR = ../out

all: $(OUT_DIR)/zexar.rom

$(OUT_DIR):
	mkdir -p $(OUT_DIR)

$(OUT_DIR)/zexar.rom: $(wildcard *.asm) | $(OUT_DIR)
	pasmo ${INCLUDES} rom.asm $(OUT_DIR)/zexar.rom $(OUT_DIR)/zexar.sym

.PHONY: clean
clean:
	rm -f $(OUT_DIR)/*.rom $(OUT_DIR)/*.bin $(OUT_DIR)/*.sym

