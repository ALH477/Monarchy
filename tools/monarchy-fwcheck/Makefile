# tools/monarchy-fwcheck/Makefile -- build the Exsecutor firewall config judge.
#
#   make          build build/monarchy-fwcheck (C11 backend)
#   make ref      build build/monarchy-fwcheck.ref (freestanding fasmg
#                 backend, zero libc: read, write and exit_group only)
#   make check    run the test suite on the C build and, when the .ref
#                 binary exists, compare stdout/exit status + syscall audit
#   make clean    remove build/

EXSECUTOR_DIR ?= /usr/local/src/exsecutor
EXSC          ?= exsc
CC            ?= cc
FASMG         ?= fasmg
FASMG_INCLUDE ?= $(EXSECUTOR_DIR)/vendor/fasmg-x86
HOSPES        ?= $(EXSECUTOR_DIR)/examples/somnium/hospes.c
SYSCALL_AUDIT ?= $(EXSECUTOR_DIR)/tools/syscall-audit.sh

CFLAGS ?= -std=c11 -O2 -ffp-contract=off -fno-fast-math

SRC   := src/monarchy-fwcheck.exsc
BUILD := build
BIN   := $(BUILD)/monarchy-fwcheck
REF   := $(BIN).ref

.PHONY: all ref check clean

all: $(BIN)

ref: $(REF)

$(BUILD):
	mkdir -p $@

$(HOSPES):
	@echo "hospes.c not found at '$@'." >&2
	@echo "Set EXSECUTOR_DIR=/path/to/exsecutor (or HOSPES=/path/to/hospes.c)." >&2
	@exit 1

$(BUILD)/monarchy-fwcheck.c: $(SRC) | $(BUILD)
	$(EXSC) aedifica --hospes x86_64-linux --emitte c $< -o $@

$(BIN): $(BUILD)/monarchy-fwcheck.c $(HOSPES)
	$(CC) $(CFLAGS) $< $(HOSPES) -o $@

$(BUILD)/monarchy-fwcheck.asm: $(SRC) | $(BUILD)
	$(EXSC) aedifica --hospes x86_64-linux $< -o $@

$(REF): $(BUILD)/monarchy-fwcheck.asm
	INCLUDE=$(FASMG_INCLUDE) $(FASMG) $< $@
	chmod +x $@

check: $(BIN)
	REF="$(if $(wildcard $(REF)),$(REF),)" SYSCALL_AUDIT="$(SYSCALL_AUDIT)" tests/run-tests.sh "$(BIN)"

clean:
	rm -rf $(BUILD)
