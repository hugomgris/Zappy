.DEFAULT_GOAL := all
OPENSSL_DIR ?= /usr
PROFILE ?= debug
GODOT ?= godot
GODOT_PRESET ?= Linux
GUI_DIR ?= gui/zappy
PYTHON ?= python3

.PHONY: all native server client gfx clean fclean re test check-core check-build run-server

# Do not silently skip the mandatory graphical artifact if Godot is unavailable.
all: native gfx
native: server client

server:
	+$(MAKE) -C server all OPENSSL_DIR="$(OPENSSL_DIR)"
	@mkdir -p bin
	@cmp -s server/zappy bin/server || cp server/zappy bin/server

client:
	+$(MAKE) -C client all PROFILE="$(PROFILE)" OPENSSL_DIR="$(OPENSSL_DIR)"
	@mkdir -p bin
	@cmp -s client/client bin/client || cp client/client bin/client

gfx:
	$(PYTHON) tools/export_gui.py --godot "$(GODOT)" --project "$(GUI_DIR)" --preset "$(GODOT_PRESET)" --output bin/gfx

clean:
	+$(MAKE) -C server clean
	+$(MAKE) -C client clean

fclean:
	+$(MAKE) -C server fclean
	+$(MAKE) -C client fclean
	@rm -f bin/server bin/client bin/gfx bin/gfx.pck bin/.gfx-inputs

# Recipe sequencing also holds under make -j.
re:
	+$(MAKE) fclean
	+$(MAKE) all

test: check-core
check-core: native
	+$(MAKE) -C server test-unit test OPENSSL_DIR="$(OPENSSL_DIR)"
	$(PYTHON) tests/server/core_protocol_test.py
	$(PYTHON) tests/server/hatch_capacity_test.py
	+$(MAKE) -C client test PROFILE="$(PROFILE)" OPENSSL_DIR="$(OPENSSL_DIR)"
	+$(MAKE) -C client test-pipeline test-hatch-timing test-displacement-recovery test-reply-ownership test-broadcast-steering PROFILE="$(PROFILE)" OPENSSL_DIR="$(OPENSSL_DIR)"
	$(PYTHON) client/tests/regression/delayed_reply_test.py
	$(PYTHON) client/tests/regression/displacement_socket_test.py
	$(PYTHON) client/tests/regression/pipeline_socket_test.py
	$(PYTHON) client/tests/regression/incantation_overlap_test.py

check-build:
	$(PYTHON) tests/build/build_contract_test.py

# Preserve the existing server working-directory and paused-start contract.
run-server: server
	cd server && ../bin/server $(ARGS)

# Explicit bounded acceptance: 40 actual native AI processes, Linux/WSL.
test-native-acceptance: native
	$(PYTHON) tests/acceptance/native_acceptance.py $(ACCEPTANCE_ARGS)

.PHONY: test-native-acceptance
