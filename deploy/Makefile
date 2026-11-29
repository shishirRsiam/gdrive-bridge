# Server shortcuts for gdrive-bridge (optional: every target is a plain command,
# see README). Run inside /opt/gdrive-bridge.
SHELL := /bin/sh
DC := docker compose

.PHONY: help install up down logs status run-now notify-test login config mount-up mount-down \
        ls cleanup-test-file update version

help:
	@echo "install        check/create .env, jobs.conf, folders, rclone.conf, pull image"
	@echo "up / down      start / stop"
	@echo "logs           follow uploader logs"
	@echo "status         last run, containers, last log lines"
	@echo "run-now        trigger an upload run within 10 s"
	@echo "notify-test    send a test message to Discord / the webhook"
	@echo "login          re-login the gdrive remote (SSH tunnel, see README)"
	@echo "config         full interactive rclone config"
	@echo "mount-up/down  optional FUSE mount at MOUNT_DIR"
	@echo "ls [P=path]    list the remote"
	@echo "update V=v1.3  switch to another image version"

install:
	sh install.sh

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

notify-test:
	$(DC) exec -T uploader /bin/sh /app/entrypoint.sh notify-test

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

cleanup-test-file:
	sh scripts/cleanup-test-file.sh

update:
	sh scripts/update.sh $(V)

version:
	@cat VERSION 2>/dev/null || echo unknown
	@$(DC) run --rm -T --no-deps uploader version
