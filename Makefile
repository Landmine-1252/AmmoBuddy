LUA ?= lua5.1
LUAC ?= luac5.1
PYTHON ?= python3

.PHONY: check test package

check:
	$(LUAC) -p AmmoBuddy*.lua tests/*.lua

test: check
	$(LUA) tests/run.lua

package: test
	$(PYTHON) tools/package.py
