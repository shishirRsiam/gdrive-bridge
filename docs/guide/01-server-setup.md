# ১. প্রথম server-এ বসানো

**কী হবে:** server-এ "পিয়ন" (gdrive-bridge) বসানো হবে, আর সে চলতে শুরু করবে।
**সময়:** ১৫ মিনিট। **লাগবে:** server-এ SSH ([কীভাবে](00-shuru.md#১-server-এ-ঢোকা)), আর
[তথ্যের খাতা](00-shuru.md#আপনার-তথ্যের-খাতা-আগে-লিখে-রাখুন)।

> এই গাইড ধরে নিচ্ছে, server-এ Google Drive-এর চাবির ফাইল আগে থেকেই আছে। প্রথম server-এ এটা আগেই
> বানানো হয়েছিল: পুরোনো জায়গা `/opt/rclone/rclone.conf`, নতুন জায়গা `/opt/gdrive-bridge/rclone/rclone.conf`।
> পুরোনো জায়গায় থাকলে `install.sh` নিজেই নতুন জায়গায় কপি করে নেয়। নতুন server হলে আগে [06](06-new-server.md) দেখুন।

---

## ধাপ ১: Docker আছে কি না দেখা

```sh
docker --version
docker compose version
```

✅ দেখবেন: `Docker version 2x.x...` আর `Docker Compose version v2...` (বা তার বেশি)।
❌ `command not found` এলে: server-এ Docker বসানো নেই। technical কাউকে বলুন Docker বসিয়ে দিতে।

```sh
docker ps
```

✅ একটা তালিকা (খালিও হতে পারে)।
❌ `permission denied` এলে এটা চালান, তারপর `exit` দিয়ে বের হয়ে আবার ঢুকুন:

```sh
sudo usermod -aG docker "$USER"
```

## ধাপ ২: প্রোগ্রামের ফাইলগুলো নামানো

```sh
sudo install -d -o "$(id -u)" -g "$(id -g)" /opt/gdrive-bridge
docker run --rm -u "$(id -u):$(id -g)" -v /opt/gdrive-bridge:/out ghcr.io/shishirrsiam/gdrive-bridge:v1.4 export
```

✅ শেষে দেখবেন: `exported gdrive-bridge v1.4 deploy files to /out`।

❌ `denied` বা `unauthorized` এলে: প্রোগ্রামটা (image) এখনো private। দুটো উপায়:
- repo-র মালিককে বলুন GitHub-এ package-টা **public** করে দিতে, অথবা
- নিজে login করুন: GitHub → Settings → Developer settings → Personal access tokens → **Tokens (classic)** →
  **Generate new token** → শুধু `read:packages`-এ টিক → Generate → token-টা copy করুন। তারপর server-এ:

  ```sh
  docker login ghcr.io
  ```

  `Username`-এ GitHub-এর নাম, `Password`-এ token paste করুন (স্ক্রিনে দেখা যাবে না), Enter।
  `Login Succeeded` দেখালে ধাপ ২ আবার চালান।

## ধাপ ৩: বসানো (install)

`server1`-এর জায়গায় আপনার খাতার **HOST_LABEL** দিন:

```sh
sh /opt/gdrive-bridge/install.sh --host-label server1
```

এটা নিজে নিজেই সব folder বানায় আর সব কিছু ঠিক আছে কি না দেখে। password চাইলে server-এর password দিন।

✅ প্রতিটা লাইনের শুরুতে সবুজ `ok`, আর শেষে `==> done. Start with: ...`।
- হলুদ `warn` এলে পড়ে দেখুন। `/dev/fuse not found` এলে সমস্যা নেই।
- লাল `error` এলে থামুন। লেখাটা পড়ুন, বেশিরভাগ সময় সেখানেই বলা থাকে কী করতে হবে।
  না বুঝলে [07 - সমস্যা হলে](07-problems.md) দেখুন।

## ধাপ ৪: setting একবার দেখে নেওয়া

```sh
cd /opt/gdrive-bridge
nano .env
```

সবার ওপরে দেখুন:

```
HOST_LABEL=server1                                       ← আপনার দেওয়া নাম
GDRIVE_BRIDGE_IMAGE=ghcr.io/shishirrsiam/gdrive-bridge:v1.4
```

এখন আর কিছু বদলাতে হবে না। `Ctrl+X` দিয়ে বের হয়ে যান (কিছু বদলালে `Ctrl+O`, Enter দিয়ে save করে তারপর)।

## ধাপ ৫: চালু করা

```sh
cd /opt/gdrive-bridge
docker compose up -d
```

✅ দেখবেন: `Container gdrive-bridge-uploader-1  Started`।

এক মিনিট অপেক্ষা করুন, তারপর:

```sh
docker compose ps
```

✅ `STATUS`-এ `Up ... (healthy)`। প্রথম এক মিনিট `(health: starting)` দেখাতে পারে, সেটাও ঠিক।

## ধাপ ৬: পরীক্ষা: একটা ফাইল পাঠিয়ে দেখা

```sh
echo "hello" > /srv/gdrive-outbox/misc/hello.txt
touch -d '5 minutes ago' /srv/gdrive-outbox/misc/hello.txt
docker compose exec uploader touch /state/run-now
```

(দ্বিতীয় লাইনটা ফাইলকে "৫ মিনিট পুরোনো" বানায়। পিয়ন একেবারে নতুন ফাইল ধরে না, কারণ সেটা হয়তো এখনো লেখা হচ্ছে।
তৃতীয় লাইন বলে "এখনই একবার যাও"।)

২০ সেকেন্ড অপেক্ষা করে:

```sh
sh scripts/status.sh
```

✅ ওপরে `status:   ok`, আর `[OK] move /outbox -> ...  files=1`।

এখন Google Drive খুলুন (browser-এ, <https://drive.google.com>)। দেখবেন
`servers` → `server1` → `uploads` → `misc` → `hello.txt`। 🎉

> Drive-এর browser-এ folder দেখা যায়। তবে gdrive-bridge শুধু নিজের বানানো ফাইলই দেখে,
> হাতে upload করা ফাইল দেখে না। এটা ইচ্ছে করেই এমন, নিরাপত্তার জন্য।

## এরপর

→ [02 - Google-এর নিজস্ব চাবি বানানো](02-google-client-id.md) (আসল ব্যাকআপের আগে, একবারই)
