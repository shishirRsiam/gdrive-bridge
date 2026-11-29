# ৬. অন্য কোনো app থেকে ফাইল পাঠানো

**কখন লাগে:** server-এ কোনো app চলছে (website, report তৈরির প্রোগ্রাম ...), আর সেই app নিজে মাঝে মাঝে
এমন ফাইল বানায় যেগুলো Drive-এ **পাঠিয়ে দিতে** চান (পাঠানোর পরে server থেকে মুছে যাবে)।

> শুধু server-এর কোনো folder-এর কপি Drive-এ রাখতে চাইলে (server-এ যেমন আছে তেমনই থাকবে), এই পাতা লাগবে না।
> [04 - ফাইল আর folder যোগ করা](04-add-paths.md) অনেক সহজ।

**কীভাবে কাজ করে:** app-টা একটা নির্দিষ্ট folder-এ ("ডাকবাক্সে") ফাইল রাখবে। পিয়ন প্রতি ৫ মিনিটে সেগুলো
Drive-এর `servers/<server>/uploads/<app-এর নাম>/`-এ নিয়ে যাবে, আর server থেকে মুছে দেবে।

**দুটো ভাগ:**
1. **ভাগ ১ (আপনি পারবেন):** ডাকবাক্স বানানো, app-কে সেটা দেখানো।
2. **ভাগ ২ (app-এর developer):** app যেন ফাইলটা সঠিকভাবে লেখে। এটা app-এর code-এর কাজ। developer-কে
   [02-other-projects.md](../02-other-projects.md) পাতাটা দেখান।

---

## ভাগ ১, ধাপ ১: app-এর জন্য ডাকবাক্স বানানো

app-এর জন্য একটা ছোট নাম ঠিক করুন: ইংরেজি ছোট হাতের অক্ষর, স্পেস ছাড়া, যেমন `website` বা `reports`।
এই নামটাই Drive-এ folder হবে।

```sh
cd /opt/gdrive-bridge
nano .env
```

`OUTBOX_PROJECTS=` লাইন খুঁজুন। শেষে কমা দিয়ে নামটা যোগ করুন:

```
OUTBOX_PROJECTS=misc,website
```

save (`Ctrl+O`, Enter), বের হোন (`Ctrl+X`), তারপর:

```sh
sh install.sh
```

✅ লাইনগুলোর মধ্যে থাকবে: `ok outbox /srv/gdrive-outbox/website`।

## ভাগ ১, ধাপ ২: app-কে ডাকবাক্স দেখানো

app-এর folder খুঁজুন। প্রথমে চালু container-গুলোর নাম দেখুন:

```sh
docker ps --format '{{.Names}}   {{.Image}}'
```

app-এর container-এর নাম (প্রথম শব্দ) `<container>`-এর জায়গায় বসান:

```sh
docker inspect <container> --format '{{ index .Config.Labels "com.docker.compose.project.working_dir" }}'
```

যে ঠিকানা দেখাবে, সেখানে যান, আর service-এর নাম দেখুন:

```sh
cd /opt/website                     # ← app-এর folder
docker compose ps --format '{{.Service}}'
```

যে service ফাইল বানায় তার নাম নিন (যেমন `web`)। তারপর একটা ছোট ফাইল বানান। `web` আর `website`
বদলে নিজের নাম দিন:

```sh
cat > backup-outbox.yml <<'EOF'
services:
  web:
    volumes:
      - /srv/gdrive-outbox/website:/export
EOF
```

এবার `.env`-এ জুড়ে দিন:

```sh
nano .env
```

শেষে যোগ করুন (প্রথম নাম = app-এর compose ফাইলের নাম):

```
COMPOSE_FILE=docker-compose.yml:backup-outbox.yml
```

পরীক্ষা করে চালু করুন:

```sh
docker compose config --services       # ✅ লাল লেখা ছাড়া service-গুলোর নাম
docker compose up -d
```

এখন app-এর ভেতরে `/export` folder-টাই আসলে ডাকবাক্স। developer-কে বলুন: **"ফাইলগুলো `/export`-এ রাখবেন,
আগে `.part` নামে লিখে শেষে আসল নামে বদলাবেন, আর নামে তারিখ রাখবেন।"**

## ভাগ ১, ধাপ ৩: পরীক্ষা

একটা পরীক্ষার ফাইল রাখুন:

```sh
echo test > /srv/gdrive-outbox/website/test-$(date +%Y%m%d).txt
touch -d '5 minutes ago' /srv/gdrive-outbox/website/test-*.txt
cd /opt/gdrive-bridge && docker compose exec uploader touch /state/run-now
```

৩০ সেকেন্ড পরে `sh scripts/status.sh` চালান। ✅ `files=1`। Drive-এ `servers/<server>/uploads/website/`-এ ফাইলটা দেখা যাবে।

## মনে রাখবেন

- ডাকবাক্সে রাখা ফাইল Drive-এ যাওয়ার পরে **server থেকে মুছে যায়**। app যেন পরে সেটা আবার না খোঁজে।
- একই নামের ফাইল আবার পাঠালে Drive-এর আগেরটা বদলে যায়। তাই নামে তারিখ রাখুন।
- Drive-এ এই ফাইলগুলো ৯০ দিন থাকে, তারপর নিজে নিজে মুছে যায়।
- কোনো password বা গোপন ফাইল পাঠাবেন না।
