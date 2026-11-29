# Configuration reference

প্রতিটা server-এ তিনটা ফাইল দিয়ে সব নিয়ন্ত্রণ হয়:

| ফাইল | কোথায় | কে বানায় | বদলায় কে |
|------|--------|-----------|-----------|
| `docker-compose.yml` | `/opt/gdrive-bridge/` | image-এর `export` | শুধু `update.sh` (হাতে বদলাবেন না, পরের update-এ মুছে যাবে) |
| `.env` | `/opt/gdrive-bridge/` | `install.sh` (`.env.example` থেকে) | আপনি |
| `jobs.conf` | `/opt/gdrive-bridge/` | `install.sh` (`jobs.conf.example` থেকে) | আপনি |
| `rclone.conf` | `/opt/rclone/` | `rclone config` বা অন্য server থেকে কপি | rclone নিজেই (token refresh) |

`.env` বা `jobs.conf` বদলানোর পর:

```sh
cd /opt/gdrive-bridge
docker compose up -d              # .env বদলালে (container নতুন করে বানায়)
docker compose exec uploader touch /state/run-now   # jobs.conf বদলালে (প্রতি run-এ নতুন করে পড়ে, restart লাগে না)
```

---

## ১. `.env` variable

`.env`-এ মান লেখার নিয়ম: `KEY=value`, স্পেস থাকলে quote দিন (`"--transfers 2"`)।
এটা shell script না, তাই `$(...)` বা অন্য variable কাজ করবে না।

### এই server

| Variable | Default | মানে |
|----------|---------|------|
| `HOST_LABEL` | (নেই, দিতেই হবে) | server-এর অনন্য নাম, যেমন `server1`। Drive-এ `gdrive:servers/<HOST_LABEL>/` folder হয়, আর `last_run.json`-এর `host` হয়। শুধু অক্ষর, সংখ্যা, `.` `_` `-`। `CHANGE_ME` বা খালি থাকলে compose চালু হয় না। **চালু হওয়ার পরে বদলালে** নতুন folder-এ upload শুরু হবে, আর পুরোনো folder-এর retention বন্ধ হয়ে যাবে |
| `GDRIVE_BRIDGE_IMAGE` | (নেই, দিতেই হবে) | image আর তার version, যেমন `ghcr.io/shishirrsiam/gdrive-bridge:v1.0`। `:latest` দেবেন না |

### Host path

| Variable | Default | মানে |
|----------|---------|------|
| `RCLONE_CONFIG_DIR` | `/opt/rclone` | `rclone.conf` যে folder-এ। পুরো folder read-write mount হয় (কারণ [internals.md](06-internals.md#token-refresh)) |
| `OUTBOX_DIR` | `/srv/gdrive-outbox` | outbox root, container-এ `/outbox` |
| `OUTBOX_PROJECTS` | `odoo,pg,misc` | `install.sh` এই নামগুলোর sub-folder বানায় (mode `2775`, owner `PUID:PGID`) |
| `PG_BACKUP_DIR` | `/var/backups/postgres` | postgres-backup-local-এর output, container-এ `/pg-backups` (read-only) |
| `STATE_DIR` | `/srv/gdrive-bridge/state` | `last_run.json` সহ state ফাইল, container-এ `/state` |
| `LOG_DIR` | `/srv/gdrive-bridge/logs` | `uploader.log`, container-এ `/logs` |
| `JOBS_FILE` | `./jobs.conf` | `jobs.conf`-এর path (`/opt/gdrive-bridge`-এর সাপেক্ষে, অথবা পুরো path) |
| `MOUNT_DIR` | `/mnt/gdrive` | FUSE mount কোথায় দেখা যাবে (profile `mount`) |
| `RCLONE_CACHE_DIR` | `/var/cache/rclone` | mount-এর VFS cache |

### Ownership

| Variable | Default | মানে |
|----------|---------|------|
| `PUID` / `PGID` | `install.sh` যে user চালায় তার uid/gid | outbox folder-এর owner, mount-এ ফাইলের owner |
| `UPLOADER_USER` | `0:0` | uploader container-এর user। root রাখুন: `rclone.conf` root-এর, mode 600, আর rclone সেটা নতুন করে লেখে। test-এ শুধু নিজের uid দেওয়া হয় |

### Uploader

| Variable | Default | মানে |
|----------|---------|------|
| `TZ` | `Asia/Dhaka` | log, `last_run.json`-এর সময়ের timezone |
| `UPLOAD_INTERVAL` | `300` | দুই run-এর মাঝে কত সেকেন্ড |
| `MIN_AGE` | `2m` | এর চেয়ে নতুন ফাইল ধরা হয় না (rclone-এর format: `90s`, `2m`, `1h`) |
| `UPLOAD_EXCLUDES` | `*.part,*.tmp,.~*` | comma দিয়ে আলাদা করা rclone filter pattern। এগুলো কখনো upload হয় না, local-এও থেকে যায়। ফাঁকা রাখলে কিছুই বাদ যায় না |
| `RCLONE_LOG_LEVEL` | `INFO` | `DEBUG`, `INFO`, `NOTICE`, `ERROR`। `NOTICE` বা `ERROR` হলে `deleted_remote` গোনা যায় না |
| `RCLONE_EXTRA_FLAGS` | `--transfers 2 --tpslimit 8` (example-এ) | প্রতিটা rclone call-এ যোগ হয়। log-এ লেখা হয়, তাই কোনো secret দেবেন না। উদাহরণ: `--bwlimit 4M`, `--drive-chunk-size 64M` |
| `LOG_MAX_BYTES` | `5242880` | `uploader.log` এর চেয়ে বড় হলে `.1`-এ সরে (`.1`, `.2` পর্যন্ত থাকে)। docker log আলাদা: প্রতিটা service 10 MB × 3 |

### Health

| Variable | Default | মানে |
|----------|---------|------|
| `HEALTH_REMOTE` | `gdrive:` | প্রতি run-এ একবার `rclone lsd` দিয়ে দেখা হয় remote ঠিক আছে কি না। fail করলে পুরো run `fail`। ফাঁকা রাখলে check হয় না |
| `HEALTH_MAX_AGE` | ফাঁকা = `2 × UPLOAD_INTERVAL + 600` | শেষ সফল run এর চেয়ে পুরোনো হলে container `unhealthy` (সেকেন্ডে) |

### Webhook

| Variable | Default | মানে |
|----------|---------|------|
| `NOTIFY_WEBHOOK_URL` | ফাঁকা (বন্ধ) | run শেষে `last_run.json` এখানে POST হয়। URL log-এ লেখা হয় না |
| `NOTIFY_ON` | `failure` | `failure`: শুধু fail হলে। `change`: status আগের run থেকে বদলালে (প্রথম run-এও)। `always`: প্রতি run-এ |
| `NOTIFY_AUTH_HEADER` | ফাঁকা | একটা অতিরিক্ত header, যেমন `"Authorization: Bearer abc123"` |

format আর endpoint-এর নিয়ম: [integration.md](04-integration.md)।

### Mount (profile `mount`)

| Variable | Default | মানে |
|----------|---------|------|
| `MOUNT_REMOTE` | `gdrive:` | কোন remote / folder mount হবে, যেমন শুধু নিজের server: `gdrive:servers/server1` |
| `MOUNT_EXTRA_FLAGS` | ফাঁকা | `rclone mount`-এ অতিরিক্ত flag, যেমন `--read-only` |

### Restore test

| Variable | Default | মানে |
|----------|---------|------|
| `RESTORE_REMOTE` | ফাঁকা = `gdrive:servers/<HOST_LABEL>/pg-backups/daily` | কোথা থেকে newest dump নেবে |
| `PG_COMPOSE_FILE` | `/path/to/odoo-project/docker-compose.yml` | Postgres যে প্রজেক্টে চলে তার compose ফাইল |
| `PG_SERVICE` | `db` | সেই compose-এ Postgres service-এর নাম |
| `PG_USER` | `odoo` | যে user দিয়ে `CREATE DATABASE` আর restore হবে |
| `PG_DB` | `CHANGE_ME` | **production** DB-র নাম। script এই নামে কখনো লিখবে না। এটা না দিলে `--into-db` চলবে না |

### ভেতরের variable (সাধারণত বদলাতে হয় না)

এগুলো uploader script বোঝে, কিন্তু `docker-compose.yml` এগুলো container-এ পাঠায় না।
বদলাতে চাইলে compose-এ যোগ করতে হবে।

| Variable | Default | মানে |
|----------|---------|------|
| `RUN_NOW_POLL` | `10` | কত সেকেন্ড পর পর `/state/run-now` খোঁজে |
| `LOCK_STALE_AFTER` | `21600` (৬ ঘণ্টা) | এর চেয়ে পুরোনো lock বাতিল ধরা হয় |
| `NOTIFY_TIMEOUT` | `15` | webhook-এর timeout, সেকেন্ডে |

---

## ২. `jobs.conf`

প্রতি লাইনে একটা job:

```
<mode> <path_in_container> <remote_path> [retention_days]
```

| অংশ | নিয়ম |
|------|-------|
| `mode` | `move` বা `copy` |
| `path_in_container` | container-এর ভেতরের পুরো path: `/outbox`, `/outbox/odoo`, `/pg-backups/daily` ... (`/pg-backups` read-only, তাই সেখানে শুধু `copy`) |
| `remote_path` | `remote:folder`, যেমন `gdrive:servers/${HOST_LABEL}/uploads` |
| `retention_days` | ঐচ্ছিক, শুধু সংখ্যা। job শেষে remote-এ এর চেয়ে পুরোনো ফাইল মোছে |

- `#` দিয়ে শুরু হওয়া লাইন আর ফাঁকা লাইন বাদ যায়। লাইনের শেষে `#` comment চলবে না।
- path-এ স্পেস চলবে না।
- `${HOST_LABEL}` লেখাটা `.env`-এর `HOST_LABEL` দিয়ে বদলে যায়। আর কোনো variable বদলায় না।
  `HOST_LABEL` ঠিক না থাকলে যে job-এ `${HOST_LABEL}` আছে সেটা fail করে, কখনো
  shared path-এ লেখে না।
- job চলে ওপর থেকে নিচে। একটা fail করলে বাকিগুলো চলতে থাকে।
- ফাইল প্রতি run-এ নতুন করে পড়া হয়, restart লাগে না।

### `move` আর `copy`-এর পার্থক্য

| | `move` | `copy` |
|-|--------|--------|
| upload | হ্যাঁ | হ্যাঁ |
| local ফাইল | upload সফল হলে মুছে যায় | থেকে যায় |
| খালি sub-folder | মুছে যায়, কিন্তু source-এর ঠিক নিচের folder-গুলো (`odoo/`, `pg/`) কখনো না | কিছু হয় না |
| কোথায় | outbox | Postgres dump (local ফাইল backup container নিজে মোছে) |

দুটোতেই `MIN_AGE` আর `UPLOAD_EXCLUDES` খাটে। symlink সবসময় বাদ যায়।

### উদাহরণ

```
# outbox: সব project, 90 দিন
move /outbox                gdrive:servers/${HOST_LABEL}/uploads             90

# Postgres daily dump, 60 দিন
copy /pg-backups/daily      gdrive:servers/${HOST_LABEL}/pg-backups/daily    60

# (ঐচ্ছিক) মাসিক dump বেশি দিন রাখতে, যেমন 13 মাস। একই dump মাসে একবার
# daily/ আর monthly/ দুই জায়গাতেই যায়, তাই মাসে একটা dump-এর জায়গা বেশি লাগে।
copy /pg-backups/monthly    gdrive:servers/${HOST_LABEL}/pg-backups/monthly  400

# শুধু একটা project আলাদা retention-এ চাইলে, সেটাকে সাধারণ outbox job-এর আগে দিন
move /outbox/odoo           gdrive:servers/${HOST_LABEL}/uploads/odoo        30
```

শেষ উদাহরণে `/outbox/odoo` আগে ফাঁকা হয়ে যায়, তাই পরের `move /outbox` job ওটায় আর কিছু
পায় না। কিন্তু `move /outbox ... 90`-এর retention `uploads/odoo/`-এর ফাইলেও চলে (90 দিন)।
তাতে 30 দিনের নিয়মে কোনো সমস্যা হয় না, কারণ সেগুলো আগেই মুছে যায়।

---

## ৩. Compose service

| Service | কখন চলে | কী করে |
|---------|---------|--------|
| `uploader` | সবসময় (`docker compose up -d`) | upload loop। `init: true`, `restart: unless-stopped`, healthcheck আছে |
| `mount` | profile `mount` (`docker compose --profile mount up -d mount`) | `MOUNT_REMOTE`-কে `/data`-তে FUSE mount করে, host-এ `MOUNT_DIR`-এ দেখা যায়। `SYS_ADMIN`, `/dev/fuse`, `apparmor:unconfined` লাগে |
| `config` | profile `setup` (`docker compose --profile setup run --rm config`) | interactive `rclone config`। `network_mode: host`, যাতে OAuth callback `127.0.0.1:53682`-এ আসে |

সব service একই image (`GDRIVE_BRIDGE_IMAGE`) ব্যবহার করে। প্রতিটার docker log
`json-file`, 10 MB × 3।

### Volume (uploader)

| Host | Container | Mode |
|------|-----------|------|
| `RCLONE_CONFIG_DIR` | `/config/rclone` | rw |
| `JOBS_FILE` | `/etc/gdrive-bridge/jobs.conf` | ro |
| `OUTBOX_DIR` | `/outbox` | rw |
| `PG_BACKUP_DIR` | `/pg-backups` | ro |
| `STATE_DIR` | `/state` | rw |
| `LOG_DIR` | `/logs` | rw |

---

## ৪. Image command

image-এর entrypoint প্রথম argument দেখে কাজ বেছে নেয়। `docker compose run --rm --no-deps uploader <command>`
অথবা `docker run --rm IMAGE <command>` দিয়ে চালানো যায়।

| Command | কাজ |
|---------|-----|
| `uploader` (default) | upload loop |
| `uploader --once` বা `--once` | একবার run করে বের হয়ে যায়। exit code: `0` ok, `1` কোনো job fail, `75` অন্য run চলছে |
| `mount` | FUSE mount |
| `filestore` | Odoo filestore sidecar |
| `healthcheck` | healthcheck একবার চালায় |
| `export [DIR]` | deploy ফাইলগুলো `DIR`-এ (default `/out`) কপি করে। `.env`, `jobs.conf` ছোঁয় না |
| `version` | image version |
| অন্য যেকোনো কিছু | সরাসরি `rclone`-এ যায়: `lsd gdrive:`, `about gdrive:`, `config`, `listremotes` ... |

---

## ৫. Filestore sidecar-এর variable

[deploy/examples/odoo-filestore/compose.snippet.yml](../deploy/examples/odoo-filestore/compose.snippet.yml)
| Variable | Default | মানে |
|----------|---------|------|
| `ODOO_DB` | (দিতেই হবে) | DB-র নাম = `/var/lib/odoo/filestore/`-এর ভেতরের folder |
| `BACKUP_TIME` | `02:30` | রোজ কখন (container-এর `TZ` অনুযায়ী) |
| `RUN_ON_START` | `false` | `true` হলে চালু হওয়ার সাথে সাথে একবার |
| `FILESTORE_ROOT` | `/var/lib/odoo/filestore` | |
| `OUT_DIR` | `/outbox` | |
| `STATE_FILE` | `/state/last-day` | শেষ কোন দিন backup হয়েছে, যাতে restart-এর পর একই দিনে দুবার না হয় |

backup fail করলে সেই দিনের জন্য আর চেষ্টা করে না, পরের দিন আবার চেষ্টা করে।
