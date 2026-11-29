# ৮. Drive থেকে ফাইল ফেরত আনা

**কখন:** ভুল করে কোনো ফাইল মুছে গেছে বা নষ্ট হয়েছে, পুরোনো একটা setting দরকার, অথবা পুরো server হারিয়ে গেছে।

Drive-এ সব ফাইল server-এর ঠিকানা ধরে সাজানো থাকে:

| কী | Drive-এ কোথায় |
|----|----------------|
| `path` দিয়ে যোগ করা ফাইল ([03](03-add-paths.md)) | `servers/<server>/files/<server-এর ঠিকানা>` |
| app-এর পাঠানো ফাইল ([05](05-other-app.md)) | `servers/<server>/uploads/<app>/` |

---

## উপায় ১: অল্প কয়েকটা ফাইল (browser দিয়ে, সবচেয়ে সহজ)

1. <https://drive.google.com> খুলুন, সেই Google account দিয়ে।
2. `servers` → server-এর নাম → `files` → folder ধরে ধরে ফাইলটা খুঁজুন।
   (ওপরের search বাক্সে ফাইলের নাম লিখেও খোঁজা যায়।)
3. ফাইলে ডান-ক্লিক → **Download**। পুরো folder-এ ডান-ক্লিক → Download দিলে একটা zip আসবে।
4. ফাইলটা server-এ ফেরত পাঠাতে নিজের কম্পিউটারের terminal থেকে:

   ```sh
   scp -P <ssh-port> nginx.conf <user>@<server-ip>:/tmp/
   ```

   তারপর server-এ ঢুকে আসল জায়গায় রাখুন। ⚠️ আগে পুরোনোটার একটা কপি রাখুন:

   ```sh
   sudo cp /etc/nginx/nginx.conf /etc/nginx/nginx.conf.before-restore     # যদি থাকে
   sudo cp /tmp/nginx.conf /etc/nginx/nginx.conf
   ```

---

## উপায় ২: পুরো folder সরাসরি server-এ (browser ছাড়া)

server-এ। নিচে `server1` আর `etc/nginx` বদলে নিজের server-এর নাম আর folder-এর ঠিকানা দিন
(শুরুর `/` ছাড়া):

```sh
cd /opt/gdrive-bridge
mkdir -p ~/restore
docker compose run --rm --no-deps -v "$HOME/restore:/restore" uploader \
    copy gdrive:servers/server1/files/etc/nginx /restore/etc/nginx
ls -la ~/restore/etc/nginx
```

✅ folder-এর সব ফাইল এখন `~/restore/etc/nginx`-এ। **এখনো আসল জায়গায় কিছু বদলায়নি।**
দেখে নিশ্চিত হয়ে নিজে কপি করুন:

```sh
sudo cp -a /etc/nginx /etc/nginx.before-restore      # আগের অবস্থা রেখে দেওয়া
sudo cp -a ~/restore/etc/nginx/. /etc/nginx/
```

শেষে `~/restore` মুছে দিন: `rm -r ~/restore`

---

## উপায় ৩: database ফেরত আনা

1. উপায় ১ বা ২ দিয়ে database-এর dump ফাইলটা নামান (যেমন `servers/server1/files/var/backups/mydb/`-এর সবচেয়ে নতুনটা)।
2. dump থেকে database ফেরত আনার নিয়ম আপনার database backup container-এর নিয়মের ওপর নির্ভর করে।
   সেটা technical কাউকে দিয়ে করান।
3. ⚠️ **চালু আসল database-এর ওপর সরাসরি কখনো না।** আগে আলাদা একটা test database-এ খুলে দেখুন।

---

## উপায় ৪: পুরো server হারিয়ে গেছে

1. নতুন server নিন।
2. [06 - নতুন server যোগ করা](06-new-server.md)-এর ধাপ ১ আর ২ করুন, কিন্তু **পুরোনো server-এর নামই দিন**
   (যেমন `--host-label server1`)। তাহলে নতুন ব্যাকআপ আগের folder-এই যাবে।
3. **`path` লাইনগুলো যোগ করার আগে** উপায় ২ দিয়ে দরকারি folder-গুলো ফেরত আনুন, তারপর
   [03](03-add-paths.md) দিয়ে তালিকা আবার বানান। ক্রমটা জরুরি: নতুন server-এর একই ঠিকানায় নতুন
   (খালি বা default) ফাইল থাকলে, আগে তালিকা চালু করলে সেগুলো Drive-এর পুরোনো ভালো কপির ওপর লিখে দিতে পারে।
4. app আর database আবার চালু করুন (technical কাউকে দিয়ে), ফেরত আনা setting আর database dump দিয়ে।

---

## অনুশীলন

বিপদের দিনে প্রথমবার করতে গেলে ভুল হয়। বছরে একবার কোনো test server-এ উপায় ২ আর ৪ করে দেখুন,
আর কত সময় লাগল তা লিখে রাখুন।
