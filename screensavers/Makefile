# screensavers/Makefile -- build the MonarchyOS Exsecutor screensavers.
#
#   make                 build build/corona and build/imperium (C11 backend)
#   make ref             build build/corona.ref and build/imperium.ref
#                        (freestanding fasmg backend, zero libc)
#   make check           verify output size, determinism, seed sensitivity
#                        and (when the .ref binaries exist) C/ref parity
#   make clean           remove build/
#
# Configurable:
#   EXSECUTOR_DIR  checkout of ALH477/exsecutor   (default /usr/local/src/exsecutor)
#   EXSC           exsc compiler                 (default: exsc on PATH)
#   CC             C11 compiler                  (default: gcc)
#   FASMG          fasmg assembler               (default: fasmg on PATH)
#   FASMG_INCLUDE  fasmg x86 include directory   (default: $(EXSECUTOR_DIR)/vendor/fasmg-x86)
#   HOSPES         frame-buffered C host         (default: $(EXSECUTOR_DIR)/examples/somnium/hospes.c)

EXSECUTOR_DIR ?= /usr/local/src/exsecutor
EXSC          ?= exsc
CC            ?= cc
FASMG         ?= fasmg
FASMG_INCLUDE ?= $(EXSECUTOR_DIR)/vendor/fasmg-x86
HOSPES        ?= $(EXSECUTOR_DIR)/examples/somnium/hospes.c

# -ffp-contract=off -fno-fast-math keep the C build bit-exact with the
# freestanding reference build.
CFLAGS ?= -std=c11 -O2 -ffp-contract=off -fno-fast-math

EFFECTS := corona imperium
IDS_corona := 1
IDS_imperium := 2
BUILD := build

BINS := $(addprefix $(BUILD)/,$(EFFECTS))
REFS := $(addsuffix .ref,$(BINS))

.PHONY: all ref check clean
.SECONDARY:

all: $(BINS)

ref: $(REFS)

$(BUILD):
	mkdir -p $@

$(HOSPES):
	@echo "hospes.c not found at '$@'." >&2
	@echo "Set EXSECUTOR_DIR=/path/to/exsecutor (or HOSPES=/path/to/hospes.c)." >&2
	@exit 1

$(BUILD)/%.c: src/%.exsc | $(BUILD)
	$(EXSC) aedifica --hospes x86_64-linux --emitte c $< -o $@

$(BUILD)/%: $(BUILD)/%.c $(HOSPES)
	$(CC) $(CFLAGS) $< $(HOSPES) -o $@

$(BUILD)/%.asm: src/%.exsc | $(BUILD)
	$(EXSC) aedifica --hospes x86_64-linux $< -o $@

$(BUILD)/%.ref: $(BUILD)/%.asm
	INCLUDE="$(FASMG_INCLUDE)" $(FASMG) $< $@
	chmod +x $@

# SOM1 request: "SOM1", u8 effect id, u32 LE skip, u32 LE frames, u32 LE seed.
# Each byte is printed through an octal escape built beforehand, so the byte
# value never appears inside a printf format string.
define som1_request
{ printf 'SOM1'; \
  for b in $(1) 0 0 0 0 $(2) 0 0 0; do \
    printf '%b' "$$(printf '\\%03o' "$$(( b & 255 ))")"; \
  done; \
  for s in 0 8 16 24; do \
    printf '%b' "$$(printf '\\%03o' "$$(( ($(3) >> s) & 255 ))")"; \
  done; }
endef

CHECK_FRAMES := 60
CHECK_SEED   := 305419896
FRAME_BYTES  := 48000

check: all
	@set -e; \
	work=$$(mktemp -d); trap 'rm -rf "$$work"' EXIT; \
	want=$$(( $(CHECK_FRAMES) * $(FRAME_BYTES) )); \
	for e in $(EFFECTS); do \
	  case $$e in corona) id=1 ;; imperium) id=2 ;; esac; \
	  bin=$(BUILD)/$$e; \
	  $(call som1_request,$$id,$(CHECK_FRAMES),$(CHECK_SEED)) | ./$$bin > "$$work/$$e.a"; \
	  $(call som1_request,$$id,$(CHECK_FRAMES),$(CHECK_SEED)) | ./$$bin > "$$work/$$e.b"; \
	  $(call som1_request,$$id,$(CHECK_FRAMES),12345)         | ./$$bin > "$$work/$$e.c"; \
	  got=$$(wc -c < "$$work/$$e.a"); \
	  if [ "$$got" -ne "$$want" ]; then \
	    echo "FAIL $$e: $$got bytes, expected $$want ($(CHECK_FRAMES) x $(FRAME_BYTES))"; exit 1; \
	  fi; \
	  echo "ok   $$e: $$got bytes = $(CHECK_FRAMES) frames x $(FRAME_BYTES)"; \
	  if ! cmp -s "$$work/$$e.a" "$$work/$$e.b"; then \
	    echo "FAIL $$e: two runs with the same seed differ"; exit 1; \
	  fi; \
	  echo "ok   $$e: deterministic for seed $(CHECK_SEED)"; \
	  if cmp -s "$$work/$$e.a" "$$work/$$e.c"; then \
	    echo "FAIL $$e: different seeds produced identical output"; exit 1; \
	  fi; \
	  echo "ok   $$e: seed 12345 differs from seed $(CHECK_SEED)"; \
	  if [ -x "$$bin.ref" ]; then \
	    $(call som1_request,$$id,$(CHECK_FRAMES),$(CHECK_SEED)) | ./$$bin.ref > "$$work/$$e.ref"; \
	    if ! cmp -s "$$work/$$e.a" "$$work/$$e.ref"; then \
	      echo "FAIL $$e: C build and freestanding reference differ"; exit 1; \
	    fi; \
	    echo "ok   $$e: C build and freestanding reference are byte-identical"; \
	  else \
	    echo "skip $$e: no $$bin.ref (run 'make ref' to include the parity check)"; \
	  fi; \
	done; \
	echo "check: all passed"

clean:
	rm -rf $(BUILD)
