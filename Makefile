CC ?= cc
CFLAGS ?= -std=c99 -Os -ffunction-sections -fdata-sections -Wall -Wextra -Wno-unused-function
LDFLAGS ?= -Wl,--gc-sections -s
CHANT ?= /home/yusrTix/Projects/chant-lang/target/debug/chant
PREFIX ?= /usr/local
BINDIR ?= $(PREFIX)/bin

BUILD_DIR := build
TARGET := clef
MAIN_CHS := src/main.chs
BUF_TEST := tests/buffer_test.chs
SYN_TEST := tests/syntax_test.chs
EU_TEST := tests/edit_utils_test.chs
TAB_TEST := tests/tabs_test.chs
PAL_TEST := tests/palette_test.chs
SES_TEST := tests/session_test.chs
U8_TEST := tests/utf8_test.chs
QF_TEST := tests/quickfix_test.chs
SEL_TEST := tests/selection_test.chs
CFG_TEST := tests/config_test.chs
IX_TEST := tests/chs_index_test.chs
CP_TEST := tests/complete_test.chs
FM_TEST := tests/fmt_test.chs
EX_TEST := tests/explorer_test.chs
RN_TEST := tests/runner_test.chs
GR_TEST := tests/grep_test.chs
RV_TEST := tests/recovery_test.chs
ST_TEST := tests/stress_test.chs
EMIT_C := $(BUILD_DIR)/clef.c
SHIM_C := src/term_posix.c

.PHONY: all check test test-pty fmt-check build install clean

all: build

fmt-check:
	$(CHANT) fmt --check src/term.chs src/buffer.chs src/syntax.chs src/edit_utils.chs src/tabs.chs src/palette.chs src/session.chs src/utf8.chs src/quickfix.chs src/selection.chs src/split.chs src/config.chs src/chs_index.chs src/complete.chs src/fmt.chs src/explorer.chs src/runner.chs src/async.chs src/grep.chs src/recovery.chs src/view.chs src/main.chs $(BUF_TEST) $(SYN_TEST) $(EU_TEST) $(TAB_TEST) $(PAL_TEST) $(SES_TEST) $(U8_TEST) $(QF_TEST) $(SEL_TEST) $(CFG_TEST) $(IX_TEST) $(CP_TEST) $(FM_TEST) $(EX_TEST) $(RN_TEST) $(GR_TEST) $(RV_TEST) $(ST_TEST)

check:
	$(CHANT) check --strict $(MAIN_CHS)

test:
	$(CHANT) test $(BUF_TEST)
	$(CHANT) test $(SYN_TEST)
	$(CHANT) test $(EU_TEST)
	$(CHANT) test $(TAB_TEST)
	$(CHANT) test $(PAL_TEST)
	$(CHANT) test $(SES_TEST)
	$(CHANT) test $(U8_TEST)
	$(CHANT) test $(QF_TEST)
	$(CHANT) test $(SEL_TEST)
	$(CHANT) test $(CFG_TEST)
	$(CHANT) test $(IX_TEST)
	$(CHANT) test $(CP_TEST)
	$(CHANT) test $(FM_TEST)
	$(CHANT) test $(EX_TEST)
	$(CHANT) test $(RN_TEST)
	$(CHANT) test $(GR_TEST)
	$(CHANT) test $(RV_TEST)
	$(CHANT) test $(ST_TEST)

test-pty: build
	python3 tests/pty_test.py

build:
	@mkdir -p $(BUILD_DIR)
	python3 scripts/bundle.py
	$(CHANT) build $(BUILD_DIR)/clef_bundle.chs --emit-c=$(EMIT_C) || test -f $(EMIT_C)
	python3 scripts/patch_c.py $(EMIT_C)
	$(CC) $(CFLAGS) $(EMIT_C) $(SHIM_C) $(LDFLAGS) -o $(TARGET)

install: build
	install -d "$(DESTDIR)$(BINDIR)"
	install -m 755 $(TARGET) "$(DESTDIR)$(BINDIR)/$(TARGET)"

clean:
	rm -rf $(BUILD_DIR) $(TARGET)
