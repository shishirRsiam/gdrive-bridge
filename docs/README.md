# gdrive-bridge documentation

দুই ধরনের ডকুমেন্ট আছে:

- **[guide/](guide/00-shuru.md)**: সহজ ভাষায়, ধাপে ধাপে। programmer না হলেও পড়ে কাজ করা যায়।
  **নতুন হলে এখান থেকে শুরু করুন।**
- **রেফারেন্স (01-07)**: প্রতিটা setting আর ভেতরের কাজের বিস্তারিত, technical মানুষের জন্য।

## কোনটার পর কোনটা করবেন

| ধাপ | কাজ | গাইড |
|-----|-----|------|
| **০** | আগে পড়ুন: এটা কী, শব্দের মানে, command কীভাবে চালাবেন, তথ্যের খাতা | [guide/00-shuru](guide/00-shuru.md) |
| **১** | server-এ বসানো আর চালু করা (setup-এর সময় server-এর নাম দিতে হয়) | [guide/01-server-setup](guide/01-server-setup.md) |
| **২** | Google-এর নিজস্ব চাবি (Client ID), আসল ব্যাকআপের আগে একবার | [guide/02-google-client-id](guide/02-google-client-id.md) |
| **৩** | কোন ফাইল আর folder-এর ব্যাকআপ হবে, তার তালিকা (`path` লাইন) | [guide/03-add-paths](guide/03-add-paths.md) |
| **৪** | ব্যাকআপ ঠিক আছে কি না দেখা: সাপ্তাহিক আর মাসিক | [guide/04-check-backup](guide/04-check-backup.md) |
| **৫** | (দরকার হলে) অন্য app থেকে ফাইল পাঠানো (outbox) | [guide/05-other-app](guide/05-other-app.md) |
| **৬** | (দরকার হলে) নতুন server যোগ করা | [guide/06-new-server](guide/06-new-server.md) |
| **৭** | সমস্যা হলে কী করবেন | [guide/07-problems](guide/07-problems.md) |
| **৮** | Drive থেকে ফাইল ফেরত আনা | [guide/08-restore](guide/08-restore.md) |
| **৯** | (সহজ উপায়) নিজের কম্পিউটারে Google login করে চাবি বানানো, তারপর server-এ কপি। ২-এর চ আর চাবি বাতিল হলে এর বদলে | [guide/09-token-on-your-computer](guide/09-token-on-your-computer.md) |

## রেফারেন্স

| # | ডকুমেন্ট | কার জন্য | কী আছে |
|---|----------|----------|--------|
| ১ | [01-configuration.md](01-configuration.md) | server চালান যিনি | `.env`-এর প্রতিটা variable, `jobs.conf`-এর নিয়ম (`path`, `move`, `copy`), compose service, volume, image command |
| ২ | [02-other-projects.md](02-other-projects.md) | অন্য compose project-এর developer | outbox-এ কীভাবে লিখবেন, permission, mount, উদাহরণ, সাধারণ ভুল |
| ৩ | [03-operations.md](03-operations.md) | server চালান যিনি | রোজকার command, নিয়মিত check, upgrade, সমস্যা, `rclone.conf` আর নিরাপত্তা, server সরানো |
| ৪ | [04-integration.md](04-integration.md) | ERP developer | webhook আর `last_run.json`-এর JSON format |
| ৫ | [05-disaster-recovery.md](05-disaster-recovery.md) | server চালান যিনি | Drive থেকে ফাইল, folder, পুরো server ফেরত আনা (command সহ) |
| ৬ | [06-internals.md](06-internals.md) | code পড়বেন যিনি | প্রতিটা run-এ কী হয়, lock, retention, `path` job, state, healthcheck, release |
| ৭ | [07-development.md](07-development.md) | code বদলাবেন যিনি | repo-র গঠন, নিয়ম, test, release |

নাম মনে রাখার সুবিধা: repo `shishirRsiam/gdrive-bridge`, image
`ghcr.io/shishirrsiam/gdrive-bridge:<version>`, server-এ সব কিছু থাকে `/opt/gdrive-bridge`-এ
(Google-এর চাবি `/opt/gdrive-bridge/rclone/rclone.conf`-এ)।
