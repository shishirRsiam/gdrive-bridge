# অন্য project-এর docker compose-এ কী করতে হবে

এই ডকুমেন্টটা তাদের জন্য, যাদের নিজের compose project (Odoo, কোনো web app, script ...) থেকে
Google Drive-এ ফাইল পাঠাতে হবে। gdrive-bridge server-এ আগে থেকেই চালু থাকতে হবে
(`/opt/gdrive-bridge`, দেখুন [README](../README.md#৫-প্রথম-server-এ-setup))।

**মূল কথা:** আপনার project কখনো Google Drive, rclone বা token-এর সাথে সরাসরি কাজ করে না।
শুধু একটা নির্দিষ্ট local folder-এ ফাইল রাখে। বাকিটা gdrive-bridge করে।

## কোন উপায়টা বেছে নেবেন

| দরকার | উপায় | অংশ |
|-------|-------|-----|
| ব্যাকআপ, export, report Drive-এ পাঠানো | **Outbox** (প্রায় সবসময় এটাই) | [১](#১-outbox-ফাইল-drive-এ-পাঠানো) |
| Odoo / Postgres database-এর রোজকার dump | **pg-backup service** | [২](#২-postgres-database-ব্যাকআপ) |
| Odoo-র attachment (filestore) | **filestore sidecar** | [৩](#৩-odoo-filestore-ব্যাকআপ) |
| Drive-এর ফাইল পড়া / দেখা | **Mount** (ঐচ্ছিক) | [৪](#৪-mount-drive-থেকে-পড়া) |

---

## ১. Outbox: ফাইল Drive-এ পাঠানো

```
আপনার container  ──লেখে──►  /srv/gdrive-outbox/<project>/report-20261129.pdf
                                    │  (প্রতি 5 মিনিটে, ফাইল অন্তত 2 মিনিট পুরোনো হলে)
                                    ▼
gdrive-bridge uploader  ──move──►  gdrive:servers/<HOST_LABEL>/uploads/<project>/report-20261129.pdf
                                    (upload সফল হলে local ফাইল মুছে যায়, 90 দিন পরে Drive থেকেও)
```

### ধাপ ১: project-এর নামে outbox folder বানান (একবার)

`/opt/gdrive-bridge/.env`-এ `OUTBOX_PROJECTS`-এ নাম যোগ করুন, তারপর `install.sh` চালান:

```sh
cd /opt/gdrive-bridge
nano .env                     # OUTBOX_PROJECTS=odoo,pg,misc,myapp
sh install.sh                 # /srv/gdrive-outbox/myapp বানায়: owner PUID:PGID, mode 2775
```

নিজে `mkdir` না করে `install.sh` দিয়েই বানান, যাতে owner আর permission ঠিক থাকে।
নাম ছোট হাতের অক্ষরে, স্পেস ছাড়া (`myapp`, `gems-shop`)। এই নামটাই Drive-এ folder হয়।

### ধাপ ২: আপনার compose-এ volume যোগ করুন

```yaml
services:
  myapp:
    image: myapp:1.2.3
    # ... আপনার বাকি config ...
    volumes:
      - /srv/gdrive-outbox/myapp:/export      # শুধু নিজের folder, পুরো outbox না
```

- **শুধু নিজের project-এর folder** mount করুন (`/srv/gdrive-outbox/myapp`), পুরো
  `/srv/gdrive-outbox` না। তাহলে এক project ভুল করে আরেকটার ফাইল ছুঁতে পারে না।
- container-এর ভেতরের path (`/export`) যেকোনো নাম হতে পারে। app-কে সেই path-এ লিখতে বলুন।

### ধাপ ৩: লেখার permission

folder-টা `PUID:PGID`-এর (সাধারণত `<user>`, `1000:1000`), mode `2775`। তাই container-কে
এগুলোর **একটা** হতে হবে:

| container কোন user-এ চলে | কী করবেন |
|--------------------------|----------|
| root | কিছু করতে হবে না |
| নিজের user (যেমন uid 101) | `group_add: ["1000"]` দিন (= `PGID`)। তাহলে group-এর লেখার অনুমতি পায় |
| যেকোনো user বেছে নেওয়া যায় | `user: "1000:1000"` (= `PUID:PGID`) |

```yaml
services:
  myapp:
    group_add: ["1000"]        # PGID, /opt/gdrive-bridge/.env-এ দেখুন
    volumes:
      - /srv/gdrive-outbox/myapp:/export
```

### ধাপ ৪: ফাইল লিখুন "অর্ধেক" অবস্থায় না

uploader `*.part`, `*.tmp`, `.~*` নামের ফাইল কখনো নেয় না, আর ২ মিনিটের চেয়ে নতুন ফাইলও নেয় না।
নিয়ম: **আগে `.part` নামে লিখুন, পুরো শেষ হলে আসল নামে `mv` করুন।** একই folder-এর ভেতরে
`mv` এক মুহূর্তে হয়, তাই uploader কখনো আধা-লেখা ফাইল দেখে না।

Shell:

```sh
f=/export/report-$(date +%Y%m%d-%H%M).csv
generate_report > "$f.part" && mv "$f.part" "$f"
```

pg_dump বা অন্য বড় dump:

```sh
f=/export/mydb-$(date +%Y%m%d-%H%M).sql.gz
pg_dump -h db -U myuser mydb | gzip > "$f.part" && mv "$f.part" "$f"
```

Python:

```python
import os, datetime
name = f"/export/report-{datetime.datetime.now():%Y%m%d-%H%M}.csv"
with open(name + ".part", "w") as fh:
    fh.write(data)
os.replace(name + ".part", name)     # শেষ হলে তবেই আসল নাম
```

### ধাপ ৫: নামের নিয়ম

- **নামে সময় রাখুন** (`report-20261129-0230.csv`)। একই নামের ফাইল আবার এলে Drive-এর
  আগের ফাইলটা বদলে যায় (overwrite হয়)।
- sub-folder বানাতে পারেন (`/export/2026/11/x.csv`)। Drive-এও একই গঠন থাকবে
  (`uploads/myapp/2026/11/x.csv`), আর upload-এর পর খালি sub-folder local থেকে মুছে যায়।
  `myapp/` folder নিজে কখনো মোছে না।
- symlink পাঠানো যায় না (বাদ যায়)। আসল ফাইল রাখুন।

### ধাপ ৬: কাজ করছে কি না দেখুন

```sh
cd /opt/gdrive-bridge
docker compose exec uploader touch /state/run-now        # 5 মিনিট অপেক্ষা না করে এখনই
sh scripts/status.sh                                     # শেষ run, কতগুলো ফাইল গেল
sh scripts/drive-ls.sh servers/$(grep ^HOST_LABEL= .env | cut -d= -f2)/uploads/myapp
```

### পুরো উদাহরণ: রোজ রাতে একটা report

```yaml
services:
  myapp-report:
    image: alpine:3.20.3
    restart: unless-stopped
    user: "1000:1000"                       # PUID:PGID
    environment:
      TZ: Asia/Dhaka
    volumes:
      - /srv/gdrive-outbox/myapp:/export
    command:
      - /bin/sh
      - -c
      - |
        while :; do
          f=/export/report-$$(date +%Y%m%d-%H%M).txt
          date > "$$f.part" && mv "$$f.part" "$$f"
          sleep 86400
        done
```

(compose ফাইলে `$` লিখতে `$$` দিতে হয়।)

### Outbox-এর নিয়মের সারাংশ

- ✅ নিজের folder `/srv/gdrive-outbox/<project>` mount করুন
- ✅ `.part` নামে লিখে শেষে `mv` করুন
- ✅ নামে তারিখ-সময় রাখুন
- ✅ ফাইল চলে যাবে ধরে নিন: upload-এর পর local কপি থাকে না। local কপি রাখতে চাইলে নিজের
  কোনো folder-এ রাখুন, আর তার জন্য আলাদা `copy` job দিন ([configuration.md](01-configuration.md#২-jobsconf))
- ❌ outbox-এ এমন কিছু রাখবেন না যেটা app আবার পড়বে
- ❌ পুরো `/srv/gdrive-outbox` mount করবেন না
- ❌ token, password বা `.env` পাঠাবেন না: Drive-এ সেগুলো encrypted থাকে না

---

## ২. Postgres database ব্যাকআপ

এটা যোগ করবেন **Postgres যে compose project-এ চলে** (Odoo / ERP) সেখানে, gdrive-bridge-এ না।
ফাইল: [deploy/examples/postgres-backup/compose.snippet.yml](../deploy/examples/postgres-backup/compose.snippet.yml)
(server-এ `/opt/gdrive-bridge/examples/postgres-backup/`)।

### ধাপ ১: আসল নামগুলো খুঁজুন

Odoo project-এর folder-এ (`db` এর জায়গায় আপনার Postgres service-এর নাম):

```sh
docker compose ps                                  # Postgres service-এর নাম
docker compose exec db postgres --version          # major version, যেমন 16
docker compose exec db env | grep POSTGRES_USER    # DB user (Odoo-তে সাধারণত odoo)
docker compose exec db psql -U odoo -l             # কোন কোন database আছে
```

### ধাপ ২: সেই project-এর `.env`-এ যোগ করুন

```sh
PG_MAJOR=16                    # postgres --version-এর বড় সংখ্যা। image tag এর চেয়ে কম হলে চলবে না
PG_BACKUP_HOST=db              # Postgres service-এর নাম
PG_BACKUP_DB=gemten            # database (একাধিক হলে comma দিয়ে: gemten,test)
PG_BACKUP_USER=odoo
# POSTGRES_PASSWORD সাধারণত আগে থেকেই আছে (Odoo stack-এর db service এটা ব্যবহার করে)
```

### ধাপ ৩: compose-এ service যোগ করুন

snippet-টার `pg-backup` service সেই project-এর `docker-compose.yml`-এর `services:`-এর নিচে
বসান, আর `depends_on`-এ নিজের Postgres service-এর নাম দিন। যোগ করার পর ফাইলটা দেখতে এমন হবে:

```yaml
services:
  db:                                   # আপনার আগে থেকে থাকা Postgres
    image: postgres:16
    environment:
      POSTGRES_USER: odoo
      POSTGRES_PASSWORD: ${POSTGRES_PASSWORD}
      POSTGRES_DB: postgres
    volumes:
      - odoo-db-data:/var/lib/postgresql/data

  odoo:                                 # আপনার আগে থেকে থাকা Odoo
    image: odoo:17
    depends_on: [db]
    volumes:
      - odoo-web-data:/var/lib/odoo

  pg-backup:                            # নতুন
    image: prodrigestivill/postgres-backup-local:${PG_MAJOR}
    restart: unless-stopped
    depends_on: [db]
    environment:
      POSTGRES_HOST: ${PG_BACKUP_HOST}
      POSTGRES_DB: ${PG_BACKUP_DB}
      POSTGRES_USER: ${PG_BACKUP_USER}
      POSTGRES_PASSWORD: ${POSTGRES_PASSWORD}
      POSTGRES_EXTRA_OPTS: "-Z1"
      SCHEDULE: "@daily"
      BACKUP_KEEP_DAYS: 7
      BACKUP_KEEP_WEEKS: 4
      BACKUP_KEEP_MONTHS: 6
      TZ: Asia/Dhaka
    volumes:
      - /var/backups/postgres:/backups
    logging:
      driver: json-file
      options: { max-size: "10m", max-file: "3" }

volumes:
  odoo-db-data:
  odoo-web-data:
```

(`db` আর `odoo`-এর অংশ শুধু বোঝানোর জন্য। আপনার নিজেরটা যেমন আছে তেমন রাখুন।)

### ধাপ ৪: চালু করে পরীক্ষা

```sh
docker compose up -d pg-backup
docker compose exec pg-backup /backup.sh          # এখনই একটা dump
ls -la /var/backups/postgres/daily/               # gemten-20261129.sql.gz আর gemten-latest.sql.gz (symlink)
```

gdrive-bridge সেটা `gdrive:servers/<HOST_LABEL>/pg-backups/daily/`-এ পাঠাবে (২ মিনিট পার হলে,
পরের run-এ)। পরীক্ষা: `cd /opt/gdrive-bridge && sh scripts/restore-test.sh`।

**`SCHEDULE: "@daily"` মানে রাত 00:00 (Asia/Dhaka)।** অন্য সময় চাইলে cron format দিন,
যেমন `"30 2 * * *"` (রাত 2:30)।

### পরিষ্কার বিভাজন

- **Local (`/var/backups/postgres`):** backup container নিজেই রাখে 7টা দৈনিক, 4টা সাপ্তাহিক,
  6টা মাসিক dump।
- **Drive:** gdrive-bridge রাখে শুধু `daily/`, 60 দিন।

server হারালে Drive-এ থাকে শেষ 60 দিনের দৈনিক dump। আরো পুরোনো মাসিক কপি চাইলে
[configuration.md](01-configuration.md#উদাহরণ)-এর `monthly` job দেখুন।

---

## ৩. Odoo filestore ব্যাকআপ

DB dump-এ Odoo-র attachment (ছবি, PDF, invoice ...) থাকে না। সেগুলো থাকে
`/var/lib/odoo/filestore/<db>`-এ। **DB আর filestore দুটো ছাড়া Odoo পুরো ফেরত আসে না।**

ফাইল: [deploy/examples/odoo-filestore/compose.snippet.yml](../deploy/examples/odoo-filestore/compose.snippet.yml)।
এটাও যাবে Odoo project-এর compose-এ।

### ধাপ ১: Odoo-র data volume খুঁজুন

Odoo service-এর `volumes:` দেখুন। যেটা `/var/lib/odoo`-তে mount হয় সেটাই:

```yaml
  odoo:
    volumes:
      - odoo-web-data:/var/lib/odoo        # ← এই নাম: odoo-web-data
```

অথবা চালু container থেকে:

```sh
docker compose exec odoo ls /var/lib/odoo/filestore      # DB-র নামে folder দেখাবে
```

### ধাপ ২: `.env`-এ যোগ করুন

```sh
GDRIVE_BRIDGE_IMAGE=ghcr.io/shishirrsiam/gdrive-bridge:v1.0   # /opt/gdrive-bridge/.env-এর মতো একই version
ODOO_DB=gemten                       # filestore-এর ভেতরের folder-এর নাম = DB নাম
ODOO_DATA_VOLUME=odoo-web-data       # ধাপ ১-এর নাম (named volume বা host path)
FILESTORE_BACKUP_TIME=00:30          # pg dump (00:00)-এর কাছাকাছি
```

### ধাপ ৩: service যোগ করুন

```yaml
services:
  # ... db, odoo, pg-backup ...

  odoo-filestore-backup:
    image: ${GDRIVE_BRIDGE_IMAGE}
    restart: unless-stopped
    user: "0:0"                           # filestore odoo user-এর, পড়তে root লাগে
    command: ["filestore"]
    environment:
      ODOO_DB: ${ODOO_DB}
      BACKUP_TIME: ${FILESTORE_BACKUP_TIME:-02:30}
      TZ: Asia/Dhaka
    volumes:
      - ${ODOO_DATA_VOLUME}:/var/lib/odoo:ro       # শুধু পড়া
      - /srv/gdrive-outbox/odoo:/outbox
      - odoo-filestore-backup-state:/state
    logging:
      driver: json-file
      options: { max-size: "10m", max-file: "3" }

volumes:
  # ... আগের volume-গুলো ...
  odoo-filestore-backup-state:
```

`ODOO_DATA_VOLUME` named volume হলে সেটা এই compose ফাইলের `volumes:`-এ আগে থেকেই আছে (Odoo
ব্যবহার করে), তাই আবার লিখতে হবে না।

### ধাপ ৪: পরীক্ষা

```sh
docker compose up -d odoo-filestore-backup
docker compose run --rm -e RUN_ON_START=true odoo-filestore-backup   # এখনই একবার (Ctrl+C দিয়ে থামান)
ls -la /srv/gdrive-outbox/odoo/       # odoo-filestore-gemten-20261129-0030.tar.gz
docker compose logs odoo-filestore-backup
```

কয়েক মিনিট পরে ফাইলটা outbox থেকে চলে যাবে, আর Drive-এ পাওয়া যাবে
`servers/<HOST_LABEL>/uploads/odoo/`-এ।

---

## ৪. Mount: Drive থেকে পড়া

শুধু তখন, যখন app-কে Drive-এর ফাইল **পড়তে** হবে (যেমন পুরোনো report দেখানো)। আগে gdrive-bridge-এ
mount চালু করুন:

```sh
cd /opt/gdrive-bridge && docker compose --profile mount up -d mount
ls /mnt/gdrive/servers/
```

আপনার compose-এ:

```yaml
services:
  myapp:
    volumes:
      - /mnt/gdrive:/gdrive:rslave           # পুরো /mnt/gdrive, :rslave সহ
```

- **পুরো `/mnt/gdrive` দিন, sub-folder না।** sub-folder দিলে mount restart হওয়ার পর container
  পুরোনো মরা mount-এ আটকে থাকে। `:rslave` না দিলে নতুন mount container-এ পৌঁছায়ই না।
- **লেখার জন্য mount ব্যবহার করবেন না।** network-এর সমস্যায় লেখা নীরবে আধা-আধি থেকে যেতে
  পারে। লেখার জন্য outbox ব্যবহার করুন।
- শুধু rclone-এর (এই client ID দিয়ে) বানানো ফাইল দেখা যায় (`drive.file` scope)। ব্রাউজারে হাতে
  upload করা ফাইল দেখা যাবে না।
- mount বন্ধ থাকলে `/gdrive` খালি দেখাবে। app যেন এটা সামলাতে পারে।

---

## ৫. Checklist: নতুন project যোগ করার সময়

- [ ] `/opt/gdrive-bridge/.env`-এর `OUTBOX_PROJECTS`-এ নাম যোগ করে `sh install.sh`
- [ ] compose-এ `/srv/gdrive-outbox/<project>:/export`
- [ ] container root না হলে `user: "PUID:PGID"` অথবা `group_add: ["PGID"]`
- [ ] লেখা `.part` → `mv`, নামে তারিখ-সময়
- [ ] `docker compose exec uploader touch /state/run-now` দিয়ে পরীক্ষা, তারপর `scripts/status.sh`
- [ ] Postgres থাকলে: `pg-backup` service, `restore-test.sh` একবার
- [ ] Odoo থাকলে: filestore sidecar-ও

## ৬. সাধারণ ভুল

| ভুল | কী হয় | ঠিক করা |
|-----|--------|---------|
| `.part` ছাড়া সরাসরি বড় ফাইল লেখা | ধীরে লেখা হলে uploader আধা ফাইল নিয়ে যেতে পারে (`MIN_AGE` এটা অনেকটা আটকায়, কিন্তু পুরো নিশ্চিত না) | `.part` → `mv` |
| প্রতিবার একই নাম (`backup.sql.gz`) | Drive-এ আগেরটা বদলে যায়, কোনো ইতিহাস থাকে না | নামে তারিখ |
| `mkdir /srv/gdrive-outbox/x` হাতে, root দিয়ে | অন্য container লিখতে পারে না (`Permission denied`) | `install.sh` দিয়ে বানান |
| outbox-এ রাখা ফাইল app পরে খোঁজে | ফাইল আর থাকে না (Drive-এ চলে গেছে) | local কপি আলাদা folder-এ |
| দুই server-এ একই `HOST_LABEL` | একটা আরেকটার ফাইল overwrite করে | প্রতিটা server-এ আলাদা |
| mount-এ sub-folder bind | mount restart-এর পরে ফাঁকা বা `Transport endpoint is not connected` | পুরো `/mnt/gdrive:...:rslave` |
| `pg-backup`-এর `PG_MAJOR` server-এর চেয়ে কম | `pg_dump: server version mismatch` | `PG_MAJOR` = server-এর version বা বেশি |
