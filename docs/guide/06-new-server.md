# ৬. নতুন server যোগ করা

**কী হবে:** আরেকটা server-এও একই ব্যবস্থা চালু হবে। সেটার ব্যাকআপ যাবে Drive-এর আলাদা folder-এ
(`servers/<নতুন নাম>/`), তাই এক server-এর ফাইল আরেকটার ওপর পড়বে না।

**সময়:** ৩০ মিনিট। **লাগবে:** দুটো server-এই SSH (পুরোনোটা, যেখানে আগে থেকে চলছে, আর নতুনটা)।

খাতায় নতুন server-এর তথ্য আর **নতুন একটা HOST_LABEL** লিখুন (যেমন `server2`)। পুরোনোটার নাম আবার দেবেন না।

---

## ধাপ ১: Google-এর চাবির ফাইল কপি করা

নতুন server-এ আবার Google-এ login করতে হয় না। পুরোনো server-এর চাবির ফাইল (`rclone.conf`) কপি করলেই হয়।
(অথবা নিজের কম্পিউটারে একই Client ID দিয়ে নতুন চাবি বানিয়ে পাঠাতে পারেন: [09](09-token-on-your-computer.md)।
তখন নিচের ক-খ বাদ, সরাসরি গ।)
কাজটা হবে **আপনার নিজের কম্পিউটার** দিয়ে, দুই ধাপে।

⚠️ এই ফাইলটা Drive-এর চাবি। কাজ শেষে নিজের কম্পিউটার থেকে মুছে দিন। কাউকে পাঠাবেন না।

**ক) পুরোনো server থেকে নিজের কম্পিউটারে আনা।** নিজের কম্পিউটারের terminal-এ (server-এ ঢুকে না):

```sh
ssh -p <ssh-port> <user>@<পুরোনো-server-ip> "sudo cat /opt/gdrive-bridge/rclone/rclone.conf" > rclone.conf
```

password চাইলে দিন। (পুরোনো server-এ এখনো আগের জায়গায় থাকলে ঠিকানাটা হবে `/opt/rclone/rclone.conf`।) ❌ `sudo: a terminal is required` বা `sudo: a password is required` এলে নিচের
**বিকল্প উপায়** দেখুন।

**খ) নিজের কম্পিউটার থেকে নতুন server-এ পাঠানো, আর নিজের কপি মোছা:**

```sh
scp -P <নতুন-ssh-port> rclone.conf <user>@<নতুন-server-ip>:/tmp/rclone.conf
```

তারপর নিজের কম্পিউটার থেকে কপিটা মুছুন। Windows PowerShell-এ: `Remove-Item rclone.conf`। Mac বা Linux-এ: `rm rclone.conf`

**গ) নতুন server-এ ঢুকে ফাইলটা জায়গামতো রাখা:**

```sh
sudo install -d -o "$(id -u)" -g "$(id -g)" /opt/gdrive-bridge
sudo install -d -m 700 /opt/gdrive-bridge/rclone
sudo install -m 600 /tmp/rclone.conf /opt/gdrive-bridge/rclone/rclone.conf
rm /tmp/rclone.conf
```

✅ কোনো লেখা আসবে না। সেটাই ঠিক।

<details>
<summary><b>বিকল্প উপায় (ক কাজ না করলে)</b></summary>

পুরোনো server-এ ঢুকে:

```sh
sudo cp /opt/gdrive-bridge/rclone/rclone.conf /tmp/rclone.conf
sudo chown "$USER" /tmp/rclone.conf
exit
```

নিজের কম্পিউটারে:

```sh
scp -P <ssh-port> <user>@<পুরোনো-server-ip>:/tmp/rclone.conf rclone.conf
```

তারপর আবার পুরোনো server-এ ঢুকে `/tmp`-এর কপিটা মুছুন (জরুরি):

```sh
rm /tmp/rclone.conf
```

এবার ওপরের ধাপ খ থেকে চালিয়ে যান।
</details>

## ধাপ ২: প্রোগ্রাম বসানো

নতুন server-এ [01 - প্রথম server-এ বসানো](01-server-setup.md) ধাপ ১ থেকে ৬ পর্যন্ত করুন, ঠিক একইভাবে।
শুধু ধাপ ৩-এ **নতুন HOST_LABEL** দিন:

```sh
sh /opt/gdrive-bridge/install.sh --host-label server2
```

Client ID ([02](02-google-client-id.md)) আর করতে হবে না। চাবির ফাইলে সেটা আগে থেকেই আছে।

## ধাপ ৩: কোন ফাইলের ব্যাকআপ হবে, তা যোগ করা

নতুন server-এ [03 - ফাইল আর folder যোগ করা](03-add-paths.md) করুন। প্রতিটা server-এর তালিকা আলাদা।

## ধাপ ৪: খাতায় লিখে রাখা

কোন server-এর HOST_LABEL কী, তা লিখে রাখুন। Drive-এ `servers` folder খুললে প্রতিটা নামের আলাদা folder দেখা যাবে।
