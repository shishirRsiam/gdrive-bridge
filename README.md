# gdrive-bridge

**English summary.** gdrive-bridge gives every Docker Compose project on this
server one simple way to send files to Google Drive with rclone.
Projects drop finished files into an **outbox** folder. An always-on
**uploader** container moves them to Drive, copies the Postgres dumps, and
applies retention. After each run it writes a status file
(`last_run.json`, also sent to an optional webhook), and the container
healthcheck uses it. An optional **FUSE mount** lets you browse Drive at
`/mnt/gdrive`. The repo includes examples for a daily Postgres dump and an
Odoo filestore backup. The tests run without Google access.

---

## সূচিপত্র

1. [এটা কী করে](#১-এটা-কী-করে)
2. [আর্কিটেকচার](#২-আর্কিটেকচার)
3. [সার্ভারে প্রথমবার সেটআপ](#৩-সার্ভারে-প্রথমবার-সেটআপ)
4. [অন্য compose প্রজেক্ট কীভাবে ব্যবহার করবে](#৪-অন্য-compose-প্রজেক্ট-কীভাবে-ব্যবহার-করবে)
5. [Postgres ব্যাকআপ যোগ করা](#৫-postgres-ব্যাকআপ-যোগ-করা)
6. [Odoo filestore ব্যাকআপ](#৬-odoo-filestore-ব্যাকআপ)
7. [Retention ও Drive quota](#৭-retention-ও-drive-quota)
8. [Restore test](#৮-restore-test)
9. [SSH tunnel দিয়ে আবার login](#৯-ssh-tunnel-দিয়ে-আবার-login)
10. [Troubleshooting](#১০-troubleshooting)
11. [Security](#১১-security)
12. [Status, webhook, tests](#১২-status-webhook-tests)

---

## ১. এটা কী করে

- **uploader** (সবসময় চালু): প্রতি `UPLOAD_INTERVAL` সেকেন্ডে (default 300)
  `jobs.conf` পড়ে প্রতিটা job ক্রমানুসারে চালায়।
  - `move`: outbox থেকে Drive-এ পাঠায়। upload সফল হলে তবেই local ফাইল মুছে যায়।
  - `copy`: Drive-এ পাঠায়, local ফাইল থেকে যায় (Postgres dump-এর জন্য)।
  - `retention_days` দিলে Drive-এ N দিনের পুরোনো ফাইল মুছে দেয়।
- `*.part`, `*.tmp`, `.~*` ফাইল আর `MIN_AGE`-এর (default 2m) চেয়ে নতুন ফাইল
  কখনো upload হয় না, যাতে অর্ধেক লেখা ফাইল না যায়।
- একটা job fail করলেও বাকি job চলে। lock থাকায় দুটো run একসাথে চলে না।
- প্রতি run-এর পরে `/state/last_run.json` লেখা হয়। `NOTIFY_WEBHOOK_URL` দিলে
  এই JSON-টাই POST করা হয় (ভবিষ্যতে Odoo / Gemten ERP / GIED এটা নিয়ে রেকর্ড রাখতে পারবে)।
- **mount** (ঐচ্ছিক, profile `mount`): `gdrive:` কে host-এর `/mnt/gdrive`-এ FUSE mount করে।
- **config** (profile `setup`): `rclone config` / আবার login করার জন্য।

## ২. আর্কিটেকচার

```
  other compose projects on this server
  +------------------+  +-----------------+  +---------------------------+
  | odoo-filestore-  |  | any-app         |  | pg-backup                 |
  | backup (sidecar) |  | (your project)  |  | (postgres-backup-local)   |
  +--------+---------+  +--------+--------+  +-------------+-------------+
           | tar -> .part -> rename           | pg_dump @daily
           v                     v                         v
  /srv/gdrive-outbox/odoo   /srv/gdrive-outbox/<app>   /var/backups/postgres/
           |                     |                       daily/ weekly/ monthly/ last/
           +----------+----------+                         |
                      | move (every 5 min)                 | copy (daily/ only)
                      v                                    v
           +--------------------------------------------------------+
           |  uploader  (rclone, jobs.conf, lock, retention)        |
           |  -> /state/last_run.json -> healthcheck, webhook (ERP) |
           +---------------------------+----------------------------+
                                       |
                                       v
                    Google Drive  (remote "gdrive:", scope drive.file)
                      uploads/<project>/...     pg-backups/daily/...
                                       ^
                                       | optional: mount (FUSE, read/browse)
                                       |
                    /mnt/gdrive  --(:rslave)-->  other containers
```

## ৩. সার্ভারে প্রথমবার সেটআপ

ধরে নেওয়া হচ্ছে: `gdrive` remote আগে থেকেই আছে (`/opt/rclone/rclone.conf`,
scope `drive.file`) আর `gdrive:pg-backups`-এ test upload কাজ করেছে।
**remote আবার বানাবেন না।**

```sh
# 1. repo clone (যেমন /opt/gdrive-bridge)
ssh -p <ssh-port> <user>@<server-ip>
sudo git clone <repo-url> /opt/gdrive-bridge && sudo chown -R "$USER": /opt/gdrive-bridge
cd /opt/gdrive-bridge

# 2. .env বানান ও দেখুন (PUID/PGID = `id -u` / `id -g`)
cp .env.example .env && chmod 600 .env
nano .env

# 3. setup: ফোল্ডার বানায়, rclone.conf (mode 600) ও gdrive remote চেক করে
make setup

# 4. চালু করুন
make up
make status          # last_run.json, docker compose ps, শেষ 20 লাইন log
make logs            # live log

# 5. পরীক্ষা: একটা ফাইল outbox-এ দিন, তারপর এখনই run করান
echo test > /srv/gdrive-outbox/misc/hello.txt
touch -d '5 minutes ago' /srv/gdrive-outbox/misc/hello.txt   # MIN_AGE পার করাতে
make run-now
make ls P=uploads    # Drive-এ দেখুন

# 6. পুরোনো test ফাইলটা মুছুন (একবারই)
make cleanup-test-file     # gdrive:pg-backups/test.txt
```

`setup.sh` একাধিকবার চালানো নিরাপদ। এটা token বা config-এর লেখা কখনো দেখায় না।

## ৪. অন্য compose প্রজেক্ট কীভাবে ব্যবহার করবে

উদাহরণ: [examples/any-app/compose.snippet.yml](examples/any-app/compose.snippet.yml)

### Outbox (ব্যাকআপ / export-এর জন্য এটাই ব্যবহার করুন)

```yaml
services:
  myapp:
    user: "1000:1000"                         # = PUID:PGID
    volumes:
      - /srv/gdrive-outbox/myapp:/export
```

- আগে `.env`-এর `OUTBOX_PROJECTS`-এ `myapp` যোগ করে `make setup` চালান।
  ফোল্ডারটা `2775` (group-writable, setgid) হবে।
- ফাইল লিখুন `name.part` নামে, শেষ হলে `mv` দিয়ে আসল নামে আনুন।
- uploader ফাইলটা `gdrive:uploads/myapp/`-এ নিয়ে local কপি মুছে দেবে।
  `myapp/` ফোল্ডারটা কখনো মোছা হয় না (ভেতরের খালি sub-folder মোছা হয়)।

### Mount (দেখা, পড়া, হালকা কাজ)

```yaml
    volumes:
      - /mnt/gdrive:/gdrive:rslave
```

- `make mount-up` দিয়ে চালু করুন।
- **পুরো `/mnt/gdrive` bind করুন, কোনো sub-folder না।** mount restart হলে
  `rslave` নতুন mount-টা container-এ পৌঁছে দেয়। sub-folder bind করলে container
  পুরোনো, মরা mount-এই আটকে থাকে।
- mount **ব্যাকআপ লেখার জন্য নয়**: network-এর সমস্যায় লেখা আধা-আধি থেকে যেতে
  পারে, আর ভুলটা জানাও যায় না। লেখার জন্য outbox ব্যবহার করুন।
- scope `drive.file` হওয়ায় শুধু rclone-এর বানানো ফাইলই দেখা যায়।
  Drive-এ হাতে upload করা ফাইল দেখা যাবে না।

## ৫. Postgres ব্যাকআপ যোগ করা

ফাইল: [examples/postgres-backup/compose.snippet.yml](examples/postgres-backup/compose.snippet.yml)

এই service-টা gdrive-bridge-এ না, **Postgres যে প্রজেক্টে চলে (Odoo/ERP) সেখানে**
যোগ করতে হবে।

1. সঠিক নামগুলো খুঁজুন (ওই প্রজেক্টের ফোল্ডারে, `db` এর জায়গায় আসল service নাম):
   ```sh
   docker compose ps                                   # service নাম
   docker compose exec db postgres --version           # major version, যেমন 16
   docker compose exec db env | grep POSTGRES_USER     # user (Odoo-তে সাধারণত odoo)
   docker compose exec db psql -U <user> -l            # database তালিকা
   ```
2. ওই প্রজেক্টের `.env`-এ লিখুন: `PG_MAJOR`, `PG_BACKUP_HOST` (service নাম),
   `PG_BACKUP_DB`, `PG_BACKUP_USER`। password আগে থেকে থাকা `POSTGRES_PASSWORD`
   থেকে আসবে অথবা `POSTGRES_PASSWORD_FILE` থেকে। inline password কখনো লিখবেন না।
3. image tag (`PG_MAJOR`) server-এর version-এর **সমান বা বড়** হতে হবে।
4. `docker compose up -d pg-backup`। প্রথম dump দেখতে চাইলে:
   `docker compose exec pg-backup /backup.sh`।

**কেন শুধু `daily/` upload হয়:** `prodrigestivill/postgres-backup-local` প্রথমে
dump-টা `last/`-এ লেখে, তারপর একই ফাইল **hard link** করে `daily/`, `weekly/`,
`monthly/`-এ রাখে। তিনটাই upload করলে Drive-এ প্রতিটা dump তিনবার জমা হত।
এছাড়া `last/` আর `daily/`-এ `<db>-latest.sql.gz` নামে একটা **symlink** থাকে।
uploader symlink এড়িয়ে যায় (`--skip-links`, কখনো `--copy-links` নয়)।
Drive-এ আরো পুরোনো কপি রাখতে চাইলে `jobs.conf`-এ retention বাড়ান।

## ৬. Odoo filestore ব্যাকআপ

ফাইল: [examples/odoo-filestore/](examples/odoo-filestore/)

DB dump-এ attachment থাকে না। সেগুলো থাকে filestore-এ
(`/var/lib/odoo/filestore/<db>`)। sidecar-টা প্রতিদিন `FILESTORE_BACKUP_TIME`-এ
(default 02:30, Asia/Dhaka)
`odoo-filestore-<db>-YYYYmmdd-HHMM.tar.gz` বানিয়ে `/srv/gdrive-outbox/odoo/`-এ রাখে।
আগে `.part` নামে লেখে, শেষ হলে rename করে, তাই uploader কখনো অর্ধেক ফাইল নেয় না।

Odoo প্রজেক্টের `.env`-এ দিন: `ODOO_DB`, `ODOO_DATA_VOLUME` (Odoo service যে volume
`/var/lib/odoo`-তে mount করে), `GDRIVE_BRIDGE_DIR=/opt/gdrive-bridge`।
filestore read-only mount হয়। সময়টা Postgres dump-এর কাছাকাছি রাখুন।

## ৭. Retention ও Drive quota

| মোড | কী করে | কোথায় ব্যবহার |
|------|---------|----------------|
| `move` | upload, তারপর local ফাইল মুছে দেয় | outbox |
| `copy` | upload, local ফাইল থাকে | Postgres dump (local retention backup container দেখে) |
| `sync` | (রাখা হয়নি) Drive-কে local-এর হুবহু কপি বানায় | local-এ ফাইল মুছলে Drive থেকেও মুছে যায়। ভুল করে local মুছলে ব্যাকআপও যায়, তাই ইচ্ছে করে রাখা হয়নি |

- `retention_days` থাকলে job শেষে: `rclone delete <remote> --min-age Nd`, তারপর
  `rclone rmdirs <remote> --leave-root`।
- বয়স মাপা হয় ফাইলের **modification time** দিয়ে। rclone upload-এর সময় এটা ঠিক রাখে।
  তাই 100 দিন পুরোনো কোনো local ফাইল upload করলে 90 দিনের retention সেটা
  পরের run-এই মুছে দেবে।
- retention তখনই চলে যখন ওই job-এর upload সফল হয়েছে।
- Drive remote হলে `--drive-use-trash=false` দেওয়া হয়। trash-এ থাকা ফাইলও quota
  খায়, তাই সরাসরি মুছে ফেলা হয়। অন্য ধরনের remote-এ এই flag দেওয়া হয় না।
- quota দেখতে: `docker compose exec uploader rclone about gdrive:`।
- default: `uploads/` 90 দিন, `pg-backups/daily/` 60 দিন। `jobs.conf`-এ বদলান।

## ৮. Restore test

```sh
make restore-test                                  # newest dump নামিয়ে gzip -t
make restore-test ARGS="--into-db --cleanup"       # নতুন DB-তে restore, table গোনা, তারপর drop
sh scripts/restore-test.sh --into-db               # DB রেখে দেয়
sh scripts/restore-test.sh --drop restore_test_20261129_031500
```

- `--into-db` নতুন database `restore_test_<date>` বানিয়ে
  `docker compose -f $PG_COMPOSE_FILE exec -T $PG_SERVICE psql` দিয়ে restore করে।
- `.env`-এ (বা `--compose-file --service --db-user --prod-db` দিয়ে) দিতে হবে
  `PG_COMPOSE_FILE`, `PG_SERVICE`, `PG_USER`, `PG_DB`।
- **production DB কখনো ছোঁয় না।** target-এর নাম `restore_test_` দিয়ে শুরু না হলে
  বা `PG_DB`-এর সমান হলে script থেমে যায়।
- মাসে একবার চালানো ভালো। যে ব্যাকআপ কখনো restore করে দেখা হয়নি, সেটা কাজ করবে কি না জানা যায় না।

## ৯. SSH tunnel দিয়ে আবার login

token expire / revoke হলে (`invalid_grant`):

```sh
# আপনার laptop থেকে (এই terminal খোলা রাখুন)
ssh -p <ssh-port> -L 53682:127.0.0.1:53682 <user>@<server-ip>

# সার্ভারে
cd /opt/gdrive-bridge
make login          # = rclone config reconnect gdrive:
```

- "Use web browser to automatically authenticate?" প্রশ্নে **y** দিন। rclone একটা
  `http://127.0.0.1:53682/auth?state=...` লিংক দেখাবে। লিংকটা laptop-এর browser-এ খুলুন।
  tunnel থাকায় Google-এর callback সার্ভারে পৌঁছাবে।
- নিজের OAuth client ID ব্যবহার করলে client type হতে হবে "Desktop app"।
  OAuth consent screen "Testing" অবস্থায় থাকলে refresh token 7 দিনে expire হয়।
  তাই consent screen-কে "In production"-এ publish করুন।
- পুরো config menu লাগলে: `make config`।
- এরপর: `make run-now && make status`।

## ১০. Troubleshooting

| লক্ষণ | কারণ / সমাধান |
|-------|----------------|
| log-এ `invalid_grant`, `token expired`, `empty token` | refresh token বাতিল হয়েছে। [৯](#৯-ssh-tunnel-দিয়ে-আবার-login) দেখুন। `rclone.conf` read-only mount করলেও এটা হয়, কারণ rclone নতুন token লিখতে পারে না। তাই `/opt/rclone` **read-write** mount করা আছে |
| `403 rateLimitExceeded` / `userRateLimitExceeded` | `RCLONE_EXTRA_FLAGS="--transfers 2 --tpslimit 8"` আরো কমান (`--tpslimit 4`)। নিজের client ID ব্যবহার করুন। rclone নিজেই retry করে |
| `403 storageQuotaExceeded` | Drive ভরে গেছে: `rclone about gdrive:`, retention কমান, Drive-এর trash খালি করুন |
| `/mnt/gdrive`: `Transport endpoint is not connected` | mount মরে গেছে: `sudo fusermount3 -uz /mnt/gdrive` (বা `fusermount -uz`), তারপর `make mount-up`। ব্যবহারকারী container-গুলো restart করুন |
| mount-এ ফাইল দেখা যায় না, অন্য container-এ খালি | `:rslave` আর পুরো `/mnt/gdrive` bind করা হয়েছে কি না দেখুন। host-এ `findmnt -o TARGET,PROPAGATION /` = `shared` হতে হবে |
| Drive-এ হাতে রাখা ফাইল rclone দেখে না | scope `drive.file`: শুধু rclone-এর বানানো ফাইলই দেখা যায়। এটা ঠিক আছে |
| outbox-এ লিখতে `Permission denied` | লেখক container-কে `user: "PUID:PGID"` দিন অথবা ওই group-এ রাখুন (`group_add`)। `make setup` আবার চালালে mode 2775 ঠিক হয়ে যায় |
| mount-এর ফাইলের owner ভুল | `.env`-এ `PUID`/`PGID` = `id -u` / `id -g` |
| ফাইল upload হচ্ছে না | `MIN_AGE` (default 2m) পার হয়নি, নাম `.part`/`.tmp`, অথবা symlink। `make status` দেখুন |
| সময় ভুল (UTC দেখায়) | `.env`-এ `TZ=Asia/Dhaka`। alpine sidecar-এ host-এর `/usr/share/zoneinfo` mount করতে হয় (example-এ দেওয়া আছে) |
| container `unhealthy` | `HEALTH_MAX_AGE`-এর মধ্যে কোনো সফল run হয়নি। `make status`-এ কোন job fail করেছে দেখুন |
| "another run is still in progress" | আগের run এখনো চলছে (বড় upload)। ঠিক আছে। পুরোনো lock নিজে থেকেই সরে যায় |

## ১১. Security

- `rclone.conf`-এ OAuth refresh token থাকে, এটা **পাসওয়ার্ডের মতোই গোপন**।
  `chmod 600 /opt/rclone/rclone.conf` রাখুন, owner root। `make setup` mode চেক করে
  ঠিক করে দেয়।
- এটা **কখনো git-এ যাবে না**। `.gitignore`-এ `rclone.conf`, `.env` আছে।
  `make check-secrets` (CI-তেও চলে) git-এ রাখা ফাইলে `rclone.conf` / `.env`
  বা token-এর মতো লেখা পেলে fail করে।
- token ফাঁস হলে: Google Account → Security → Third-party access থেকে rclone-এর
  access মুছে দিন, তারপর `make login`।
- কোনো script config-এর লেখা বা token দেখায় না। `RCLONE_EXTRA_FLAGS`-এ কোনো secret
  দেবেন না, কারণ এই flag-গুলো log-এ লেখা হয়। webhook URL log-এ লেখা হয় না।
- scope `drive.file` রাখুন: rclone শুধু নিজের বানানো ফাইল ছুঁতে পারে, পুরো Drive নয়।

## ১২. Status, webhook, tests

**`/state/last_run.json`** (host-এ `STATE_DIR/last_run.json`), atomic ভাবে লেখা:

```json
{
  "service": "gdrive-bridge", "host": "vps-main", "trigger": "schedule",
  "started_at": "2026-11-29T03:00:01+06:00", "finished_at": "2026-11-29T03:00:09+06:00",
  "duration_seconds": 8, "status": "ok",
  "remote_check": {"target": "gdrive:", "status": "ok", "error": ""},
  "jobs_total": 2, "jobs_failed": 0,
  "jobs": [
    {"mode": "move", "src": "/outbox", "dst": "gdrive:uploads", "retention_days": 90,
     "status": "ok", "files": 3, "bytes": 52311, "deleted_remote": 0, "error": ""}
  ]
}
```

job-এর `status` হবে `ok` বা `fail`। source ফোল্ডার এখনো না থাকলে (যেমন প্রথম dump-এর আগে
`daily/`) হবে `skipped`, এটা fail নয়।
`deleted_remote` গোনা হয় `RCLONE_LOG_LEVEL=INFO` বা `DEBUG` হলে।

**Webhook:** `NOTIFY_WEBHOOK_URL` দিলে এই JSON POST হয় (`Content-Type: application/json`,
চাইলে `NOTIFY_AUTH_HEADER="Authorization: Bearer ..."` দিয়ে)।
`NOTIFY_ON=failure` (default) হলে শুধু fail হলে পাঠায়, `change` হলে status বদলালে,
`always` হলে প্রতি run-এ।

**Run now:** `make run-now` চালালে `/state/run-now` ফাইল বানানো হয়। uploader প্রতি 10 সেকেন্ডে
এটা খোঁজে, পেলে ফাইলটা মুছে সাথে সাথে run শুরু করে।

**Tests** (Google লাগে না: `gdrive` হলো local temp folder-এর একটা alias remote):

```sh
make test     # = sh tests/run.sh   (docker + compose v2 লাগে)
make lint     # shellcheck + docker compose config + check-secrets
```

tests যা যাচাই করে: outbox → remote move ও local থেকে মোছা, `.part` ও নতুন ফাইল
থেকে যায়, `copy` source রাখে, retention পুরোনো ফাইল মোছে, `last_run.json`-এ
`ok`, ভুল remote-এর job `fail` হলেও বাকি job চলে, lock একসাথে দুটো run আটকায়,
Drive-ছাড়া অন্য remote-এ `--drive-use-trash` যায় না, run-now, healthcheck, webhook।

### ফাইল

```
docker-compose.yml       uploader, mount (profile mount), config (profile setup)
jobs.conf                jobs (move/copy/retention)
.env.example             সব variable ও default
bin/uploader.sh          main loop (POSIX sh, rclone image-এর busybox-এ চলে)
bin/fmtlog.awk           rclone JSON log -> পড়ার মতো লাইন + stats
bin/healthcheck.sh       শুধু state ফাইল পড়ে
bin/mount.sh             FUSE mount + SIGTERM-এ পরিষ্কার unmount
scripts/                 setup, status, drive-ls, restore-test, cleanup-test-file, check-secrets, lint
examples/                postgres-backup, odoo-filestore, any-app
tests/                   run.sh + compose.test.yml
```
