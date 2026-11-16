# Offline gates. Inside `nix develop` the tools are on PATH; the live shell confirms behaviour.
.PHONY: check lint helper watcher luau

check: lint helper watcher luau

lint:
	shellcheck bin/dropkitty
	luau-analyze --definitions=noctalia.d.luau service.luau widget.luau launcher.luau
	python3 -m py_compile bin/dropkitty-watcher.py && rm -rf bin/__pycache__

watcher:
	python3 -B tests/watcher_test.py

helper:
	bats tests/helper.bats

luau:
	scripts/run-luau-specs.sh
