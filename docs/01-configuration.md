# Configuration reference

> সহজ, ধাপে ধাপে গাইড: [guide/](guide/00-shuru.md)। এই পাতা হলো প্রতিটা setting-এর বিস্তারিত তালিকা।

প্রতিটা server-এ সব কিছু থাকে `/opt/gdrive-bridge`-এ:

| ফাইল | কে বানায় | বদলায় কে |
|------|-----------|-----------|
| `docker-compose.yml` | image-এর `export` | শুধু `update.sh` (হাতে বদলাবেন না, পরের update-এ মুছে যাবে) |
| `.env` | `install.sh` (`.env.example` থেকে) | আপনি |
| `jobs.conf` | `install.sh` (`jobs.conf.example` থেকে) | আপনি |
| `docker-compose.override.yml` | (ঐচ্ছিক) আপনি | আপনি। update এটা ছোঁয় না |
| `rclone/rclone.conf` | `rclone config`, বা অন্য server থেকে কপি | rclone নিজেই (token refresh)। folder 700, ফাইল 600, owner root |

v1.0-এ `rclone.conf` ছিল `/opt/rclone/`-এ। নতুন install-এ `install.sh` সেটা নতুন জায়গায় কপি করে নেয়।
পুরোনো server-এর `.env`-এ `RCLONE_CONFIG_DIR=/opt/rclone` থাকলে সেটাই চলতে থাকে। সরাতে চাইলে
`.env`-এর লাইনটা `/opt/gdrive-bridge/rclone` করে `sh install.sh` আর `docker compose up -d` দিন।

বদলানোর পর:

```sh
cd /opt/gdrive-bridge
docker compose up -d                                  # .env বা override বদলালে
docker compose exec uploader touch /state/run-now     # jobs.conf বদলালে (restart লাগে না)
```

---

## ১. `.env` variable

নিয়ম: `KEY=value`, স্পেস থাকলে quote দিন (`"--transfers 2"`)। এটা shell script না, তাই
`$(...)` বা অন্য variable কাজ করবে না।

### এই server

| Variable | Default | মানে |
|----------|---------|------|
| `HOST_LABEL` | (নেই, দিতেই হবে) | server-এর অনন্য নাম, যেমন `server1`। `install.sh` প্রথমবার জিজ্ঞেস করে (বা `--host-label`)। Drive-এ `gdrive:servers/<HOST_LABEL>/` হয়, `last_run.json`-এর `host` হয়। শুধু অক্ষর, সংখ্যা, `.` `_` `-`। `CHANGE_ME` বা খালি থাকলে compose চালু হয় না। **চালু হওয়ার পরে বদলাবেন না।** বদলালে নতুন folder-এ upload শুরু হবে |
| `GDRIVE_BRIDGE_IMAGE` | (নেই, দিতেই হবে) | image আর তার version, যেমন `ghcr.io/shishirrsiam/gdrive-bridge:v1.5`। `:latest` দেবেন না |

### Host path

| Variable | Default | মানে |
|----------|---------|------|
| `RCLONE_CONFIG_DIR` | `/opt/gdrive-bridge/rclone` | `rclone.conf` যে folder-এ। শুধু এই folder-টা read-write mount হয় (কারণ: [06-internals](06-internals.md#৭-token-refresh)) |
| `OUTBOX_DIR` | `/srv/gdrive-outbox` | outbox root, container-এ `/outbox` |
| `OUTBOX_PROJECTS` | `misc` | `install.sh` এই নামগুলোর sub-folder বানায় (mode `2775`, owner `PUID:PGID`) |
| `STATE_DIR` | `/srv/gdrive-bridge/state` | `last_run.json` সহ state ফাইল, container-এ `/state` |
| `LOG_DIR` | `/srv/gdrive-bridge/logs` | `uploader.log`, container-এ `/logs` |
| `JOBS_FILE` | `./jobs.conf` | `jobs.conf`-এর path |
| `MOUNT_DIR` | `/mnt/gdrive` | FUSE mount কোথায় দেখা যাবে (profile `mount`) |
| `RCLONE_CACHE_DIR` | `/var/cache/rclone` | mount-এর VFS cache |

### Ownership

| Variable | Default | মানে |
|----------|---------|------|
| `PUID` / `PGID` | `install.sh` যে user চালায় তার uid/gid | outbox folder-এর owner, mount-এ ফাইলের owner |
| `UPLOADER_USER` | `0:0` | uploader container-এর user। root রাখুন: `rclone.conf` root-এর, mode 600, rclone সেটা নতুন করে লেখে। আর `path` job-এ host-এর সব ফাইল পড়তে হয় |

### Uploader

| Variable | Default | মানে |
|----------|---------|------|
| `TZ` | `Asia/Dhaka` | log আর `last_run.json`-এর সময় |
| `UPLOAD_INTERVAL` | `300` | দুই run-এর মাঝে কত সেকেন্ড |
| `MIN_AGE` | `2m` | এর চেয়ে নতুন ফাইল ধরা হয় না (`90s`, `2m`, `1h`) |
| `UPLOAD_EXCLUDES` | `*.part,*.tmp,.~*` | comma দিয়ে আলাদা rclone filter pattern, কখনো upload হয় না |
| `RCLONE_LOG_LEVEL` | `INFO` | `DEBUG`, `INFO`, `NOTICE`, `ERROR`। `NOTICE`/`ERROR`-এ `deleted_remote` গোনা যায় না |
| `RCLONE_EXTRA_FLAGS` | `--transfers 2 --tpslimit 8` (example-এ) | প্রতিটা rclone call-এ যোগ হয়। log-এ লেখা হয়, তাই কোনো secret দেবেন না |
| `LOG_MAX_BYTES` | `5242880` | `uploader.log` rotate হওয়ার আকার |
| `PATHS_INTERVAL` | `60` | `path` job-গুলো scheduled run-এ কত **মিনিট** পর পর চলবে। startup, run-now আর `--once`-এ সবসময় চলে |

### Health

| Variable | Default | মানে |
|----------|---------|------|
| `HEALTH_REMOTE` | `gdrive:` | প্রতি run-এ একবার `rclone lsd` দিয়ে remote দেখা হয়। fail করলে run `fail`। ফাঁকা = বন্ধ |
| `HEALTH_MAX_AGE` | ফাঁকা = `2 × UPLOAD_INTERVAL + 600` | শেষ সফল run এর চেয়ে পুরোনো হলে `unhealthy` (সেকেন্ড) |

### Webhook

| Variable | Default | মানে |
|----------|---------|------|
| `NOTIFY_WEBHOOK_URL` | ফাঁকা (বন্ধ) | run শেষে `last_run.json` POST হয়। URL log-এ লেখা হয় না |
| `NOTIFY_ON` | `failure` | `failure` / `change` / `always` ([04-integration](04-integration.md)) |
| `NOTIFY_AUTH_HEADER` | ফাঁকা | একটা অতিরিক্ত header, যেমন `"Authorization: Bearer abc123"` |

### Discord

| Variable | Default | মানে |
|----------|---------|------|
| `DISCORD_WEBHOOK_URL` | ফাঁকা (বন্ধ) | Discord channel-এর webhook URL। ছোট একটা লেখা মেসেজ যায় ([04-integration](04-integration.md#discord))। URL log-এ লেখা হয় না |
| `DISCORD_NOTIFY_ON` | `change` | `change`: চালু হলে, ok থেকে fail হলে, আর আবার ok হলে। `failure`: প্রতিটা fail। `always`: প্রতিটা run |

পরীক্ষা: `docker compose exec uploader /bin/sh /app/entrypoint.sh notify-test` (বা `make notify-test`)।

### Mount (profile `mount`)

| Variable | Default | মানে |
|----------|---------|------|
| `MOUNT_REMOTE` | `gdrive:` | কী mount হবে, যেমন শুধু নিজের server: `gdrive:servers/server1` |
| `MOUNT_EXTRA_FLAGS` | ফাঁকা | `rclone mount`-এ অতিরিক্ত flag, যেমন `--read-only` |

### ভেতরের variable

uploader এগুলো বোঝে, কিন্তু `docker-compose.yml` এগুলো container-এ পাঠায় না (দরকার হলে override-এ দিন):

| Variable | Default | মানে |
|----------|---------|------|
| `RUN_NOW_POLL` | `10` | কত সেকেন্ড পর পর `/state/run-now` খোঁজে |
| `LOCK_STALE_AFTER` | `21600` | এর চেয়ে পুরোনো lock বাতিল ধরা হয় (সেকেন্ড) |
| `NOTIFY_TIMEOUT` | `15` | webhook আর Discord timeout (সেকেন্ড) |
| `SLOW_CHECK_SECS` | `10` | remote check এর চেয়ে বেশি সেকেন্ড নিলে log-এ rate limit-এর hint |
| `PATHS_REMOTE` | `gdrive:` | `path` job কোন remote-এ যায় |
| `HOST_ROOT` | `/host` | container-এ host-এর `/` কোথায় mount করা |

---

## ২. `jobs.conf`

প্রতি run-এ (প্রতি `UPLOAD_INTERVAL`) ওপর থেকে নিচে পড়া হয়। `#` দিয়ে শুরু লাইন আর ফাঁকা লাইন বাদ।
লাইনের শেষে `#` comment চলবে না। একটা লাইন fail করলেও বাকিগুলো চলে।

দুই ধরনের লাইন:

### ক. `path`: host-এর ফাইল বা folder-এর ব্যাকআপ

```
path <host-এর পুরো path>
```

| দিক | আচরণ |
|-----|-------|
| কোথায় যায় | `gdrive:servers/<HOST_LABEL>/files/<path>`, যেমন `/etc/nginx` → `.../files/etc/nginx/` |
| একটা ফাইল | তার parent folder-এ: `/etc/hosts` → `.../files/etc/hosts` |
| local ফাইল | কখনো মোছে না, বদলায় না (rclone `copy`, host `/` read-only mount) |
| বদলানো ফাইল | আবার upload হয়, Drive-এর কপি বদলে যায় |
| local-এ মোছা ফাইল | Drive-এ থেকে যায় (retention নেই) |
| কখন | scheduled run-এ প্রতি `PATHS_INTERVAL` মিনিটে। startup, run-now, `--once`-এ সবসময় |
| filter | `MIN_AGE`, `UPLOAD_EXCLUDES`, আর সবসময় `rclone.conf*`। config folder path-এর ভেতরে থাকলে পুরো folder বাদ |
| space | লাইনের বাকি পুরোটাই path, তাই space চলে |
| না থাকা path | `skipped` (fail না) |
| নিষিদ্ধ (`fail`) | `/`, `/proc`, `/sys`, `/dev`, `/run`, `/var/lib/docker` আর তাদের ভেতরের যেকোনো কিছু, `/host`, `RCLONE_CONFIG_DIR`, `.` বা `..` আছে এমন path |
| `HOST_LABEL` | ঠিক না থাকলে `fail` |

`/var/lib/docker` নিষিদ্ধ, কারণ চলমান database-এর ফাইল চলার সময় কপি করলে সেটা ব্যবহারযোগ্য থাকে না।
database-এর জন্য নিজের backup container দিয়ে dump বানিয়ে সেই folder `path` দিয়ে দিন।

### খ. upload job: `move` / `copy`

```
<mode> <path_in_container> <remote_path> [retention_days]
```

| অংশ | নিয়ম |
|------|-------|
| `mode` | `move` বা `copy` |
| `path_in_container` | container-এর ভেতরের পুরো path: `/outbox`, `/outbox/<project>`, অথবা override-এ mount করা folder |
| `remote_path` | `remote:folder`, যেমন `gdrive:servers/${HOST_LABEL}/uploads` |
| `retention_days` | ঐচ্ছিক, সংখ্যা। job শেষে remote-এ এর চেয়ে পুরোনো ফাইল মোছে |

- `${HOST_LABEL}` বদলে যায় `.env`-এর মান দিয়ে। আর কোনো variable বদলায় না। `HOST_LABEL` ঠিক না থাকলে
  সেই job fail করে, কখনো shared path-এ লেখে না।
- path-এ space চলবে না।

| | `move` | `copy` |
|-|--------|--------|
| upload | হ্যাঁ | হ্যাঁ |
| local ফাইল | upload সফল হলে মুছে যায় | থেকে যায় |
| খালি sub-folder | মোছে, কিন্তু source-এর ঠিক নিচের folder-গুলো কখনো না | কিছু হয় না |
| retention | দেওয়া যায় | দেওয়া যায় |

দুটোতেই `MIN_AGE` আর `UPLOAD_EXCLUDES` খাটে। symlink সবসময় বাদ যায়।

**`path` না `copy`?** host-এর folder-এর ব্যাকআপ চাইলে `path`, কারণ সহজ, mount লাগে না, Drive-এ host-এর
ঠিকানা ধরে সাজানো থাকে। `copy` লাগে যখন অন্য remote, নিজের পছন্দের Drive folder, বা retention চাই।

### `copy` job-এর জন্য folder mount করা

`/opt/gdrive-bridge/docker-compose.override.yml` (না থাকলে বানান):

```yaml
services:
  uploader:
    volumes:
      - /srv/reports:/data/reports:ro
```

তারপর `jobs.conf`-এ `copy /data/reports gdrive:servers/${HOST_LABEL}/reports 60` আর `docker compose up -d`।
compose এই ফাইল নিজেই পড়ে, `scripts/` আর `update.sh`-ও এটা ধরে রাখে।

### উদাহরণ

```
# server-এর setting আর database dump-এর ব্যাকআপ
path /etc/nginx
path /opt/myapp/docker-compose.yml
path /var/backups/mydb

# outbox: সব project, 90 দিন
move /outbox                gdrive:servers/${HOST_LABEL}/uploads         90

# একটা project আলাদা retention-এ: সাধারণ outbox job-এর আগে দিন
move /outbox/reports        gdrive:servers/${HOST_LABEL}/uploads/reports 30
```

---

## ৩. Compose service

| Service | কখন চলে | কী করে |
|---------|---------|--------|
| `uploader` | সবসময় (`docker compose up -d`) | upload loop। `init: true`, `restart: unless-stopped`, healthcheck আছে |
| `mount` | profile `mount` (`docker compose --profile mount up -d mount`) | `MOUNT_REMOTE`-কে FUSE mount করে, host-এ `MOUNT_DIR`-এ দেখা যায়। `SYS_ADMIN`, `/dev/fuse`, `apparmor:unconfined` লাগে |
| `config` | profile `setup` (`docker compose --profile setup run --rm config`) | interactive `rclone config`। `network_mode: host`, যাতে OAuth callback `127.0.0.1:53682`-এ আসে |

সব service একই image ব্যবহার করে। docker log `json-file`, 10 MB × 3।

### Volume (uploader)

| Host | Container | Mode |
|------|-----------|------|
| `RCLONE_CONFIG_DIR` | `/config/rclone` | rw |
| `JOBS_FILE` | `/etc/gdrive-bridge/jobs.conf` | ro |
| `OUTBOX_DIR` | `/outbox` | rw |
| `STATE_DIR` | `/state` | rw |
| `LOG_DIR` | `/logs` | rw |
| `/` (পুরো host) | `/host` | **ro**, rslave (`path` job-এর জন্য) |

---

## ৪. Image command

`docker compose run --rm --no-deps uploader <command>` অথবা `docker run --rm IMAGE <command>`:

| Command | কাজ |
|---------|-----|
| `uploader` (default) | upload loop |
| `uploader --once` বা `--once` | একবার run। exit code: `0` ok, `1` কোনো job fail, `75` অন্য run চলছে |
| `mount` | FUSE mount |
| `healthcheck` | healthcheck একবার |
| `notify-test` | Discord আর webhook-এ একটা test মেসেজ |
| `token` | নিজের কম্পিউটারে browser দিয়ে Google login করে `rclone.conf` বানায়। চালাতে হয় `docker run --rm -it -p 127.0.0.1:53682:53683 -v "${PWD}:/config/rclone" IMAGE token` দিয়ে ([guide/02](guide/02-token-on-your-computer.md)) |
| `export [DIR]` | deploy ফাইল `DIR`-এ (default `/out`) কপি। `.env`, `jobs.conf`, `rclone/`, override ছোঁয় না |
| `version` | image version |
| অন্য যেকোনো কিছু | সরাসরি `rclone`-এ যায়: `lsd gdrive:`, `about gdrive:`, `copy ...`, `config` ... |
