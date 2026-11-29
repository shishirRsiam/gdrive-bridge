# gdrive-bridge. Run `make help` for the list.
SHELL := /bin/sh
DC := docker compose

.PHONY: help setup up down logs status run-now login config mount-up mount-down \
        ls restore-test cleanup-test-file check-secrets lint test

help:
	@echo "setup          create folders, check rclone.conf and remote (sudo)"
	@echo "up / down      start / stop the uploader"
	@echo "logs           follow uploader logs"
	@echo "status         last run, containers, last log lines"
	@echo "run-now        trigger an upload run within 10 s"
	@echo "login          re-login the gdrive remote (SSH tunnel, see README)"
	@echo "config         full interactive rclone config"
	@echo "mount-up/down  start / stop the optional FUSE mount at MOUNT_DIR"
	@echo "ls [P=path]    list the remote"
	@echo "restore-test   download newest dump and gzip -t it (ARGS='--into-db --cleanup')"
	@echo "lint / test    shellcheck + compose config / end-to-end tests (no Google)"

setup:
	sh scripts/setup.sh

up:
	$(DC) up -d uploader

down:
	$(DC) --profile mount down

logs:
	$(DC) logs -f --tail 100 uploader

status:
	sh scripts/status.sh

run-now:
	$(DC) exec -T uploader touch /state/run-now
	@echo "run requested; watch with: make logs"

# Token expired / revoked: refresh the gdrive remote through the SSH tunnel.
login:
	$(DC) --profile setup run --rm config config reconnect gdrive:

config:
	$(DC) --profile setup run --rm config

mount-up:
	$(DC) --profile mount up -d mount

mount-down:
	$(DC) --profile mount stop mount
	$(DC) --profile mount rm -f mount

ls:
	sh scripts/drive-ls.sh $(P)

restore-test:
	sh scripts/restore-test.sh $(ARGS)

cleanup-test-file:
	sh scripts/cleanup-test-file.sh

check-secrets:
	sh scripts/check-secrets.sh

lint: check-secrets
	sh scripts/lint.sh

test:
	sh tests/run.sh
