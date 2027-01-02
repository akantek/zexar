# SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
# Required Notice: Copyright (c) 2026 Antonio Kantek (https://github.com/akantek/zexar)

OUT_DIR = ../out
PASMO_FLAGS ?=

all: $(OUT_DIR)/zexar.rom

$(OUT_DIR):
	mkdir -p $(OUT_DIR)

$(OUT_DIR)/zexar.rom: $(wildcard *.asm) | $(OUT_DIR)
	pasmo $(PASMO_FLAGS) ${INCLUDES} rom.asm $(OUT_DIR)/zexar.rom $(OUT_DIR)/zexar.sym

.PHONY: stage2
stage2: | $(OUT_DIR)
	pasmo --equ START_STAGE2=1 $(PASMO_FLAGS) ${INCLUDES} rom.asm $(OUT_DIR)/zexar.rom $(OUT_DIR)/zexar.sym

.PHONY: bonus1
bonus1: | $(OUT_DIR)
	pasmo --equ START_BONUS1=1 $(PASMO_FLAGS) ${INCLUDES} rom.asm $(OUT_DIR)/zexar.rom $(OUT_DIR)/zexar.sym

.PHONY: clean
clean:
	rm -f $(OUT_DIR)/*.rom $(OUT_DIR)/*.bin $(OUT_DIR)/*.sym

