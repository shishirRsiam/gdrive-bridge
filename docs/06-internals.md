# Internals: ভেতরে কী হয়

এই ডকুমেন্টটা code পড়ার সাথে মিলিয়ে পড়ার জন্য। মূল ফাইল:
[bin/uploader.sh](../bin/uploader.sh), [bin/fmtlog.awk](../bin/fmtlog.awk),
[bin/entrypoint.sh](../bin/entrypoint.sh)।

## ১. Process

```
docker-init (tini, compose-এর init: true)
  └── sh /app/entrypoint.sh uploader
        └── sh /app/uploader.sh            (exec, তাই আলাদা process থাকে না)
              ├── rclone ...  (প্রতিটা job-এর জন্য, একটার পর একটা)
              └── sleep 10 &  (অপেক্ষার সময়, wait দিয়ে)
```

চালু হলে daemon:
1. `/state/.lock` থাকলে মুছে দেয়। একটা state folder-এ একটাই daemon চলে, তাই এই lock আগের container-এর ফেলে যাওয়া।
2. `/state/run-now` মুছে দেয়।
3. `/state/daemon_started`-এ এখনকার সময় (epoch) লেখে।
4. সাথে সাথে একটা run (`trigger: startup`), তারপর loop।

loop-এ অপেক্ষা: `UPLOAD_INTERVAL` সেকেন্ড পর্যন্ত, প্রতি `RUN_NOW_POLL` (10) সেকেন্ডে
`/state/run-now` খোঁজে। পেলে মুছে দিয়ে তখনই run (`trigger: run-now`)। না পেলে সময় শেষে
run (`trigger: schedule`)। run-এর সময়টা interval-এর মধ্যে ধরা হয় না, তাই দুই run-এর শুরুর মাঝে
`UPLOAD_INTERVAL` + run-এর সময় লাগে।

## ২. একটা run (`run_once`)

```
rotate_log
acquire_lock ───────────── না পেলে: log "another run is still in progress", return 75
TMP=$(mktemp -d)
REMOTES=$(rclone listremotes --long)     "name: type" তালিকা, কোনো secret না
remote check: rclone lsd $HEALTH_REMOTE  একবার, fail হলে run-এর status fail
              কত সেকেন্ড লাগল log হয়; SLOW_CHECK_SECS (10)-এর বেশি হলে rate limit-এর hint
_paths_due: trigger schedule হলে আর paths_last_run PATHS_INTERVAL মিনিটের কম পুরোনো হলে 0
jobs.conf → comment আর ফাঁকা লাইন বাদ → $TMP/jobs.list
প্রতিটা লাইন:
    "path ..." হলে: due না হলে বাদ, নইলে run_path_job <বাকি লাইন>     (§৩ক)
    নইলে: ${HOST_LABEL} বসানো (label ঠিক না থাকলে job fail, rclone চলেই না)
          word-split → run_job mode src dst [retention]
    ফল $TMP/jobs.json-এ এক লাইন JSON
path লাইন থাকলে আর due হলে: paths_last_run ← epoch
last_run.json.tmp লেখা → mv → last_run.json     (atomic)
last_status ← ok|fail
ok হলে last_success ← epoch
notify (webhook), discord_notify (Discord)
TMP মোছা, lock ছাড়া
```

`--once` mode-এ এই একটা run হয়, আর exit code হয় `0` (ok), `1` (fail) বা `75` (lock)।

## ৩ক. `path` job (`run_path_job`)

compose host-এর `/`-কে container-এ `/host`-এ **read-only, rslave** mount করে। `path /etc/nginx`
মানে `rclone copy /host/etc/nginx gdrive:servers/<HOST_LABEL>/files/etc/nginx`।

যাচাই (প্রথম ভুলেই `fail`): শেষের `/` বাদ → `/` দিয়ে শুরু → `.`/`..` অংশ নেই → নিষিদ্ধ তালিকায় নেই
(`/`, `/proc`, `/sys`, `/dev`, `/run`, `/var/lib/docker`, `/host`, আর এদের ভেতরের সব) → `HOST_RCLONE_CONFIG_DIR`
বা তার ভেতরে না → `HOST_LABEL` ঠিক → `PATHS_REMOTE` (`gdrive:`) আছে।

তারপর:
- folder হলে `copy <src> <dst>`, একটা ফাইল হলে `copy <file> <dst-এর parent>`, কিছুই না থাকলে `skipped`।
- filter: `--min-age`, `UPLOAD_EXCLUDES`, সবসময় `--exclude 'rclone.conf*'`। config folder path-এর ভেতরে
  থাকলে `--exclude '/<relative>/**'`।
- কখনো `move`, `sync` বা retention না, তাই host-এ কিছু বদলায় না, আর remote-এ কিছু মোছে না।
- লাইনের বাকি পুরোটাই path (word-split হয় না), তাই space চলে।

`/var/lib/docker` নিষিদ্ধ করার কারণ: চলমান database-এর data ফাইল চলার সময় কপি করলে কপিটা অসংগত হয়।
তার জায়গায় database backup container-এর dump ব্যবহার করতে হয়।

**নিরাপত্তা:** container host-এর সব ফাইল পড়তে পারে। কী upload হবে, সেটা শুধু `jobs.conf` ঠিক করে।
container আগে থেকেই root, আর Drive-এর token-ও রাখে। তাই read-only `/` যোগ করায় নতুন ঝুঁকি কম,
কিন্তু শূন্য না। image-এর code আর `jobs.conf`, দুটোই বিশ্বস্ত রাখতে হবে।

## ৩. একটা job (`run_job`)

যাচাই, এই ক্রমে (প্রথম ভুলেই থামে, status `fail`):
1. mode `move` বা `copy`
2. source absolute path (`/...`)
3. destination-এ `:` আছে (remote path)
4. retention থাকলে সংখ্যা
5. remote-টা `rclone.conf`-এ আছে (`REMOTES` থেকে)

তারপর source folder না থাকলে status `skipped`, কিছু চলে না।

তারপর `rclone mkdir DST`। rclone শুধু ফাইল upload করার সময় folder বানায়। নতুন Google account বা নতুন
`rclone.conf`-এ Drive খালি থাকে, তাই প্রথম ফাইলের আগে retention folder খুঁজে পেত না
("directory not found", প্রতিবার ৩ বার চেষ্টা)। folder আগে থেকে থাকলে `mkdir` কিছু করে না। v1.2 থেকে।

### Filter (দুই mode-এই)

```
--min-age $MIN_AGE  --exclude <প্রতিটা UPLOAD_EXCLUDES pattern>
```

### `move`

```
প্রতিটা top-level sub-folder D (find -mindepth 1 -maxdepth 1 -type d, sort করা):
    rclone move SRC/D  DST/D  --delete-empty-src-dirs  <filters>
তারপর root-এর আলগা ফাইল:
    rclone move SRC    DST    --max-depth 1            <filters>
```

কেন আলাদা আলাদা: rclone `--delete-empty-src-dirs` দিলে move-এর **root** folder মোছে না, কিন্তু
তার ভেতরের খালি folder মোছে। পুরো `/outbox` একবারে move করলে খালি `misc/` folder-টাও মুছে যেত।
অন্য container ওই folder bind-mount করে রাখে, তাই folder মুছে আবার বানালে container-টা মুছে যাওয়া
পুরোনো directory-তে লিখতে থাকত, আর সেই ফাইল কেউ দেখত না। প্রতিটা project folder-কে আলাদা move-এর
root বানালে এই সমস্যা হয় না।

excluded ফাইল (`.part`) থাকা sub-folder খালি না, তাই সেটা থেকে যায়।

### `copy`

```
rclone copy SRC DST <filters>
```

### Retention (শুধু upload অংশ `ok` হলে)

```
rclone delete DST --min-age <N>d  [--drive-use-trash=false --drive-use-created-date   শুধু type "drive" হলে]
rclone rmdirs DST --leave-root     (delete ok হলে)
```

- `--drive-use-created-date`: বয়স গোনা হয় Drive-এ upload হওয়ার সময় থেকে। rclone ফাইলের নিজের
  modification time রেখে দেয়, তাই এটা ছাড়া ১০০ দিন পুরোনো একটা ফাইল outbox-এ রাখলে upload-এর পরপরই
  মুছে যেত। flag-টা শুধু `delete`-এ যায়, upload-এ না। v1.2 থেকে। অন্য remote type-এ modification time।
- এই দুটোয় exit code `3` (directory not found) ভুল ধরা হয় না। `mkdir`-এর পরে এটা হওয়ার কথা না,
  তবু নিরাপত্তার জন্য রাখা।
- remote type আসে `rclone listremotes --long` থেকে। `alias` বা `crypt` দিয়ে মোড়ানো Drive হলে
  type `drive` দেখায় না, তাই flag যায় না। তখন ফাইল trash-এ যায়।
- upload fail করলে retention চলে না। কোনো সমস্যায় নতুন ফাইল যাচ্ছে না অথচ পুরোনোগুলো মুছে
  যাচ্ছে, এমনটা যেন না হয়।

### প্রতিটা rclone call-এ

```
--log-level $RCLONE_LOG_LEVEL --use-json-log --stats-one-line --stats-log-level NOTICE --skip-links $RCLONE_EXTRA_FLAGS
```

- `--use-json-log`: প্রতিটা লাইন JSON। [fmtlog.awk](../bin/fmtlog.awk) সেটা পড়ার মতো লাইনে
  বদলে stdout আর `/logs/uploader.log`-এ লেখে। শেষ stats লাইন থেকে `transfers` আর `bytes` নেয়,
  `Deleted` লাইন গোনে, আর শেষ `ERROR`/`CRITICAL` বার্তা রাখে।
- `--stats-log-level NOTICE`: log level `NOTICE` হলেও stats লাইন আসে, তাই গোনা ঠিক থাকে।
- `--skip-links`: symlink নিঃশব্দে বাদ যায়। `--copy-links` কখনো দেওয়া হয় না।
- rclone-এর stdin `/dev/null`, যাতে job-এর loop-এর input না খেয়ে ফেলে।

pipe-এর ভেতরে rclone-এর exit code হারায়, তাই `{ rclone ...; echo $? > $TMP/rc; } | awk ...` দিয়ে
আলাদা ফাইলে রাখা হয়।

## ৪. Lock

- `mkdir /state/.lock` atomic, তাই দুটো process একসাথে নিতে পারে না। ভেতরে `owner` ফাইলে `<hostname> <pid>`।
- lock থাকলে **বাতিল (stale)** ধরা হয় যদি:
  - lock `LOCK_STALE_AFTER` (৬ ঘণ্টা)-এর বেশি পুরোনো হয়, অথবা
  - `owner`-এর hostname এই container-এর, কিন্তু সেই pid আর চলছে না (বা আমাদের নিজেরই pid)।
- অন্য container-এর (আলাদা hostname) lock, ৬ ঘণ্টার কম পুরোনো হলে, চলমান ধরা হয়, কারণ
  অন্য PID namespace-এ pid যাচাই করা যায় না।
- daemon চালু হওয়ার সময় lock সবসময় মুছে দেয়।

## ৫. State ফাইল (`/state` = host-এ `STATE_DIR`)

| ফাইল | কে লেখে | মানে |
|------|---------|------|
| `last_run.json` | uploader, প্রতি run-এ (tmp + mv) | শেষ run-এর পুরো ফল ([integration.md](04-integration.md)) |
| `last_status` | uploader | `ok` বা `fail`। `NOTIFY_ON=change` এটার সাথে মিলিয়ে দেখে |
| `last_success` | uploader, শুধু ok হলে | epoch সেকেন্ড, healthcheck এটা দেখে |
| `daemon_started` | uploader চালু হওয়ার সময় | epoch সেকেন্ড, প্রথম সফল run-এর আগে healthcheck এটা দেখে |
| `paths_last_run` | uploader, path scan-এর পরে | epoch সেকেন্ড, `PATHS_INTERVAL` হিসাবের জন্য |
| `run-now` | আপনি (`touch`) | থাকলে পরের poll-এ run, তারপর মুছে যায় |
| `.lock/owner` | uploader, run চলার সময় | `<hostname> <pid>` |

`/logs/uploader.log` (host-এ `LOG_DIR`): uploader-এর নিজের লাইন `[uploader]`, rclone-এর লাইন `[rclone]`।
প্রতি run-এর শুরুতে আকার `LOG_MAX_BYTES` ছাড়ালে `.1`-এ সরে, আর `.1` সরে `.2`-এ।

## ৬. Healthcheck

[bin/healthcheck.sh](../bin/healthcheck.sh) শুধু ফাইল পড়ে, network ছোঁয় না (প্রতি 60 সেকেন্ডে চলে):

```
max = HEALTH_MAX_AGE  অথবা  2 × UPLOAD_INTERVAL + 600
ref = last_success থাকলে সেটা, না থাকলে daemon_started
now - ref > max  →  unhealthy
```

নতুন container প্রথম সফল run-এর আগে `max` পর্যন্ত সময় পায়। remote-এর অবস্থা আসে run-এর
`remote_check` থেকে, healthcheck থেকে না।

## ৭. Token refresh

Google access token প্রায় এক ঘণ্টা চলে। rclone refresh token দিয়ে নতুন token নিয়ে
`rclone.conf`-এ লেখে। লেখে পাশে একটা temp ফাইল বানিয়ে rename করে, তাই **folder**-টা writable
হতে হয়। সেজন্য `RCLONE_CONFIG_DIR` (`/opt/gdrive-bridge/rclone`) পুরো folder-টাই read-write mount হয়। আলাদা sub-folder রাখা হয়েছে, যাতে `/opt/gdrive-bridge`-এর বাকি ফাইলে (`.env`, `jobs.conf`) container লিখতে না পারে। শুধু ফাইল mount করলে
rename কাজ করে না, আর `:ro` করলে লেখাই যায় না। দুই ক্ষেত্রেই refresh token কিছুদিন পরে
অচল মনে হতে পারে।

uploader root হিসেবে চলে, কারণ `rclone.conf` root-এর আর mode 600।

## ৮. Signal আর বন্ধ হওয়া

- `docker compose stop` uploader-কে TERM পাঠায়। tini সেটা শুধু `uploader.sh`-কে দেয়।
- অপেক্ষার সময় হলে (`sleep & wait`) সাথে সাথে trap চলে: log লেখে, lock ছাড়ে, বের হয়ে যায়।
- rclone চলার সময় হলে sh সেটা শেষ হওয়ার পরে trap চালায়। `stop_grace_period` (30 সেকেন্ড)
  পার হলে docker সবকিছু KILL করে দেয়। এটা নিরাপদ: `move` শুধু সফল upload-এর পরেই local ফাইল
  মোছে, তাই আধা upload হলে ফাইল local-এ থেকে যায়, আর পরের run-এ আবার যায়। বাকি থাকা lock
  পরের start-এ মুছে যায়।

## ৯. Mount

[bin/mount.sh](../bin/mount.sh):
1. শুরুতেই `/data`-তে আগের মরা mount থাকলে `fusermount3 -uz` দিয়ে সরিয়ে দেয়।
2. `rclone mount ... &` চালিয়ে `wait` করে।
3. TERM এলে rclone-কে TERM পাঠায়, তারপর unmount করে বের হয়।

host-এ দেখা যায়, কারণ bind `:rshared`। অন্য container-এ পৌঁছায় তাদের `:rslave` bind দিয়ে।

## ১০. Image, export, update

```
Dockerfile:  FROM rclone/rclone:1.68.2
             COPY bin/ → /app,  deploy/ → /deploy
             ENV GDRIVE_BRIDGE_VERSION (build-arg VERSION), GDRIVE_BRIDGE_IMAGE_REF (build-arg IMAGE_REF)
             ENTRYPOINT sh /app/entrypoint.sh,  CMD uploader
```

- `export DIR`: `/deploy`-এর সব কিছু `DIR`-এ কপি করে। `.env` আর `jobs.conf` image-এ থাকেই না,
  তাই সেগুলো ছোঁয় না। `.env.example`-এর `GDRIVE_BRIDGE_IMAGE=` লাইনে নিজের `IMAGE_REF:VERSION`
  বসায়, আর `VERSION` ফাইল লেখে।
- `update.sh <tag>`: pull (fail হলে থামে) → `.env`-এ image বদলায় → নতুন image দিয়ে `export` →
  চালু service-গুলো `up -d`। script-এর পুরো কাজ একটা `main()` function-এর ভেতরে, কারণ `export`
  চলার সময় script ফাইলটা নিজেই বদলে যায়। function-টা sh আগেই পুরো পড়ে রাখে, তাই কাজে কোনো গোলমাল হয় না।

## ১১. Release pipeline

```
git tag v1.1 && git push origin v1.1
  └── .github/workflows/image.yml (on: push tags v*)
        ├── checks: uses ./.github/workflows/ci.yml   (lint: check-secrets, shellcheck, compose config;
        │                                               test: tests/run.sh image build করে)
        └── build (checks pass হলে): ghcr.io/<owner lowercase>/gdrive-bridge:v1.1 আর :latest push
                                      build-arg VERSION=v1.1, IMAGE_REF=ghcr.io/<owner>/gdrive-bridge
                                      OCI label: source, version, revision
```

প্রতিটা branch push-এ শুধু `ci.yml` চলে।
