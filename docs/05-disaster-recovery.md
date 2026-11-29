# Disaster recovery: Drive থেকে ফেরত আনা

> সহজ ভাষার সংস্করণ: [guide/08](guide/08-restore.md)। এই পাতাটা command সহ technical সংস্করণ।

## Drive-এ কী কোথায় থাকে

| উৎস | Drive-এ | কতদিন |
|-----|---------|-------|
| `path` লাইন | `servers/<label>/files/<host-path>` | সবসময় (gdrive-bridge কখনো মোছে না) |
| outbox (`move`) | `servers/<label>/uploads/<project>/` | `jobs.conf`-এর retention অনুযায়ী (default 90 দিন) |
| নিজের `copy` job | `jobs.conf`-এ যেখানে দিয়েছেন | retention অনুযায়ী |

`path`-এর কপি সবসময় **শেষ scan-এর অবস্থা** দেখায়। scan-এর পরে বদলানো ফাইল পরের scan-এর আগে
Drive-এ থাকে না।

## ১. একটা ফাইল বা folder ফেরত আনা

সবসময় আগে একটা আলাদা folder-এ নামান, দেখে নিন, তারপর আসল জায়গায় রাখুন।

```sh
cd /opt/gdrive-bridge
L=$(grep '^HOST_LABEL=' .env | cut -d= -f2)
mkdir -p ~/restore

# তালিকা দেখা
sh scripts/drive-ls.sh servers/$L/files/etc 2

# একটা folder
docker compose run --rm --no-deps -v "$HOME/restore:/restore" uploader \
    copy gdrive:servers/$L/files/etc/nginx /restore/etc/nginx

# একটা ফাইল
docker compose run --rm --no-deps -v "$HOME/restore:/restore" uploader \
    copyto gdrive:servers/$L/files/etc/hosts /restore/etc/hosts

ls -laR ~/restore | head
```

container root হিসেবে চলে, তাই নামানো ফাইলের owner `root`। আসল জায়গায় রাখার সময় owner আর
permission আগের মতো করুন:

```sh
sudo cp -a /etc/nginx /etc/nginx.before-restore            # আগের অবস্থা রেখে দেওয়া
sudo cp -r ~/restore/etc/nginx/. /etc/nginx/
sudo chown -R root:root /etc/nginx                          # যার যা ছিল
rm -r ~/restore
```

Drive শুধু ফাইলের বিষয়বস্তু আর modification time রাখে। Unix owner, permission, symlink রাখে না
(symlink upload-ই হয় না)। script-এর execute permission (`chmod +x`) ফেরত আনার পর আবার দিতে হয়।

### অন্য server-এর ফাইল

`L`-এর জায়গায় সেই server-এর label দিন। সব server-এর ফাইল একই Drive-এ, `servers/<label>/`-এর নিচে থাকে।

### browser দিয়ে

<https://drive.google.com> → `servers/<label>/...` → Download। অল্প কয়েকটা ফাইলের জন্য এটাই সহজ।

## ২. database

gdrive-bridge database নিজে কপি করে না। `/var/lib/docker` নিষিদ্ধ, কারণ চলার সময় নেওয়া কপি ব্যবহার করা যায় না।
database backup container dump বানায়, gdrive-bridge সেই dump-এর folder `path` দিয়ে কপি করে।

ফেরত আনা:
1. ওপরের ১ দিয়ে dump ফাইল নামান।
2. database-এর নিজের restore tool দিয়ে (যেমন `psql`, `pg_restore`, `mysql`) **আগে একটা আলাদা test
   database-এ** খুলে দেখুন। তারপর পরিকল্পনা করে production-এ।
3. ঠিক command নির্ভর করে database আর backup container-এর ওপর। সেটা ওই container-এর ডকুমেন্টে দেখুন।

## ৩. পুরো server আবার বানানো

1. নতুন server-এ Docker।
2. `rclone.conf` কপি ([guide/06 ধাপ ১](guide/06-new-server.md#ধাপ-১-google-এর-চাবির-ফাইল-কপি-করা))।
   **একই Client ID**-র ফাইল লাগবে, নইলে `drive.file` scope-এর কারণে পুরোনো ফাইল দেখা যাবে না।
3. install, **পুরোনো label দিয়ে**, কিন্তু এখনই চালু না:

   ```sh
   sudo install -d -o "$(id -u)" -g "$(id -g)" /opt/gdrive-bridge
   docker run --rm -u "$(id -u):$(id -g)" -v /opt/gdrive-bridge:/out ghcr.io/shishirrsiam/gdrive-bridge:<version> export
   sh /opt/gdrive-bridge/install.sh --host-label <old-label>
   ```

4. **`jobs.conf`-এ `path` লাইন দেওয়ার আগে** ১-এর মতো দরকারি folder-গুলো ফেরত আনুন। আগে `path`
   চালু করলে নতুন server-এর default বা খালি ফাইল Drive-এর পুরোনো কপির ওপর লিখে দিতে পারে।
   `copy` remote-এর ফাইল মোছে না, কিন্তু একই নামের ফাইল বদলে দেয়।
5. app আর database চালু করুন, database dump থেকে restore করুন (২)।
6. তারপর `jobs.conf`-এ `path` লাইনগুলো দিন, আর `docker compose up -d`।

## ৪. অনুশীলন

বছরে অন্তত একবার একটা test server-এ ৩ পুরোটা করুন, আর সময় লিখে রাখুন। মাসে একবার ১ দিয়ে একটা
ফাইল নামিয়ে মিলিয়ে দেখুন ([guide/04](guide/04-check-backup.md#খ-প্রতি-মাসে-একটা-ফাইল-ফেরত-এনে-দেখা))।
