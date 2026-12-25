# tools/monarchy-judges/Makefile -- build all Monarchy pure-Exsecutor config judges.
# SPDX-License-Identifier: BSD-2-Clause
#
#   make               build all judges via C11 from committed gen/*.gen.c
#   make emit-c        re-emit gen/*.gen.c from src/*.exsc using exsc
#   make check-gen     verify committed gen/*.gen.c matches fresh exsc emit
#   make build-from-c  compile committed gen/*.gen.c with $(CC) (no exsc needed)
#   make riscv64       cross-compile static riscv64 binaries into build/riscv64/
#   make ref           build freestanding x86-64 fasmg binaries (zero libc)
#   make syscall-audit audit every freestanding .ref binary (read/write/exit_group only)
#   make clean         remove build/

EXSECUTOR_DIR ?= /usr/local/src/exsecutor
EXSC          ?= exsc
CC            ?= cc
RISCV_CC      ?= riscv64-linux-gnu-gcc
FASMG         ?= fasmg
FASMG_INCLUDE ?= $(EXSECUTOR_DIR)/vendor/fasmg-x86
SYSCALL_AUDIT ?= $(EXSECUTOR_DIR)/tools/syscall-audit.sh

CFLAGS        ?= -std=c11 -O2 -Wall -Wextra -ffp-contract=off -fno-fast-math
RISCV_CFLAGS  ?= $(CFLAGS) -static

JUDGES := 	monarchy-sshdcheck 	monarchy-sshd-firstboot-check 	monarchy-sysctlcheck 	monarchy-doascheck 	monarchy-cmdlinecheck 	monarchy-demodcheck 	monarchy-rtaudiocheck 	monarchy-limitscheck 	monarchy-boardcheck \
	monarchy-audiocheck

HOSPES := src/hospes_judge.c
BUILD  := build
RVDIR  := $(BUILD)/riscv64
GEN    := gen

BINS   := $(addprefix $(BUILD)/,$(JUDGES))
RVBINS := $(addprefix $(RVDIR)/,$(JUDGES))
REFS   := $(addsuffix .ref,$(BINS))
GENCS  := $(addprefix $(GEN)/,$(addsuffix .gen.c,$(JUDGES)))

.PHONY: all build-from-c emit-c check-gen riscv64 ref syscall-audit clean

all: build-from-c

build-from-c: $(BINS)

emit-c: | $(GEN)
	@for j in $(JUDGES); do $(EXSC) aedifica --hospes x86_64-linux --emitte c "src/$$j.exsc" -o "$(GEN)/$$j.gen.c" || exit 1; done

riscv64: $(RVBINS)

ref: $(REFS)

$(BUILD) $(RVDIR) $(GEN):
	mkdir -p $@


$(BUILD)/%: $(GEN)/%.gen.c $(HOSPES) | $(BUILD)
	$(CC) $(CFLAGS) $< $(HOSPES) -o $@

$(RVDIR)/%: $(GEN)/%.gen.c $(HOSPES) | $(RVDIR)
	$(RISCV_CC) $(RISCV_CFLAGS) $< $(HOSPES) -o $@

$(BUILD)/%.asm: src/%.exsc | $(BUILD)
	$(EXSC) aedifica --hospes x86_64-linux $< -o $@

$(BUILD)/%.ref: $(BUILD)/%.asm
	INCLUDE="$(FASMG_INCLUDE)" $(FASMG) $< $@
	chmod +x $@

check-gen: | $(BUILD)
	@for j in $(JUDGES); do 		$(EXSC) aedifica --hospes x86_64-linux --emitte c "src/$$j.exsc" -o "$(BUILD)/$$j.check.c" >/dev/null 2>&1; 		diff -u "$(GEN)/$$j.gen.c" "$(BUILD)/$$j.check.c" || { echo "MISMATCH: $(GEN)/$$j.gen.c is stale (run make emit-c)" >&2; exit 1; }; 		rm -f "$(BUILD)/$$j.check.c"; 	done
	@echo "check-gen: all $(words $(JUDGES)) generated C files match fresh exsc output"

syscall-audit: ref
	@for j in $(JUDGES); do 		"$(SYSCALL_AUDIT)" "$(BUILD)/$$j.ref" || exit 1; 	done

clean:
	rm -rf $(BUILD)
