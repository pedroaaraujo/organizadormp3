.PHONY: all gui mcp test test-ui clean

SUITES := core_tests review_tests catalog_tests operation_tests cover_tests http_transport_tests workflow_tests service_tests mcp_tests flac_tests
FPC := fpc
LAZBUILD := lazbuild
FPC_FLAGS := -B -Cr -Co -Ci -gl -Fusrc -FUlib/tests -FEbin

all: gui mcp

gui:
	$(LAZBUILD) organizador_mp3.lpi

mcp:
	$(LAZBUILD) organizador_mp3_mcp.lpi

test: mcp
	mkdir -p lib/tests bin
	@for s in $(SUITES); do \
		echo "=== $$s ==="; \
		$(FPC) $(FPC_FLAGS) tests/$$s.lpr && ./bin/$$s || exit 1; \
	done

test-ui:
	$(LAZBUILD) tests/ui_tests.lpi
	@S=$$(mktemp /tmp/mp3org-ui-XXXXXX.json); rm -f "$$S"; \
	MP3ORG_SESSION="$$S" ./bin/ui_tests; \
	RC=$$?; rm -f "$$S"; exit $$RC

clean:
	rm -rf lib bin
