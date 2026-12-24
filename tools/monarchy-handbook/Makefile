# tools/monarchy-handbook/Makefile -- build the Exsecutor handbook reader.
#
#   make          build build/monarchy-handbook (portable C11 backend + POSIX host)
#   make emit-c   emit build/monarchy-handbook.gen.c on an x86-64 host for
#                 cross-compilation (e.g. CC=riscv64-linux-gnu-gcc make build-from-c)
#   make build-from-c  compile an already-emitted build/monarchy-handbook.gen.c
#                      with $(CC) (no exsc needed on the target architecture)
#   make ref      build build/monarchy-handbook.ref (freestanding x86-64 fasmg
#                 core, zero libc: read, write, and exit_group only)
#   make check    run the test suite, C11 vs fasmg parity check, and syscall audit
#   make clean    remove build/

EXSECUTOR_DIR ?= /usr/local/src/exsecutor
EXSC          ?= exsc
CC            ?= cc
FASMG         ?= fasmg
FASMG_INCLUDE ?= $(EXSECUTOR_DIR)/vendor/fasmg-x86
SYSCALL_AUDIT ?= $(EXSECUTOR_DIR)/tools/syscall-audit.sh

CFLAGS ?= -std=c11 -O2 -Wall -Wextra -ffp-contract=off -fno-fast-math

SRC    := src/monarchy-handbook.exsc
HOSPES := src/hospes_handbook.c
BUILD  := build
GEN_C  := $(BUILD)/monarchy-handbook.gen.c
BIN    := $(BUILD)/monarchy-handbook
REF    := $(BIN).ref

.PHONY: all emit-c build-from-c ref check clean

all: $(BIN)

emit-c: $(GEN_C)

build-from-c: $(GEN_C) $(HOSPES)
	$(CC) $(CFLAGS) $(GEN_C) $(HOSPES) -o $(BIN)

ref: $(REF)

$(BUILD):
	mkdir -p $@

$(GEN_C): $(SRC) | $(BUILD)
	$(EXSC) aedifica --hospes x86_64-linux --emitte c $< -o $@

$(BIN): $(GEN_C) $(HOSPES)
	$(CC) $(CFLAGS) $(GEN_C) $(HOSPES) -o $@

$(BUILD)/monarchy-handbook.asm: $(SRC) | $(BUILD)
	$(EXSC) aedifica --hospes x86_64-linux $< -o $@

$(REF): $(BUILD)/monarchy-handbook.asm
	INCLUDE=$(FASMG_INCLUDE) $(FASMG) $< $@
	chmod +x $@

check: $(BIN)
	REF="$(if $(wildcard $(REF)),$(REF),)" SYSCALL_AUDIT="$(SYSCALL_AUDIT)" tests/run-tests.sh "$(BIN)"

clean:
	rm -rf $(BUILD)
