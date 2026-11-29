# gdrive-bridge documentation

মূল [README](../README.md)-তে আছে সংক্ষিপ্ত পরিচয় আর প্রথমবার setup করার ধাপ।
এই folder-এ প্রতিটা বিষয়ের বিস্তারিত।

| ডকুমেন্ট | কার জন্য | কী আছে |
|----------|----------|--------|
| [other-projects.md](other-projects.md) | অন্য compose project যিনি চালান | নিজের project থেকে Drive-এ ফাইল পাঠাতে compose-এ কী যোগ করবেন: outbox, Postgres dump, Odoo filestore, mount, পুরো উদাহরণ, সাধারণ ভুল |
| [operations.md](operations.md) | server চালান যিনি | রোজকার কাজ, নিয়মিত check, নতুন project / job যোগ, server সরানো, সমস্যা হলে কী করবেন |
| [configuration.md](configuration.md) | server চালান যিনি | `.env`-এর প্রতিটা variable, `jobs.conf`-এর নিয়ম, compose service, volume আর path |
| [disaster-recovery.md](disaster-recovery.md) | server চালান যিনি | server হারালে Drive থেকে Odoo DB আর filestore পুরোটা ফিরিয়ে আনা |
| [integration.md](integration.md) | ERP (Odoo / Gemten ERP / GIED) developer | webhook আর `last_run.json`-এর JSON format, field-এর মানে, endpoint কেমন হওয়া উচিত |
| [internals.md](internals.md) | code পড়বেন / বদলাবেন যিনি | uploader-এর প্রতিটা run-এ কী হয়, lock, retention, state ফাইল, healthcheck, image আর release-এর প্রবাহ |
| [development.md](development.md) | code বদলাবেন যিনি | repo-র গঠন, নিয়ম, test কীভাবে কাজ করে, release |

নাম মনে রাখার সুবিধা: repo `shishirRsiam/gdrive-bridge`, image
`ghcr.io/shishirrsiam/gdrive-bridge:<version>`, server-এ folder `/opt/gdrive-bridge`।
তিন জায়গাতেই নাম একই।
