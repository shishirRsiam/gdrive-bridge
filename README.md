# gdrive-bridge

**English summary.** gdrive-bridge gives every Docker Compose project on a
server one simple way to send files to Google Drive with rclone. All code ships
in one Docker image (`ghcr.io/shishirrsiam/gdrive-bridge:<version>`), built by
GitHub Actions when a `v*` tag is pushed.

Each server only keeps `docker-compose.yml`, its own `.env` and `jobs.conf`,
and `rclone.conf`. Every server uploads into its own Drive folder,
`gdrive:servers/<HOST_LABEL>/`, so servers never overwrite each other.

Projects drop finished files into an **outbox** folder, and the always-on
**uploader** moves them to Drive. It also copies the Postgres dumps and
applies retention. After each run it writes `last_run.json` (optionally POSTed
to a webhook), which the healthcheck also reads. There is an optional FUSE
mount, plus examples for Postgres and Odoo filestore backups. The tests run
without Google access.

---

> **বিস্তারিত ডকুমেন্ট: [docs/](docs/README.md)।** এখানে আছে অন্য project-এর compose-এ কী
> করতে হবে ([other-projects](docs/other-projects.md)), সব setting ([configuration](docs/configuration.md)),
> রোজকার কাজ ([operations](docs/operations.md)), server হারালে পুরো restore
> ([disaster-recovery](docs/disaster-recovery.md)), ERP webhook ([integration](docs/integration.md)),
> ভেতরের কাজ ([internals](docs/internals.md)) আর development ([development](docs/development.md))।

## সূচিপত্র

1. [এটা কী করে](#১-এটা-কী-করে)
2. [আর্কিটেকচার: এক image, অনেক server](#২-আর্কিটেকচার-এক-image-অনেক-server)
3. [নতুন version বের করা (release)](#৩-নতুন-version-বের-করা-release)
4. [আগে নিজের Google Client ID (আসল ব্যাকআপের আগে)](#৪-আগে-নিজের-google-client-id-আসল-ব্যাকআপের-আগে)
5. [প্রথম server-এ setup](#৫-প্রথম-server-এ-setup)
6. [নতুন server যোগ করা](#৬-নতুন-server-যোগ-করা)
7. [Upgrade](#৭-upgrade)
8. [অন্য compose প্রজেক্ট কীভাবে ব্যবহার করবে](#৮-অন্য-compose-প্রজেক্ট-কীভাবে-ব্যবহার-করবে)
9. [Postgres ব্যাকআপ](#৯-postgres-ব্যাকআপ)
10. [Odoo filestore ব্যাকআপ](#১০-odoo-filestore-ব্যাকআপ)
11. [Retention ও Drive quota](#১১-retention-ও-drive-quota)
12. [Restore test](#১২-restore-test)
13. [SSH tunnel দিয়ে আবার login](#১৩-ssh-tunnel-দিয়ে-আবার-login)
14. [Troubleshooting](#১৪-troubleshooting)
15. [Security](#১৫-security)
16. [Status, webhook, commands](#১৬-status-webhook-commands)
17. [Development (repo, tests)](#১৭-development-repo-tests)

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
- প্রতি run-এর পরে `last_run.json` লেখা হয়। `NOTIFY_WEBHOOK_URL` দিলে এই JSON-টাই
  POST করা হয় (ভবিষ্যতে Odoo / Gemten ERP / GIED এটা নিয়ে রেকর্ড রাখতে পারবে)।
- **mount** (ঐচ্ছিক, profile `mount`): `gdrive:` কে host-এর `/mnt/gdrive`-এ FUSE mount করে।
- **config** (profile `setup`): `rclone config` / আবার login করার জন্য।
- **filestore**: Odoo filestore-এর দৈনিক tar.gz বানায় (একই image দিয়ে চলে)।

## ২. আর্কিটেকচার: এক image, অনেক server

```
GitHub repo (gdrive-bridge)
  ├── Dockerfile + bin/*.sh ──► GitHub Actions (tests, then build) ──► ghcr.io/shishirrsiam/gdrive-bridge:v1.0
  └── deploy/   (docker-compose.yml, .env.example, jobs.conf.example, install.sh, scripts/, examples/)
                 এগুলোও image-এর ভেতরে থাকে: `docker run IMAGE export` দিয়ে server-এ নামানো যায়

প্রতিটা server-এ শুধু:
  /opt/gdrive-bridge/docker-compose.yml   সব server-এ একই (image থেকে export করা)
  /opt/gdrive-bridge/.env                 server অনুযায়ী আলাদা (HOST_LABEL, image version, ...)
  /opt/gdrive-bridge/jobs.conf            server অনুযায়ী আলাদা
  /opt/rclone/rclone.conf                 Google token (সব server-এ একই কপি চলতে পারে)
```

একটা server-এর ভেতরে:

```
  +------------------+  +-----------------+  +---------------------------+
  | odoo-filestore-  |  | any-app         |  | pg-backup                 |
  | backup (sidecar) |  | (your project)  |  | (postgres-backup-local)   |
  +--------+---------+  +--------+--------+  +-------------+-------------+
           | tar -> .part -> rename           | pg_dump @daily
           v                     v                         v
  /srv/gdrive-outbox/odoo   /srv/gdrive-outbox/<app>   /var/backups/postgres/daily/
           +----------+----------+                         |
                      | move (every 5 min)                 | copy
                      v                                    v
           +--------------------------------------------------------+
           |  uploader  (jobs.conf, lock, retention)                |
           |  -> last_run.json -> healthcheck, webhook (ERP)        |
           +---------------------------+----------------------------+
                                       v
              Google Drive  gdrive:servers/<HOST_LABEL>/uploads/<project>/...
                                         servers/<HOST_LABEL>/pg-backups/daily/...
                                       ^
                    optional mount ----+--> /mnt/gdrive --(:rslave)--> other containers
```

**কেন প্রতিটা server-এর আলাদা folder:** সব server একই `gdrive:pg-backups`-এ upload
করলে একই নামের ফাইল (যেমন দুই server-এই `odoo` নামের DB, তাই `odoo-20261129.sql.gz`)
একটা আরেকটাকে overwrite করবে। আরো খারাপ, এক server-এর retention অন্য server-এর
ফাইলও মুছবে। তাই `jobs.conf`-এ `${HOST_LABEL}` থাকে:

```
move /outbox            gdrive:servers/${HOST_LABEL}/uploads           90
copy /pg-backups/daily  gdrive:servers/${HOST_LABEL}/pg-backups/daily  60
```

`HOST_LABEL` প্রতিটা server-এর `.env`-এ আলাদা, যেমন `server1`, `server2`।
`HOST_LABEL` না থাকলে বা `CHANGE_ME` হলে compose চালু হবে না, আর uploader-ও ওই job
fail করবে। কখনো shared folder-এ লিখবে না।

## ৩. নতুন version বের করা (release)

```sh
# repo-তে (আপনার PC-তে)
git commit -am "..." && git push
make release V=v1.0          # = git tag -a v1.0 && git push origin v1.0
```

GitHub Actions (`.github/workflows/image.yml`) প্রথমে lint আর পুরো test চালায়, তারপর
`ghcr.io/<owner>/gdrive-bridge:v1.0` আর `:latest` push করে।

- server-এ **`:latest` কখনো দেবেন না**, নির্দিষ্ট version দিন (`:v1.0`)। তাহলে কোন
  server কোন version-এ চলছে জানা থাকে, আর হঠাৎ কিছু ভাঙে না।
- প্রথম push-এর পর GitHub → Packages → gdrive-bridge-এ package-টা দেখা যাবে। image-এ
  কোনো secret নেই। public করলে server-এ `docker login` লাগে না: Package settings →
  Change visibility → Public। private রাখলে প্রতিটা server-এ একবার login করতে হবে:
  ```sh
  docker login ghcr.io   # user: GitHub নাম, password: read:packages scope-এর একটা token (classic PAT)
  ```

## ৪. আগে নিজের Google Client ID (আসল ব্যাকআপের আগে)

এখন rclone-এর নিজস্ব public client ID ব্যবহার হচ্ছে। সারা দুনিয়ার rclone user
সেটা একসাথে ব্যবহার করে, তাই প্রায়ই `403 rate limit exceeded` আসে। server বাড়লে
সমস্যাও বাড়বে।

**এখনই বদলানোর সবচেয়ে ভালো সময়।** `drive.file` scope-এ নতুন client ID পুরোনো
client-এর বানানো ফাইল দেখতে পায় না। এখন Drive-এ শুধু `test.txt` আছে, তাই এখন
বদলালে কিছুই হারাবে না। আসল ব্যাকআপ জমে যাওয়ার পরে বদলালে rclone পুরোনো ব্যাকআপগুলো
আর দেখতে পাবে না: retention সেগুলো মুছবে না, restore-test-ও সেগুলো পাবে না।

**ক্রম গুরুত্বপূর্ণ:**

0. **আগে** পুরোনো client দিয়েই test ফাইলটা মুছুন। বদলানোর পরে এটা আর দেখা যাবে না:
   ```sh
   cd /opt/gdrive-bridge && sh scripts/cleanup-test-file.sh     # gdrive:pg-backups/test.txt
   ```
1. <https://console.cloud.google.com/> → নতুন project (যেমন `gdrive-bridge`)।
2. **APIs & Services → Library → "Google Drive API" → Enable**।
3. **Google Auth Platform / OAuth consent screen**:
   - User type: **External**, app name `gdrive-bridge`, support email আপনার নিজের।
   - **Data Access → Add scope** → `.../auth/drive.file`। এটা non-sensitive scope,
     তাই Google-এর verification লাগে না।
   - **Audience → Publish app** ("In production") করুন। "Testing" অবস্থায় থাকলে
     refresh token **৭ দিনে expire হয়ে যায়**।
4. **Credentials → Create credentials → OAuth client ID → Application type: Desktop app**।
   যে `Client ID` আর `Client secret` দেখাবে, সেগুলো কপি করুন (secret কোথাও commit করবেন না)।
5. server-এ, laptop থেকে tunnel খুলে ([১৩](#১৩-ssh-tunnel-দিয়ে-আবার-login) দেখুন):
   ```sh
   cd /opt/gdrive-bridge
   docker compose --profile setup run --rm config
   #  e) Edit existing remote → gdrive
   #  client_id     → নতুন Client ID
   #  client_secret → নতুন Client secret
   #  scope         → drive.file (আগের মতোই)
   #  বাকিগুলো Enter দিয়ে আগের মান রাখুন, "Edit advanced config?" → n
   #  "Use web browser to automatically authenticate?" → y → লিংকটা laptop-এ খুলুন
   #  "Configure this as a Shared Drive?" → n,  তারপর y (keep) → q
   ```
6. পরীক্ষা: `docker compose run --rm --no-deps uploader lsd gdrive:` (কোনো error ছাড়া শেষ হলেই চলবে)।
7. তারপর নতুন `rclone.conf`-টাই বাকি server-এ কপি করুন ([৬](#৬-নতুন-server-যোগ-করা))।

## ৫. প্রথম server-এ setup

ধরে নেওয়া হচ্ছে: `gdrive` remote আগে থেকেই আছে (`/opt/rclone/rclone.conf`, scope
`drive.file`), আর ঐচ্ছিকভাবে [৪](#৪-আগে-নিজের-google-client-id-আসল-ব্যাকআপের-আগে) করা হয়ে গেছে।
**remote আবার বানাবেন না।**

```sh
ssh -p <ssh-port> <user>@<server-ip>

# 0. image private হলে একবার
docker login ghcr.io

# 1. deploy ফাইলগুলো image থেকে নামান (কোনো code copy করতে হয় না)
sudo install -d -o "$(id -u)" -g "$(id -g)" /opt/gdrive-bridge
docker run --rm -u "$(id -u):$(id -g)" -v /opt/gdrive-bridge:/out \
    ghcr.io/shishirrsiam/gdrive-bridge:v1.0 export

# 2. install: .env আর jobs.conf বানায়, folder বানায়, rclone.conf (600) ও gdrive remote চেক করে, image pull করে
sh /opt/gdrive-bridge/install.sh --host-label server1

# 3. .env দেখে নিন (HOST_LABEL, GDRIVE_BRIDGE_IMAGE, PUID/PGID, PG_*)
nano /opt/gdrive-bridge/.env

# 4. চালু করুন ও log দেখুন
cd /opt/gdrive-bridge && docker compose up -d && docker compose logs -f uploader

# 5. পরীক্ষা: একটা ফাইল outbox-এ দিন, তারপর এখনই run করান
echo test > /srv/gdrive-outbox/misc/hello.txt
touch -d '5 minutes ago' /srv/gdrive-outbox/misc/hello.txt   # MIN_AGE পার করাতে
docker compose exec uploader touch /state/run-now
sh scripts/status.sh
sh scripts/drive-ls.sh servers/server1
```

`install.sh` যতবার খুশি চালানো যায়। থাকা `.env` / `jobs.conf` বদলায় না। token বা config-এর
লেখা কখনো দেখায় না। `make` install থাকলে `/opt/gdrive-bridge`-এ `make help` দিয়ে shortcut-গুলো দেখা যায়।

## ৬. নতুন server যোগ করা

Google login প্রতিটা server-এ আলাদা করতে হয় না। একবার login করুন, তারপর একই
`rclone.conf` বাকি server-এ কপি করুন। Google একই token একাধিক জায়গা থেকে ব্যবহার
করতে দেয়। প্রতিটা server-এ আলাদা login করলেও বিশেষ লাভ নেই, কারণ Google-এ access
বাতিল করলে সবগুলো একসাথেই বাতিল হয়।

**১) PC থেকে `rclone.conf` কপি** (দুই ধাপে, ফাইলটা কখনো git বা chat-এ রাখবেন না):

```sh
# পুরোনো server থেকে আপনার PC-তে
ssh -p <ssh-port> <user>@<server1-ip> "sudo cat /opt/rclone/rclone.conf" > rclone.conf
# PC থেকে নতুন server-এ, তারপর PC-র কপি মুছে দিন
scp -P <port> rclone.conf <user>@<server2>:/tmp/rclone.conf && rm rclone.conf
```

নতুন server-এ:

```sh
sudo install -d -m 700 /opt/rclone && sudo install -m 600 /tmp/rclone.conf /opt/rclone/rclone.conf && rm /tmp/rclone.conf
```

প্রথম command-এ sudo password চাইলে (non-interactive ssh-এ চাইতে পারে) পুরোনো server-এ
ঢুকে `sudo cp /opt/rclone/rclone.conf /tmp/ && sudo chown "$USER" /tmp/rclone.conf` করুন,
`scp` দিয়ে নামান, তারপর **`/tmp`-এর কপিটা মুছে দিন**।

**২) বাকিটা [৫](#৫-প্রথম-server-এ-setup)-এর মতোই**, শুধু অন্য label দিয়ে:

```sh
docker login ghcr.io            # image private হলে
sudo install -d -o "$(id -u)" -g "$(id -g)" /opt/gdrive-bridge
docker run --rm -u "$(id -u):$(id -g)" -v /opt/gdrive-bridge:/out ghcr.io/shishirrsiam/gdrive-bridge:v1.0 export
sh /opt/gdrive-bridge/install.sh --host-label server2 --start
docker compose -f /opt/gdrive-bridge/docker-compose.yml logs -f uploader
```

`install.sh` নিজেই `/srv/gdrive-outbox/<projects>`, `/srv/gdrive-bridge/{state,logs}`,
`/var/backups/postgres`, `/var/cache/rclone` আর `/mnt/gdrive` বানায়।

## ৭. Upgrade

```sh
cd /opt/gdrive-bridge
sh scripts/update.sh v1.1        # (make update V=v1.1)
```

এটা চারটা কাজ করে:
1. নতুন image pull করে। pull fail করলে কিছুই বদলায় না।
2. `.env`-এ `GDRIVE_BRIDGE_IMAGE` বদলায়।
3. image থেকে `docker-compose.yml`, scripts ও examples নতুন করে নামায়। `.env` আর
   `jobs.conf` যেমন আছে তেমনই থাকে।
4. চালু service-গুলো নতুন version-এ restart করে।

হাতে করতে চাইলে: `.env`-এ tag বদলে `docker compose pull && docker compose up -d`।
নতুন version-এ নতুন setting এলে `.env.example`-এর সাথে নিজের `.env` মিলিয়ে দেখুন।
পুরোনো version-এ ফিরতে: `sh scripts/update.sh v1.0`।

## ৮. অন্য compose প্রজেক্ট কীভাবে ব্যবহার করবে

ধাপে ধাপে পুরো নির্দেশনা আর সম্পূর্ণ compose উদাহরণ: **[docs/other-projects.md](docs/other-projects.md)**।
নিচে সংক্ষেপ।

উদাহরণ: [deploy/examples/any-app/compose.snippet.yml](deploy/examples/any-app/compose.snippet.yml)
(server-এ `/opt/gdrive-bridge/examples/`-এও আছে)

### Outbox (ব্যাকআপ / export-এর জন্য এটাই ব্যবহার করুন)

```yaml
services:
  myapp:
    user: "1000:1000"                         # = PUID:PGID
    volumes:
      - /srv/gdrive-outbox/myapp:/export
```

- আগে `.env`-এর `OUTBOX_PROJECTS`-এ `myapp` যোগ করে `sh install.sh` চালান।
  ফোল্ডারটা `2775` (group-writable, setgid) হবে।
- ফাইল লিখুন `name.part` নামে, শেষ হলে `mv` দিয়ে আসল নামে আনুন।
- uploader ফাইলটা `gdrive:servers/<HOST_LABEL>/uploads/myapp/`-এ নিয়ে local কপি
  মুছে দেবে। `myapp/` ফোল্ডারটা কখনো মোছা হয় না (ভেতরের খালি sub-folder মোছা হয়)।

### Mount (দেখা, পড়া, হালকা কাজ)

```yaml
    volumes:
      - /mnt/gdrive:/gdrive:rslave
```

- চালু করতে: `docker compose --profile mount up -d mount`।
- **পুরো `/mnt/gdrive` bind করুন, কোনো sub-folder না।** mount restart হলে `rslave`
  নতুন mount-টা container-এ পৌঁছে দেয়। sub-folder bind করলে container পুরোনো, মরা
  mount-এই আটকে থাকে।
- mount **ব্যাকআপ লেখার জন্য নয়**: network-এর সমস্যায় লেখা আধা-আধি থেকে যেতে পারে,
  আর ভুলটা জানাও যায় না। লেখার জন্য outbox ব্যবহার করুন।
- scope `drive.file` হওয়ায় শুধু rclone-এর (এই client ID-র) বানানো ফাইলই দেখা যায়।
  mount-এ সব server-এর `servers/*` folder দেখা যাবে।

## ৯. Postgres ব্যাকআপ

ফাইল: [deploy/examples/postgres-backup/compose.snippet.yml](deploy/examples/postgres-backup/compose.snippet.yml)

এই service-টা gdrive-bridge-এ না, **Postgres যে প্রজেক্টে চলে (Odoo/ERP) সেখানে** যোগ করতে হবে।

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
4. `docker compose up -d pg-backup`। প্রথম dump সাথে সাথে দেখতে চাইলে:
   `docker compose exec pg-backup /backup.sh`।

**কেন শুধু `daily/` upload হয়:** `prodrigestivill/postgres-backup-local` প্রথমে
dump-টা `last/`-এ লেখে, তারপর একই ফাইল **hard link** করে `daily/`, `weekly/`,
`monthly/`-এ রাখে। তিনটাই upload করলে Drive-এ প্রতিটা dump তিনবার জমা হত। এছাড়া
`last/` আর `daily/`-এ `<db>-latest.sql.gz` নামে একটা **symlink** থাকে। uploader
symlink এড়িয়ে যায় (`--skip-links`, কখনো `--copy-links` নয়)।

## ১০. Odoo filestore ব্যাকআপ

ফাইল: [deploy/examples/odoo-filestore/compose.snippet.yml](deploy/examples/odoo-filestore/compose.snippet.yml)

DB dump-এ attachment থাকে না। সেগুলো থাকে filestore-এ (`/var/lib/odoo/filestore/<db>`)।
sidecar-টা gdrive-bridge image দিয়েই চলে (`command: ["filestore"]`), তাই কোনো script
কপি করতে হয় না। প্রতিদিন `FILESTORE_BACKUP_TIME`-এ (default 02:30, Asia/Dhaka)
`odoo-filestore-<db>-YYYYmmdd-HHMM.tar.gz` বানিয়ে `/srv/gdrive-outbox/odoo/`-এ রাখে।
আগে `.part` নামে লেখে, শেষ হলে rename করে, তাই uploader কখনো অর্ধেক ফাইল নেয় না।

Odoo প্রজেক্টের `.env`-এ দিন: `GDRIVE_BRIDGE_IMAGE` (gdrive-bridge-এর মতো একই version),
`ODOO_DB`, `ODOO_DATA_VOLUME` (Odoo service যে volume `/var/lib/odoo`-তে mount করে)।
filestore read-only mount হয়। সময়টা Postgres dump-এর কাছাকাছি রাখুন।

## ১১. Retention ও Drive quota

| মোড | কী করে | কোথায় ব্যবহার |
|------|---------|----------------|
| `move` | upload, তারপর local ফাইল মুছে দেয় | outbox |
| `copy` | upload, local ফাইল থাকে | Postgres dump (local retention backup container দেখে) |
| `sync` | (রাখা হয়নি) Drive-কে local-এর হুবহু কপি বানায় | local-এ ফাইল মুছলে Drive থেকেও মুছে যায়। ভুল করে local মুছলে ব্যাকআপও যায়, তাই ইচ্ছে করে রাখা হয়নি |

- `retention_days` থাকলে job শেষে: `rclone delete <remote> --min-age Nd`, তারপর
  `rclone rmdirs <remote> --leave-root`। শুধু ওই server-এর নিজের folder-এ চলে।
- বয়স মাপা হয় ফাইলের **modification time** দিয়ে। rclone upload-এর সময় এটা ঠিক রাখে।
  তাই 100 দিন পুরোনো কোনো local ফাইল upload করলে 90 দিনের retention সেটা পরের run-এই
  মুছে দেবে।
- retention তখনই চলে যখন ওই job-এর upload সফল হয়েছে।
- Drive remote হলে `--drive-use-trash=false` দেওয়া হয়। trash-এ থাকা ফাইলও quota খায়,
  তাই সরাসরি মুছে ফেলা হয়। অন্য ধরনের remote-এ এই flag দেওয়া হয় না।
- quota দেখতে: `docker compose run --rm --no-deps uploader about gdrive:`। সব server
  একই Drive account-এর quota ভাগ করে নেয়।
- default: `uploads/` 90 দিন, `pg-backups/daily/` 60 দিন। `jobs.conf`-এ বদলান।

## ১২. Restore test

```sh
cd /opt/gdrive-bridge
sh scripts/restore-test.sh                          # newest dump নামিয়ে gzip -t
sh scripts/restore-test.sh --into-db --cleanup      # নতুন DB-তে restore, table গোনা, তারপর drop
sh scripts/restore-test.sh --into-db                # DB রেখে দেয়
sh scripts/restore-test.sh --drop restore_test_20261129_031500
sh scripts/restore-test.sh --remote gdrive:servers/server2/pg-backups/daily   # অন্য server-এর dump
```

- default remote: `gdrive:servers/<HOST_LABEL>/pg-backups/daily` (`RESTORE_REMOTE` দিয়ে বদলানো যায়)।
- `--into-db` নতুন database `restore_test_<date>` বানিয়ে
  `docker compose -f $PG_COMPOSE_FILE exec -T $PG_SERVICE psql` দিয়ে restore করে।
- `.env`-এ (বা `--compose-file --service --db-user --prod-db` দিয়ে) দিতে হবে
  `PG_COMPOSE_FILE`, `PG_SERVICE`, `PG_USER`, `PG_DB`।
- **production DB কখনো ছোঁয় না।** target-এর নাম `restore_test_` দিয়ে শুরু না হলে বা
  `PG_DB`-এর সমান হলে script থেমে যায়।
- মাসে একবার চালানো ভালো। যে ব্যাকআপ কখনো restore করে দেখা হয়নি, সেটা কাজ করবে কি না জানা যায় না।

## ১৩. SSH tunnel দিয়ে আবার login

token expire / revoke হলে (`invalid_grant`):

```sh
# আপনার laptop থেকে (এই terminal খোলা রাখুন)
ssh -p <ssh-port> -L 53682:127.0.0.1:53682 <user>@<server-ip>

# সার্ভারে
cd /opt/gdrive-bridge
docker compose --profile setup run --rm config config reconnect gdrive:     # (make login)
```

- "Use web browser to automatically authenticate?" প্রশ্নে **y** দিন। rclone একটা
  `http://127.0.0.1:53682/auth?state=...` লিংক দেখাবে। লিংকটা laptop-এর browser-এ
  খুলুন। tunnel থাকায় Google-এর callback সার্ভারে পৌঁছাবে।
- একটা server-এ login করলে নতুন `rclone.conf`-টা বাকি server-এও কপি করুন ([৬](#৬-নতুন-server-যোগ-করা))।
- পুরো config menu লাগলে: `docker compose --profile setup run --rm config`।

## ১৪. Troubleshooting

| লক্ষণ | কারণ / সমাধান |
|-------|----------------|
| log-এ `invalid_grant`, `token expired`, `empty token` | refresh token বাতিল হয়েছে: [১৩](#১৩-ssh-tunnel-দিয়ে-আবার-login)। consent screen "Testing" থাকলে ৭ দিনে এমন হয়: [৪](#৪-আগে-নিজের-google-client-id-আসল-ব্যাকআপের-আগে)। `rclone.conf` read-only mount করলেও হয়, কারণ rclone নতুন token লিখতে পারে না। তাই `/opt/rclone` **read-write** mount করা আছে |
| `403 rateLimitExceeded` / `userRateLimitExceeded` | নিজের client ID ব্যবহার করুন ([৪](#৪-আগে-নিজের-google-client-id-আসল-ব্যাকআপের-আগে))। `RCLONE_EXTRA_FLAGS`-এ `--tpslimit` কমান। rclone নিজেই retry করে |
| `403 storageQuotaExceeded` | Drive ভরে গেছে: `uploader about gdrive:`, retention কমান, Drive-এর trash খালি করুন |
| `required variable HOST_LABEL is missing` / job error `HOST_LABEL is empty or invalid` | `.env`-এ প্রতিটা server-এর জন্য আলাদা `HOST_LABEL` দিন (অক্ষর, সংখ্যা, `.` `_` `-`) |
| `pull access denied` / `denied` | image private: `docker login ghcr.io`, অথবা package public করুন। tag-টা ঠিক আছে কি না দেখুন (`v1.0`) |
| পুরোনো ব্যাকআপ দেখা যায় না | client ID বদলানো হয়েছে (`drive.file` শুধু নিজের ফাইল দেখে), অথবা `HOST_LABEL` বদলানো হয়েছে (নতুন folder) |
| `/mnt/gdrive`: `Transport endpoint is not connected` | mount মরে গেছে: `sudo fusermount3 -uz /mnt/gdrive` (বা `fusermount -uz`), তারপর `docker compose --profile mount up -d mount`। ব্যবহারকারী container-গুলো restart করুন |
| mount-এ ফাইল দেখা যায় না, অন্য container-এ খালি | `:rslave` আর পুরো `/mnt/gdrive` bind করা হয়েছে কি না দেখুন। host-এ `findmnt -o TARGET,PROPAGATION /` = `shared` হতে হবে |
| outbox-এ লিখতে `Permission denied` | লেখক container-কে `user: "PUID:PGID"` দিন অথবা ওই group-এ রাখুন (`group_add`)। `sh install.sh` আবার চালালে mode 2775 ঠিক হয়ে যায় |
| mount-এর ফাইলের owner ভুল | `.env`-এ `PUID`/`PGID` = `id -u` / `id -g` |
| ফাইল upload হচ্ছে না | `MIN_AGE` (default 2m) পার হয়নি, নাম `.part`/`.tmp`, অথবা symlink। `sh scripts/status.sh` দেখুন |
| সময় ভুল (UTC দেখায়) | `.env`-এ `TZ=Asia/Dhaka` (image-এ tzdata আছে) |
| container `unhealthy` | `HEALTH_MAX_AGE`-এর মধ্যে কোনো সফল run হয়নি। `sh scripts/status.sh`-এ কোন job fail করেছে দেখুন |
| "another run is still in progress" | আগের run এখনো চলছে (বড় upload)। ঠিক আছে। পুরোনো lock নিজে থেকেই সরে যায় |

## ১৫. Security

- `rclone.conf`-এ OAuth refresh token থাকে, এটা **পাসওয়ার্ডের মতোই গোপন**।
  `chmod 600 /opt/rclone/rclone.conf` রাখুন, owner root। `install.sh` mode চেক করে ঠিক
  করে দেয়। কপি করার পর PC আর `/tmp`-এর কপি মুছে দিন।
- এটা **কখনো git-এ বা image-এ যাবে না**। `.gitignore` আর `.dockerignore`-এ
  `rclone.conf`, `.env` আছে। `make check-secrets` (CI-তেও চলে) repo-তে `rclone.conf` /
  `.env` বা token-এর মতো কিছু পেলে fail করে। image-এ শুধু code থাকে, তাই public করলেও
  ক্ষতি নেই।
- token ফাঁস হলে: Google Account → Security → Third-party access থেকে app-টার access
  মুছে দিন (তাতে সব server-এর access একসাথে বাতিল হবে)। তারপর একবার login করে নতুন
  `rclone.conf` সব server-এ কপি করুন। নিজের client ID থাকলে Cloud Console-এ client
  secret-ও rotate করুন।
- কোনো script config-এর লেখা বা token দেখায় না। `RCLONE_EXTRA_FLAGS`-এ কোনো secret
  দেবেন না, কারণ এই flag-গুলো log-এ লেখা হয়। webhook URL log-এ লেখা হয় না।
- scope `drive.file` রাখুন: rclone শুধু নিজের বানানো ফাইল ছুঁতে পারে, পুরো Drive নয়।

## ১৬. Status, webhook, commands

**`last_run.json`** (host-এ `STATE_DIR/last_run.json`), atomic ভাবে লেখা:

```json
{
  "service": "gdrive-bridge", "host": "server1", "trigger": "schedule",
  "started_at": "2026-11-29T03:00:01+06:00", "finished_at": "2026-11-29T03:00:09+06:00",
  "duration_seconds": 8, "status": "ok",
  "remote_check": {"target": "gdrive:", "status": "ok", "error": ""},
  "jobs_total": 2, "jobs_failed": 0,
  "jobs": [
    {"mode": "move", "src": "/outbox", "dst": "gdrive:servers/server1/uploads", "retention_days": 90,
     "status": "ok", "files": 3, "bytes": 52311, "deleted_remote": 0, "error": ""}
  ]
}
```

job-এর `status` হবে `ok` বা `fail`। source ফোল্ডার এখনো না থাকলে (যেমন প্রথম dump-এর আগে
`daily/`) হবে `skipped`, এটা fail নয়। `deleted_remote` গোনা হয় `RCLONE_LOG_LEVEL=INFO`
বা `DEBUG` হলে। `host` = `HOST_LABEL`, তাই ERP-তে কোন server থেকে এসেছে বোঝা যায়।

**Webhook:** `NOTIFY_WEBHOOK_URL` দিলে এই JSON POST হয় (`Content-Type: application/json`,
চাইলে `NOTIFY_AUTH_HEADER="Authorization: Bearer ..."` দিয়ে)। `NOTIFY_ON=failure`
(default) হলে শুধু fail হলে পাঠায়, `change` হলে status বদলালে, `always` হলে প্রতি run-এ।

**Server-এ কাজের command** (`/opt/gdrive-bridge`-এ। `make` থাকলে `make help`):

| কাজ | command |
|-----|---------|
| অবস্থা | `sh scripts/status.sh` |
| log | `docker compose logs -f uploader` |
| এখনই run | `docker compose exec uploader touch /state/run-now` |
| Drive-এ দেখা | `sh scripts/drive-ls.sh servers/<HOST_LABEL>` |
| চালু image version | `cat VERSION`, `docker compose run --rm --no-deps uploader version` |
| যেকোনো rclone command | `docker compose run --rm --no-deps uploader <rclone args>` (যেমন `about gdrive:`) |
| mount চালু / বন্ধ | `docker compose --profile mount up -d mount` / `docker compose --profile mount stop mount` |

## ১৭. Development (repo, tests)

```
Dockerfile               rclone/rclone:1.68.2 + bin/ + deploy/
bin/entrypoint.sh        uploader | mount | filestore | healthcheck | export | version | <rclone args>
bin/uploader.sh          main loop (POSIX sh, busybox)
bin/fmtlog.awk           rclone JSON log -> পড়ার মতো লাইন + stats
bin/healthcheck.sh       শুধু state ফাইল পড়ে
bin/mount.sh             FUSE mount + SIGTERM-এ পরিষ্কার unmount
bin/filestore-backup.sh  Odoo filestore sidecar
deploy/                  server-এ যা যায় (image-এর /deploy, `export` দিয়ে নামে)
  docker-compose.yml  .env.example  jobs.conf.example  install.sh  Makefile
  scripts/               status, drive-ls, restore-test, update, cleanup-test-file, lib
  examples/              postgres-backup, odoo-filestore, any-app
scripts/                 শুধু development: lint.sh, check-secrets.sh
tests/                   run.sh + compose.test.yml
.github/workflows/       ci.yml (প্রতি push), image.yml (v* tag: test, তারপর ghcr-তে push)
```

```sh
make test               # image build করে end-to-end test (Google লাগে না: gdrive = local alias remote)
make lint               # check-secrets + shellcheck + compose config
make image              # local image: gdrive-bridge:dev
TEST_IMAGE=ghcr.io/shishirrsiam/gdrive-bridge:v1.0 sh tests/run.sh   # push করা image test করা
make release V=v1.0
```

tests যা যাচাই করে: outbox → `servers/<HOST_LABEL>/...`-এ move ও local থেকে মোছা, `.part`
ও নতুন ফাইল থেকে যায়, `copy` source রাখে, retention পুরোনো ফাইল মোছে, `last_run.json`-এ
`ok`, ভুল remote-এর job `fail` হলেও বাকি job চলে, ভুল/খালি `HOST_LABEL`-এ কোনো shared folder-এ
লেখা হয় না, lock একসাথে দুটো run আটকায়, Drive-ছাড়া অন্য remote-এ `--drive-use-trash`
যায় না, `export` থাকা `.env`/`jobs.conf` ছোঁয় না, run-now, healthcheck, webhook।
