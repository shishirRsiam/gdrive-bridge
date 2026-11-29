# ৭. নতুন server যোগ করা

**কী হবে:** আরেকটা server-এও একই ব্যবস্থা চালু হবে। সেটার ব্যাকআপ যাবে Drive-এর আলাদা folder-এ
(`servers/<নতুন নাম>/`), তাই এক server-এর ফাইল আরেকটার ওপর পড়বে না।

**সময়:** ২০ মিনিট। **লাগবে:** নতুন server-এ SSH, আর চাবির ফাইল (নিচে ধাপ ১)।

খাতায় নতুন server-এর তথ্য আর **নতুন একটা HOST_LABEL** লিখুন (যেমন `server2`)। পুরোনোটার নাম আবার দেবেন না।

---

## ধাপ ১: চাবির ফাইল হাতে রাখা

নতুন server-এ আবার Google-এ login করতে হয় না। একই চাবির ফাইল (`rclone.conf`) সব server-এ চলে।
তিনটা উপায়ের যেকোনো একটা:

1. **নিজের কম্পিউটারে চাবি এখনো আছে** (`gdrive-token` folder-এ, [02](02-token-on-your-computer.md))? তাহলে
   কিছু করতে হবে না, সরাসরি ধাপ ২-এ যান।
2. **নেই, কিন্তু অন্য server-এ চলছে:** নিচের মতো পুরোনো server থেকে নিজের কম্পিউটারে আনুন।
3. **কোথাও নেই:** [02](02-token-on-your-computer.md) আবার করুন, **একই Client ID** দিয়ে। নতুন Client ID দিলে
   পুরোনো server-গুলোর ব্যাকআপ এই চাবি দিয়ে দেখা যাবে না।

⚠️ এই ফাইলটা Drive-এর চাবি। কাজ শেষে নিজের কম্পিউটার থেকে মুছে দিন। কাউকে পাঠাবেন না।

**পুরোনো server থেকে নিজের কম্পিউটারে আনা (উপায় ২).** নিজের কম্পিউটারের terminal-এ (server-এ ঢুকে না)।
চাবি রাখা হবে `gdrive-token` folder-এ, যাতে [03-এর ধাপ ৩](03-server-setup.md#ধাপ-৩-চাবি-পাঠানো)-এর command
হুবহু চলে।

Mac / Linux:

```sh
mkdir -p ~/gdrive-token
ssh -p <ssh-port> <user>@<পুরোনো-server-ip> "sudo cat /opt/gdrive-bridge/rclone/rclone.conf" > ~/gdrive-token/rclone.conf
```

password চাইলে দিন। (পুরোনো server-এ এখনো আগের জায়গায় থাকলে ঠিকানাটা হবে `/opt/rclone/rclone.conf`।)
❌ `sudo: a terminal is required` বা `sudo: a password is required` এলে নিচের **বিকল্প উপায়** দেখুন।

**Windows:** নিচের **বিকল্প উপায়** ব্যবহার করুন। PowerShell-এর `>` ফাইলটা অন্য encoding-এ লেখে, তখন
rclone সেটা পড়তে পারে না।

<details>
<summary><b>বিকল্প উপায় (Windows-এ, বা ওপরেরটা কাজ না করলে)</b></summary>

পুরোনো server-এ ঢুকে:

```sh
sudo cp /opt/gdrive-bridge/rclone/rclone.conf /tmp/rclone.conf
sudo chown "$USER" /tmp/rclone.conf
exit
```

নিজের কম্পিউটারে, Windows (PowerShell):

```powershell
mkdir $HOME\gdrive-token -Force
scp -P <ssh-port> <user>@<পুরোনো-server-ip>:/tmp/rclone.conf $HOME\gdrive-token\rclone.conf
```

Mac / Linux:

```sh
mkdir -p ~/gdrive-token
scp -P <ssh-port> <user>@<পুরোনো-server-ip>:/tmp/rclone.conf ~/gdrive-token/rclone.conf
```

তারপর আবার পুরোনো server-এ ঢুকে `/tmp`-এর কপিটা মুছুন (জরুরি):

```sh
rm /tmp/rclone.conf
```

এবার ধাপ ২-এ যান।
</details>

## ধাপ ২: প্রোগ্রাম বসানো

নতুন server-এ [03 - server-এ বসানো](03-server-setup.md) ধাপ ১ থেকে ৭ পর্যন্ত করুন, ঠিক একইভাবে।
ধাপ ৩-এ চাবি পাঠাবেন। শুধু ধাপ ৪-এ **নতুন HOST_LABEL** দিন:

```sh
sh /opt/gdrive-bridge/install.sh --host-label server2
```

Client ID ([01](01-google-client-id.md)) আর বানাতে হবে না। চাবির ফাইলে সেটা আগে থেকেই আছে।

## ধাপ ৩: কোন ফাইলের ব্যাকআপ হবে, তা যোগ করা

নতুন server-এ [04 - ফাইল আর folder যোগ করা](04-add-paths.md) করুন। প্রতিটা server-এর তালিকা আলাদা।

## ধাপ ৪: খাতায় লিখে রাখা

কোন server-এর HOST_LABEL কী, তা লিখে রাখুন। Drive-এ `servers` folder খুললে প্রতিটা নামের আলাদা folder দেখা যাবে।
