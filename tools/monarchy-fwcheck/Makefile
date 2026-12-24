# tools/monarchy-fwcheck/Makefile -- build the Exsecutor firewall config judge.
# SPDX-License-Identifier: BSD-2-Clause

EXSECUTOR_DIR ?= /usr/local/src/exsecutor
EXSC          ?= exsc
CC            ?= cc
RISCV_CC      ?= riscv64-linux-gnu-gcc
FASMG         ?= fasmg
FASMG_INCLUDE ?= $(EXSECUTOR_DIR)/vendor/fasmg-x86
HOSPES        ?= ../monarchy-judges/src/hospes_judge.c
SYSCALL_AUDIT ?= $(EXSECUTOR_DIR)/tools/syscall-audit.sh

CFLAGS       ?= -std=c11 -O2 -Wall -Wextra -ffp-contract=off -fno-fast-math
RISCV_CFLAGS ?= $(CFLAGS) -static

SRC   := src/monarchy-fwcheck.exsc
GEN_C := gen/monarchy-fwcheck.gen.c
BUILD := build
BIN   := $(BUILD)/monarchy-fwcheck
RVBIN := $(BUILD)/riscv64/monarchy-fwcheck
REF   := $(BIN).ref

.PHONY: all build-from-c emit-c check-gen riscv64 ref check clean

all: build-from-c

build-from-c: $(BIN)

emit-c: $(GEN_C)

riscv64: $(RVBIN)

ref: $(REF)

$(BUILD) $(BUILD)/riscv64 gen:
	mkdir -p $@

$(GEN_C): $(SRC) | gen
	$(EXSC) aedifica --hospes x86_64-linux --emitte c $< -o $@

$(BIN): $(GEN_C) $(HOSPES) | $(BUILD)
	$(CC) $(CFLAGS) $< $(HOSPES) -o $@

$(RVBIN): $(GEN_C) $(HOSPES) | $(BUILD)/riscv64
	$(RISCV_CC) $(RISCV_CFLAGS) $< $(HOSPES) -o $@

$(BUILD)/monarchy-fwcheck.asm: $(SRC) | $(BUILD)
	$(EXSC) aedifica --hospes x86_64-linux $< -o $@

$(REF): $(BUILD)/monarchy-fwcheck.asm
	INCLUDE="$(FASMG_INCLUDE)" $(FASMG) $< $@
	chmod +x $@

check-gen: | $(BUILD)
	$(EXSC) aedifica --hospes x86_64-linux --emitte c $(SRC) -o $(BUILD)/check.c >/dev/null 2>&1
	diff -u $(GEN_C) $(BUILD)/check.c
	rm -f $(BUILD)/check.c

check: $(BIN)
	REF="$(if $(wildcard $(REF)),$(REF),)" SYSCALL_AUDIT="$(SYSCALL_AUDIT)" tests/run-tests.sh "$(BIN)"

clean:
	rm -rf $(BUILD)
