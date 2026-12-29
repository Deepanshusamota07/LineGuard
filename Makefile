.PHONY: build test
build:
	bash lineguard.sh --build

test: build
	bash -n lineguard.sh
	bash -n tests/run.sh
	bash tests/run.sh
