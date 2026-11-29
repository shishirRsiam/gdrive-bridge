# gdrive-bridge development. Server commands live in deploy/Makefile.
SHELL := /bin/sh
IMAGE ?= gdrive-bridge:dev

.PHONY: help image lint test check-secrets release

help:
	@echo "image          build the image locally ($(IMAGE))"
	@echo "lint           check-secrets + shellcheck + compose config"
	@echo "test           end-to-end tests against a freshly built image (no Google)"
	@echo "release V=v1.0 tag and push; GitHub Actions tests, builds and pushes to ghcr.io"

image:
	docker build --build-arg VERSION=dev -t $(IMAGE) .

check-secrets:
	sh scripts/check-secrets.sh

lint: check-secrets
	sh scripts/lint.sh

test:
	sh tests/run.sh

release:
	@test -n "$(V)" || { echo "usage: make release V=v1.0"; exit 1; }
	@git diff --quiet && git diff --cached --quiet || { echo "commit your changes first"; exit 1; }
	git tag -a $(V) -m "gdrive-bridge $(V)"
	git push origin $(V)
