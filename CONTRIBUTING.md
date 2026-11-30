# راهنمای همکاری روی Mobopolis

نسخه‌ی موتور: **Godot 4.7.2** (همه باید دقیقاً همین نسخه را داشته باشند)

## تقسیم کار و پوشه‌ها

هر نفر فقط پوشه‌های خودش را عوض می‌کند. اگر لازم شد به پوشه‌ی دیگری دست بزنی، اول هماهنگ کن.

| پوشه | صاحب | چه چیزی |
|---|---|---|
| `assets/character_*.glb`، `assets/pistol.glb`، `assets/cars/` | علیرضا | کاراکترها، ماشین‌ها، سلاح‌ها |
| `scripts/player.gd`، `car.gd`، `npc.gd`، `traffic.gd`، `wardrobe.gd`، `body_fix.gd` | علیرضا | منطق کاراکتر و ماشین |
| `source/` | علیرضا | فایل‌های بلندر کاراکتر و ماشین |
| `regional_atlas/`، `miniature_lens.gd`، `tilt_shift_kernels.gd` | دوست (محیط) | محیط Crescent Sound از پروژه‌ی blackprint_godot: زمین، آب، آب‌وهوا، تایل‌های شهر |
| `world/` | دوست (محیط) | ساختمان‌ها، پراپ‌ها، صحنه‌های محیطی جدید |
| `scenes/city.tscn`، `scripts/city.gd` | **مشترک** | فقط با هماهنگی؛ قبلش قفل LFS بگیرید |
| `project.godot` | **مشترک** | فقط با هماهنگی |

## قانون‌ها

1. هیچ‌وقت مستقیم روی `main` کار نکن؛ برای هر کار یک شاخه بساز:
   - علیرضا: `char/...` یا `car/...`
   - دوست: `env/...`
2. کارِ تمام‌شده را با **Pull Request** به `main` ببر؛ نفر دیگر نگاه کند و Merge کند.
3. قبل از شروع کار هر روز: `git checkout main && git pull` بعد شاخه‌ی خودت را به‌روز کن.
4. صحنه‌ی مشترک (`.tscn`) را قبل از ویرایش قفل کن: `git lfs lock scenes/city.tscn` و بعد از Push: `git lfs unlock scenes/city.tscn`.
5. محیطِ جدید را به‌صورت **صحنه‌ی جدا** در `world/` بساز (مثلاً `world/downtown.tscn`) و فقط یک‌بار به `city.tscn` اضافه‌اش کن؛ این‌طوری تقریباً هیچ‌وقت کانفلیکت پیش نمی‌آید.
6. پوشه‌ی `.godot/` هرگز کامیت نمی‌شود (در `.gitignore` هست).
7. فایل‌های بزرگ (glb، blend، png، res، ...) خودکار با Git LFS می‌روند؛ قبل از اولین کلون `git lfs install` را بزن.

## راه‌اندازی برای اولین بار (یک‌بار)

```bash
# ۱. نصب ابزارها (مک)
brew install git git-lfs
git lfs install

# ۲. گرفتن پروژه (اول دعوت‌نامه‌ی dopincore را در ایمیل یا گیت‌هاب قبول کن)
git clone https://github.com/dopincore/Mobopolis_game.git
cd Mobopolis_game
git lfs pull
```

بعد پروژه را با **Godot 4.7.2** باز کن (`project.godot`). بار اول ایمپورت چند دقیقه طول می‌کشد.

## کار روزانه‌ی محیط (برای دوست)

```bash
git checkout main
git pull
git checkout -b env/esm-kar          # مثلاً env/downtown-buildings

# ... در گودو کار کن: فایل‌ها را در regional_atlas/ یا world/ بگذار ...

git add regional_atlas world
git commit -m "env: ساختمان‌های مرکز شهر"
git push -u origin env/esm-kar
```

بعد در گیت‌هاب روی **Compare & pull request** بزن. علیرضا نگاه می‌کند و Merge می‌کند.

### اگر تغییرات محیط را هنوز در پروژه‌ی blackprint_godot می‌سازی

فایل‌های تغییرکرده را در همان مسیر داخل این ریپو کپی کن، مثلاً:

```bash
cp -R ~/Desktop/blackprint_godot/regional_atlas/. regional_atlas/
```

فقط **یک چیز را دست نزن**: در `regional_atlas/regional_climate.gd` خطی که با
`if "tonemap_agx_contrast" in environment` شروع می‌شود باید همان‌طور بماند (برای Godot 4.6 به بعد لازم است).

## اگر کانفلیکت پیش آمد

```bash
git checkout main && git pull
git checkout env/esm-kar
git merge main
# فایل‌های کانفلیکت را در ادیتور درست کن، بعد:
git add . && git commit && git push
```
