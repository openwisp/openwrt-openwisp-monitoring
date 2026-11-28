#!/bin/bash
# Install the host and Python dependencies used by CI and reviews.
set -e

if [ "${CI_SYSTEM_DEPS_ONLY:-0}" = 1 ]; then
	# Review hosts must not build third-party source as root.
	sudo apt-get update
	sudo apt-get install -y lua5.1 lua-unit lua-cjson luarocks
	exit 0
fi
if [ "${CI_SYSTEM_DEPS_READY:-0}" = 1 ]; then
	luarocks --tree "$HOME/.local" --lua-version 5.1 install luacov
else
	sudo ./install-dev.sh
fi
python -m pip install --upgrade -r requirements-test.txt
