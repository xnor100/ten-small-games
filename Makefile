PORT ?= 8123
GAMES := $(patsubst games/%.wat,build/%.wasm,$(wildcard games/*.wat))
TESTS := $(patsubst games/%.wat,test-%,$(wildcard games/*.wat))

all: $(GAMES)

# WAT has no include, so each module is core.wat + one game, wrapped here
build/%.wasm: games/%.wat core.wat
	@mkdir -p build
	@{ echo "(module"; cat core.wat $<; echo ")"; } > build/$*.wat
	wat2wasm build/$*.wat -o $@

.PHONY: all run test clean $(TESTS)
run: all
	@echo "http://127.0.0.1:$(PORT)"
	python3 -m http.server $(PORT) --bind 127.0.0.1

# Tests are independent: make -j8 test
test: $(TESTS)
$(TESTS): test-%: build/%.wasm
	@node test.mjs $*

clean:
	rm -rf build
