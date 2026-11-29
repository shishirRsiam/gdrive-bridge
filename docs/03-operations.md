# Operations runbook

সব command `/opt/gdrive-bridge` folder থেকে চালাতে হয় (`cd /opt/gdrive-bridge`)।
server-এ `make` থাকলে `make help` দিয়ে একই কাজের shortcut দেখা যায়।

## ১. রোজকার command

| কাজ | command |
|-----|---------|
| সব কিছুর অবস্থা (শেষ run, container, শেষ 20 লাইন log) | `sh scripts/status.sh` |
| live log | `docker compose logs -f uploader` |
| log ফাইল (rotate হয়, `.1` `.2` সহ) | `less /srv/gdrive-bridge/logs/uploader.log` |
| এখনই একটা run | `docker compose exec uploader touch /state/run-now` (10 সেকেন্ডের মধ্যে শুরু হয়) |
| Drive-এ কী আছে | `sh scripts/drive-ls.sh servers/<HOST_LABEL>` (দ্বিতীয় argument: depth, যেমন `2`) |
| Drive-এর জায়গা | `docker compose run --rm --no-deps uploader about gdrive:` |
| container-এর health | `docker compose ps` (STATUS-এ `healthy` / `unhealthy`) |
| কোন version চলছে | `cat VERSION` আর `grep GDRIVE_BRIDGE_IMAGE .env` |
| বন্ধ / চালু | `docker compose down` / `docker compose up -d` |

### `status.sh`-এর output পড়া

```
status:   ok   (trigger: schedule, 8s)
remote:   gdrive: ok
  [OK] move /outbox -> gdrive:servers/server1/uploads  files=3 bytes=52311 deleted=0
  [OK] path /etc/nginx -> gdrive:servers/server1/files/etc/nginx  files=0 bytes=0 deleted=0
last success: 212s ago
```

- `files`: এই run-এ কতগুলো ফাইল upload হলো। `path` job-এ বেশিরভাগ সময় `0`, কারণ শুধু বদলানো ফাইল যায়।
- `path` লাইনগুলো শুধু সেই run-এ দেখা যায় যেখানে scan হয়েছে (প্রতি `PATHS_INTERVAL` মিনিটে)।
- `deleted`: retention-এ Drive থেকে কতগুলো মুছল।
- `[SKIPPED]`: source folder বা path এখনো নেই। এটা ভুল না, তবে বানানটা দেখে নিন।
- `[FAIL]`: নিচে `error:` লাইনে কারণ থাকে। [৫](#৫-সমস্যা-হলে) দেখুন।

## ২. নিয়মিত check

| কখন | কী দেখবেন | কীভাবে |
|-----|-----------|--------|
| প্রতি সপ্তাহ | uploader `healthy`, শেষ run `ok` | `sh scripts/status.sh` |
| প্রতি সপ্তাহ | সবচেয়ে বেশি বদলানো folder-এ (যেমন database dump) আজকের ফাইল Drive-এ আছে | `sh scripts/drive-ls.sh servers/<HOST_LABEL>/files/<path> 1` |
| প্রতি মাস | একটা ফাইল আসলে ফেরত আনা যায় | [05-disaster-recovery](05-disaster-recovery.md) বা [guide/09](guide/09-restore.md) |
| প্রতি মাস | Drive-এ জায়গা আছে | `docker compose run --rm --no-deps uploader about gdrive:` |
| প্রতি মাস | server-এর disk | `df -h / /srv` |
| নতুন version এলে | release notes দেখে upgrade | [৪](#৪-upgrade-ও-rollback) |

webhook চালু থাকলে (`NOTIFY_WEBHOOK_URL`, [integration.md](04-integration.md)) সাপ্তাহিক check-এর
বেশিরভাগটাই ERP নিজে করতে পারে।

## ৩. সাধারণ পরিবর্তন

### নতুন project-কে outbox দেওয়া

পুরো ধাপ: [other-projects.md](02-other-projects.md)। সংক্ষেপে:

```sh
nano .env                 # OUTBOX_PROJECTS=misc,newapp
sh install.sh             # folder বানায়, বাকি কিছু বদলায় না
```

### server-এর কোনো folder বা ফাইলের ব্যাকআপ যোগ করা

`jobs.conf`-এ এক লাইন: `path /etc/nginx`। বিস্তারিত: [01-configuration §২ক](01-configuration.md#ক-path-host-এর-ফাইল-বা-folder-এর-ব্যাকআপ),
সহজ ভাষায়: [guide/04](guide/04-add-paths.md)।

### job যোগ করা বা retention বদলানো

```sh
nano jobs.conf
docker compose exec uploader touch /state/run-now
sh scripts/status.sh
```

restart লাগে না, কারণ প্রতি run-এ ফাইল নতুন করে পড়া হয়। নিয়ম: [configuration.md](01-configuration.md#২-jobsconf)।
retention কমালে পরের run-এই পুরোনো ফাইল মুছে যাবে। আগে
`sh scripts/drive-ls.sh servers/<HOST_LABEL>/...` দিয়ে দেখে নিন কী কী যাবে।

### `.env` বদলানো

```sh
nano .env
docker compose up -d      # বদলানো setting দিয়ে container নতুন করে বানায়
```

### upload কিছুক্ষণ থামানো

```sh
docker compose stop uploader      # outbox-এ ফাইল জমতে থাকবে, কিছু হারাবে না
docker compose start uploader     # চালু হওয়ার সাথে সাথে একটা run হয়
```

## ৪. Upgrade ও rollback

```sh
sh scripts/update.sh v1.5     # নতুন version
sh scripts/update.sh v1.0     # আগের version-এ ফেরত (একই ভাবে)
```

`update.sh` আগে image pull করে। pull না হলে কিছুই বদলায় না। তারপর `.env`-এ version বসায়,
`docker-compose.yml`, scripts, examples নতুন করে নামায় (`.env` আর `jobs.conf` রেখে দেয়), আর
চালু service-গুলো নতুন করে চালায়।

upgrade-এর পর:

```sh
diff <(grep -o '^[A-Z_]*=' .env | sort) <(grep -o '^[A-Z_]*=' .env.example | sort)   # নতুন setting এসেছে কি না
docker compose exec uploader touch /state/run-now && sleep 20 && sh scripts/status.sh
```

## ৫. সমস্যা হলে

### uploader `unhealthy`

মানে `HEALTH_MAX_AGE`-এর (default 20 মিনিট) মধ্যে কোনো সফল run হয়নি।

```sh
sh scripts/status.sh                         # কোন job fail, কী error
docker compose logs --tail 100 uploader
```

তারপর error অনুযায়ী:

| error-এ লেখা | কী করবেন |
|--------------|----------|
| `invalid_grant`, `token expired`, `empty token` | আবার login: [guide/08](guide/08-problems.md#google-এর-চাবি-বাতিল-invalid_grant-token-expired-empty-token)। তারপর নতুন `rclone.conf` বাকি server-এ কপি করুন |
| `rateLimitExceeded`, `403` | কিছুক্ষণ পরে নিজেই ঠিক হয়। বারবার হলে নিজের client ID ব্যবহার করুন (README §৪), আর `RCLONE_EXTRA_FLAGS`-এ `--tpslimit 4` দিন |
| `storageQuotaExceeded` | Drive ভরে গেছে: retention কমান, Drive-এর trash খালি করুন, বা storage কিনুন |
| `remote 'x' is not defined` | `jobs.conf`-এ remote-এর নামে ভুল, অথবা `rclone.conf`-এ সেই remote নেই |
| `HOST_LABEL is empty or invalid` | `.env`-এ `HOST_LABEL` দিন, তারপর `docker compose up -d` |
| `remote check FAILED` | network বা Google-এর সমস্যা। `docker compose run --rm --no-deps uploader lsd gdrive:` দিয়ে নিজে দেখুন |

### "another run is still in progress"

আগের run এখনো চলছে, যেমন বড় ফাইল upload হচ্ছে। এটা স্বাভাবিক, পরের বার চলবে। container
restart হলে পুরোনো lock নিজে থেকেই সরে যায়।

### ফাইল outbox-এ পড়ে আছে, যাচ্ছে না

একে একে দেখুন:
1. নাম `.part`, `.tmp` বা `.~` দিয়ে কি? এগুলো ইচ্ছে করেই বাদ যায়।
2. ফাইল ২ মিনিটের চেয়ে নতুন কি?
3. ফাইলটা symlink কি?
4. `sh scripts/status.sh`-এ move job কি `FAIL`?
5. `docker compose logs uploader | grep <ফাইলের নাম>`

### mount কাজ করছে না

```sh
sudo fusermount3 -uz /mnt/gdrive || sudo fusermount -uz /mnt/gdrive
docker compose --profile mount up -d --force-recreate mount
docker compose logs --tail 30 mount
```

যে container mount ব্যবহার করে সেগুলো restart করুন।

## ৬. `rclone.conf` আর নিরাপত্তা

`rclone.conf` থাকে `/opt/gdrive-bridge/rclone/rclone.conf`-এ (পুরোনো v1.0 install-এ `/opt/rclone/`)।
এতে Google-এর refresh token থাকে, এটা **পাসওয়ার্ডের মতোই গোপন**।

- folder 700, ফাইল 600, owner root: `sudo stat -c '%a %U %n' /opt/gdrive-bridge/rclone /opt/gdrive-bridge/rclone/rclone.conf`।
  `install.sh` mode দেখে, ভুল থাকলে ঠিক করে দেয়।
- token নিজে নিজেই refresh হয় (প্রায় প্রতি ঘণ্টায়)। হাতে কিছু করতে হয় না।
- কখনো git, chat, email বা image-এ যাবে না। `.gitignore` আর `.dockerignore`-এ আছে, আর `make check-secrets`
  (CI-তেও চলে) repo-তে এমন কিছু পেলে fail করে। `path` job কখনো `rclone.conf*` বা config folder upload করে না।
- কোনো server-এ আবার login করলে নতুন `rclone.conf` বাকি server-এও কপি করুন ([guide/07](guide/07-new-server.md))।
- ফাঁস হয়েছে মনে হলে: Google Account → Security → Third-party access থেকে app-টার access মুছে দিন। তাতে সব
  server-এর access একসাথে বাতিল হয়। তারপর একবার login করে নতুন `rclone.conf` সব server-এ দিন। নিজের Client ID
  থাকলে Cloud Console-এ client secret-ও rotate করুন।
- `RCLONE_EXTRA_FLAGS`-এ secret দেবেন না, কারণ log-এ লেখা হয়। webhook URL log-এ লেখা হয় না।
- scope `drive.file` রাখুন: rclone শুধু নিজের বানানো ফাইল ছুঁতে পারে, পুরো Drive না।
- uploader container host-এর পুরো `/` **শুধু পড়তে** পারে (`path` job-এর জন্য), লিখতে পারে না। কোন
  ফাইল Drive-এ যাবে, সেটা ঠিক হয় শুধু `jobs.conf`-এর `path` লাইন থেকে।

## ৭. একটা server সরিয়ে দেওয়া (decommission)

```sh
cd /opt/gdrive-bridge
docker compose exec uploader touch /state/run-now    # outbox-এ যা আছে শেষবার পাঠাতে
sleep 60 && sh scripts/status.sh                     # নিশ্চিত হোন সব ok
docker compose --profile mount down
sudo rm -r /opt/gdrive-bridge/rclone                 # এই server-এ token আর রাখবেন না
```

Drive-এ `servers/<HOST_LABEL>/` থেকেই যায়। এখন আর কোনো retention সেটা মুছবে না। পুরোনো
ব্যাকআপ রেখে দিন, যতদিন দরকার। আর দরকার না থাকলে, **ভালো করে দেখে নিয়ে**, অন্য যেকোনো
চালু server থেকে মুছুন:

```sh
sh scripts/drive-ls.sh servers/<old-label> 1                                  # আগে দেখুন
docker compose run --rm --no-deps uploader purge gdrive:servers/<old-label>   # পুরো folder মুছে যায়, ফেরত আসে না
```

## ৮. Drive-এর folder-এর গঠন

```
gdrive:
└── servers/
    ├── server1/
    │   ├── files/         path লাইনের কপি, host-এর ঠিকানা ধরে (মোছে না)
    │   │   ├── etc/nginx/...
    │   │   └── var/backups/mydb/...
    │   └── uploads/       outbox থেকে move করা (90 দিন)
    │       ├── misc/
    │       └── <project>/
    └── server2/
        └── ...
```
