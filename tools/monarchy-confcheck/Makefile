# tools/monarchy-confcheck/Makefile -- build the Exsecutor config validator.
#
#   make          build build/monarchy-confcheck (C11 backend)
#   make ref      build build/monarchy-confcheck.ref (freestanding fasmg
#                 backend, zero libc: read, write and exit_group only)
#   make check    run the test suite on the C build and, when the .ref
#                 binary exists, compare stdout and exit status with it
#   make clean    remove build/
#
# Configurable:
#   EXSECUTOR_DIR  checkout of ALH477/exsecutor  (default /usr/local/src/exsecutor)
#   EXSC           exsc compiler                (default: exsc on PATH)
#   CC             C compiler                   (default: cc)
#   FASMG          fasmg assembler              (default: fasmg on PATH)
#   FASMG_INCLUDE  fasmg x86 include directory  (default: $(EXSECUTOR_DIR)/vendor/fasmg-x86)
#   HOSPES         C host for stdin/stdout      (default: $(EXSECUTOR_DIR)/examples/somnium/hospes.c)

EXSECUTOR_DIR ?= /usr/local/src/exsecutor
EXSC          ?= exsc
CC            ?= cc
FASMG         ?= fasmg
FASMG_INCLUDE ?= $(EXSECUTOR_DIR)/vendor/fasmg-x86
HOSPES        ?= $(EXSECUTOR_DIR)/examples/somnium/hospes.c

CFLAGS ?= -std=c11 -O2

SRC   := src/monarchy-confcheck.exsc
BUILD := build
BIN   := $(BUILD)/monarchy-confcheck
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

$(BUILD)/monarchy-confcheck.c: $(SRC) | $(BUILD)
	$(EXSC) aedifica --hospes x86_64-linux --emitte c $< -o $@

$(BIN): $(BUILD)/monarchy-confcheck.c $(HOSPES)
	$(CC) $(CFLAGS) $< $(HOSPES) -o $@

$(BUILD)/monarchy-confcheck.asm: $(SRC) | $(BUILD)
	$(EXSC) aedifica --hospes x86_64-linux $< -o $@

$(REF): $(BUILD)/monarchy-confcheck.asm
	INCLUDE="$(FASMG_INCLUDE)" $(FASMG) $< $@
	chmod +x $@

check: all
	@bash tests/run-tests.sh ./$(BIN) $(if $(wildcard $(REF)),./$(REF))

clean:
	rm -rf $(BUILD)
