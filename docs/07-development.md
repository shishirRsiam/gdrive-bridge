# Development guide

## Repo-র গঠন

| Path | কী | server-এ যায়? |
|------|----|----------------|
| `Dockerfile`, `.dockerignore` | image | না (image হয়ে যায়) |
| `bin/` | container-এর ভেতরের script (`/app`) | image-এর ভেতরে |
| `deploy/` | server-এর ফাইল (`/deploy`, `export` দিয়ে `/opt/gdrive-bridge`-এ) | হ্যাঁ |
| `scripts/` | শুধু development: `lint.sh`, `check-secrets.sh` | না |
| `tests/` | end-to-end test | না |
| `docs/` | এই ডকুমেন্টগুলো | না |
| `.github/workflows/` | `ci.yml` (প্রতি push), `image.yml` (`v*` tag) | না |
| `Makefile` | development command | না |
| `deploy/Makefile` | server-এর shortcut | হ্যাঁ |

নিয়ম: **server-এ যা লাগে তা `deploy/`-এ রাখুন।** এর বাইরের কিছু server-এ পৌঁছায় না।

## Code-এর নিয়ম

- **শুধু POSIX `sh`।** image-টা Alpine/busybox: bash, curl, jq, python নেই। আছে `wget`, `awk`,
  `sed`, `find`, `stat`, `tar`, `gzip`, `flock`, `fusermount3`, `nc`।
- **`shellcheck` পরিষ্কার রাখুন** (`make lint`)। কোনো warning বন্ধ করতে হলে সেই লাইনেই কারণ লিখুন:
  `# shellcheck disable=SC2086  # flags must word-split`।
- **image version pin করুন** (`rclone/rclone:1.68.2`, `alpine:3.20.3`)। `:latest` না।
- **কোনো secret না:** token, password, `rclone.conf`, `.env` repo বা image-এ যাবে না।
  `make check-secrets` এটা পরীক্ষা করে, CI-তেও।
- code comment ইংরেজিতে, ব্যবহারকারীর ডকুমেন্ট বাংলায়।
- log বা `last_run.json`-এ কখনো token, webhook URL বা config-এর ভেতরের লেখা যাবে না।
- `jobs.conf`-এর format আর `last_run.json`-এর field `v1.x`-এর মধ্যে বদলানো যাবে না, শুধু যোগ করা যাবে
  ([integration.md](04-integration.md#field-নিয়ে-নিশ্চয়তা))।

## কাজের চক্র

```sh
make image          # local image: gdrive-bridge:dev
make lint           # check-secrets + shellcheck (local বা docker-এ) + compose config
make test           # image build করে পুরো test (প্রায় ১ মিনিট, Google লাগে না)
```

test-এর ফাইল দেখতে চাইলে:

```sh
KEEP_TEST_DIR=1 sh tests/run.sh       # শেষে temp folder-এর path দেখায়
```

push হয়ে যাওয়া image test করতে:

```sh
TEST_IMAGE=ghcr.io/shishirrsiam/gdrive-bridge:v1.5 sh tests/run.sh
```

## Test কীভাবে কাজ করে

[tests/run.sh](../tests/run.sh):

1. image build করে (`gdrive-bridge:test`), অথবা `TEST_IMAGE` নেয়।
2. temp folder-এ outbox, একটা read-only data folder (`/data`, copy job-এর জন্য), state, logs, আর একটা **fake remote** বানায়।
   `rclone.conf`-এ `gdrive` হলো `type = alias`, যা container-এর `/remote` folder-কে দেখায়।
   তাই `gdrive:servers/...` মানে আসলে local folder-এ লেখা।
3. আসল [deploy/docker-compose.yml](../deploy/docker-compose.yml) আর
   [tests/compose.test.yml](../tests/compose.test.yml) একসাথে চালায়, আলাদা project নামে। override-টা `/remote`
   যোগ করে, আর একটা `hook` service (busybox `nc`) দেয় webhook ধরার জন্য।
4. uploader চলে নিজের uid দিয়ে (`UPLOADER_USER`), যাতে temp ফাইল root-এর না হয় আর মুছতে সমস্যা না হয়।
5. `touch -d '10 minutes ago'` / `'100 days ago'` দিয়ে ফাইলের বয়স বানিয়ে `MIN_AGE` আর retention পরীক্ষা করে।

ভাগগুলো: run 1 (move / copy / retention / fail হওয়া job), run 2 (ok), ভুল `HOST_LABEL`,
image command (`export`, `version`, rclone), `path` job (folder, ফাইল, space, নিষিদ্ধ path, `rclone.conf`
আর config folder বাদ, বদলানো ফাইল আবার যাওয়া), দুটো run একসাথে (lock), বাতিল lock, daemon
(startup, run-now, healthcheck, webhook)।

`path` test আসল host-এর `/` পড়ে (compose-এর `/:/host:ro`), তাই test-এর ফাইলগুলো temp folder-এর ভেতরেই
বানানো হয়, আর `path` দেওয়া হয় সেই temp folder-এর পুরো ঠিকানা দিয়ে।

### নতুন test যোগ করা

```sh
echo "== my feature"
# প্রস্তুতি: $T/outbox, $R (= fake remote-এর servers/testhost), $T/jobs.conf ...
rc=0
compose run --rm -T uploader --once >"$T/my.out" 2>&1 || rc=$?
check "description" [ "$rc" -eq 0 ]
check "file arrived" exists "$R/uploads/x.txt"
```

সাহায্যকারী function: `check`, `exists`, `missing`, `json_has`, `log_has`, `log_lacks`, `old`,
`wait_trigger`, `health_ok`, `health_fails`। আগের অংশের state পরের অংশে থেকে যায়, তাই নতুন ফাইলের নাম
আলাদা রাখুন।

## নতুন setting (env variable) যোগ করার ধাপ

1. `bin/uploader.sh` (বা যে script-এ লাগবে) ওপরে default সহ: `MY_SETTING=${MY_SETTING:-default}`
2. [deploy/docker-compose.yml](../deploy/docker-compose.yml)-এ সেই service-এর `environment:`-এ:
   `MY_SETTING: ${MY_SETTING:-default}`। এটা না দিলে `.env`-এর মান container-এ পৌঁছায় না।
3. [deploy/.env.example](../deploy/.env.example)-এ comment সহ।
4. [docs/configuration.md](01-configuration.md)-এর টেবিলে।
5. test।

পুরোনো server-এর `.env`-এ নতুন variable থাকবে না, তাই default এমন রাখুন যাতে আগের আচরণ বদলায় না।

## Release

```sh
git checkout main && git pull
make lint && make test
git push origin main
make release V=v1.5           # tag বানিয়ে push করে
gh run watch                  # image workflow: checks → build
```

তারপর server-এ: `cd /opt/gdrive-bridge && sh scripts/update.sh v1.5`।

version-এর নিয়ম:

| বদল | version |
|-----|---------|
| শুধু bug fix | `v1.0` → `v1.0.1` |
| নতুন feature, পুরোনো config চলে | `v1.0` → `v1.1` |
| `jobs.conf` / `.env` / JSON-এ এমন বদল যাতে পুরোনো config বা ERP ভাঙে | `v2.0`, সাথে upgrade-এর নিয়ম |

একই tag দুবার push করবেন না। ভুল release হলে নতুন version দিন। পুরোনো tag সরালে server-এর
pull করা image আর GitHub-এর image আলাদা হয়ে যায়।

## যা ইচ্ছে করে রাখা হয়নি

| জিনিস | কেন না |
|-------|--------|
| `sync` mode | local-এ ভুল করে মুছলে Drive থেকেও মুছে যায়, ব্যাকআপের উল্টো কাজ |
| `--copy-links` | symlink অনুসরণ করলে একই ফাইল দুবার যেত, বা source folder-এর বাইরের কিছু চলে যেত |
| নির্দিষ্ট কোনো app বা database-এর backup (যেমন Odoo, Postgres) | v1.1 থেকে সরানো হয়েছে। gdrive-bridge সাধারণ থাকবে: database backup container dump বানায়, gdrive-bridge সেই folder `path` দিয়ে নেয় |
| `path` job-এ retention বা `sync` | host থেকে মোছা ফাইল Drive-এ থেকে যাক, এটাই ব্যাকআপের উদ্দেশ্য। ভুল করে মোছা ফাইলও ফেরত পাওয়া যায় |
| container-এ Python / Node | image ছোট রাখা, শুধু busybox |
| ERP-র দিকের code | gdrive-bridge শুধু সাধারণ JSON পাঠায়, ERP নিজে সিদ্ধান্ত নেয় |
