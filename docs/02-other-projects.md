# অন্য project-এর docker compose-এ কী করতে হবে

এই ডকুমেন্টটা তাদের জন্য, যাদের নিজের compose project (কোনো web app, script ...) থেকে
Google Drive-এ ফাইল পাঠাতে হবে। gdrive-bridge server-এ আগে থেকেই চালু থাকতে হবে
(`/opt/gdrive-bridge`, দেখুন [guide/01](guide/01-server-setup.md))। সহজ ভাষার সংস্করণ: [guide/05](guide/05-other-app.md)।

**মূল কথা:** আপনার project কখনো Google Drive, rclone বা token-এর সাথে সরাসরি কাজ করে না।
শুধু একটা নির্দিষ্ট local folder-এ ফাইল রাখে। বাকিটা gdrive-bridge করে।

## কোন উপায়টা বেছে নেবেন

| দরকার | উপায় | অংশ |
|-------|-------|-----|
| app-এর বানানো ফাইল (export, report, dump) Drive-এ **পাঠানো** (পরে server থেকে মুছে যায়) | **Outbox** | [১](#১-outbox-ফাইল-drive-এ-পাঠানো) |
| server-এর কোনো folder বা ফাইলের **কপি** Drive-এ রাখা (server-এ থেকে যায়) | **`path` লাইন**, compose-এ কিছু করতে হয় না | [configuration §২ক](01-configuration.md#ক-path-host-এর-ফাইল-বা-folder-এর-ব্যাকআপ), [guide/03](guide/03-add-paths.md) |
| database-এর ব্যাকআপ | আপনার নিজের database backup container dump বানাবে একটা folder-এ, সেই folder `path` দিয়ে, অথবা outbox-এ লিখে | [guide/03](guide/03-add-paths.md#database-এর-ব্যাকআপ) |
| Drive-এর ফাইল পড়া / দেখা | **Mount** (ঐচ্ছিক) | [২](#২-mount-drive-থেকে-পড়া) |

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
nano .env                     # OUTBOX_PROJECTS=misc,myapp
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

## ২. Mount: Drive থেকে পড়া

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

## ৩. Checklist: নতুন project যোগ করার সময়

- [ ] `/opt/gdrive-bridge/.env`-এর `OUTBOX_PROJECTS`-এ নাম যোগ করে `sh install.sh`
- [ ] compose-এ `/srv/gdrive-outbox/<project>:/export`
- [ ] container root না হলে `user: "PUID:PGID"` অথবা `group_add: ["PGID"]`
- [ ] লেখা `.part` → `mv`, নামে তারিখ-সময়
- [ ] `docker compose exec uploader touch /state/run-now` দিয়ে পরীক্ষা, তারপর `scripts/status.sh`
- [ ] ফাইলের কপি server-এও রাখতে চাইলে outbox না, `path` লাইন ব্যবহার করুন

## ৪. সাধারণ ভুল

| ভুল | কী হয় | ঠিক করা |
|-----|--------|---------|
| `.part` ছাড়া সরাসরি বড় ফাইল লেখা | ধীরে লেখা হলে uploader আধা ফাইল নিয়ে যেতে পারে (`MIN_AGE` এটা অনেকটা আটকায়, কিন্তু পুরো নিশ্চিত না) | `.part` → `mv` |
| প্রতিবার একই নাম (`backup.sql.gz`) | Drive-এ আগেরটা বদলে যায়, কোনো ইতিহাস থাকে না | নামে তারিখ |
| `mkdir /srv/gdrive-outbox/x` হাতে, root দিয়ে | অন্য container লিখতে পারে না (`Permission denied`) | `install.sh` দিয়ে বানান |
| outbox-এ রাখা ফাইল app পরে খোঁজে | ফাইল আর থাকে না (Drive-এ চলে গেছে) | local কপি আলাদা folder-এ |
| দুই server-এ একই `HOST_LABEL` | একটা আরেকটার ফাইল overwrite করে | প্রতিটা server-এ আলাদা |
| mount-এ sub-folder bind | mount restart-এর পরে ফাঁকা বা `Transport endpoint is not connected` | পুরো `/mnt/gdrive:...:rslave` |
| চলমান database-এর folder (`/var/lib/docker/...`) `path`-এ দেওয়া | নিষিদ্ধ, job fail করে। দিলেও কপি নষ্ট হত | database backup container-এর dump-এর folder দিন |
