# Runner-native bootstrap TinyCC для mccarthy-core

## Рішення

Усі кроки збирання виконуються на GitHub-hosted runners. **TCC із ПК власника не потрібен; доступ до локального комп'ютера не є передумовою CI, збірки або наступної роботи над ядром.**

Кожна платформа має власний Stage 0 executable. Він завантажується або встановлюється на відповідному runner, перевіряється та фіксується у manifest. Після цього ним збирається однакова цільова версія TinyCC із закріпленого вихідного коміту.

## Три етапи

1. **Stage 0 — runner bootstrap TCC.**
   - Linux: GitHub-hosted `ubuntu-24.04`, пакет `tcc=0.9.27+git20200814.62c30a4a-1`.
   - Windows: GitHub-hosted Windows x64 runner, upstream archive `tcc-0.9.27-win64-bin.zip`, SHA-256 `34a721949a2583fdff725312da092fa0f5f1f284b702e6f811c6954714faabb2`.
   - Кожна платформа записує повний banner, абсолютний шлях, runner OS/архітектуру та SHA-256 саме свого bootstrap executable.

2. **Stage 1 — цільовий TCC.**
   - Source commit: `ec246b34fea6d0ff5851f954194a9cfa392067ce`.
   - Очікуваний banner: `0.9.28rc 2026-12-27 mob@ec246b3`.
   - Linux bootstrap компілює цей source через `CC=tcc`; Windows bootstrap викликає штатний `build-tcc.bat`.
   - Після збирання runner зберігає banner і SHA-256 цільового executable окремо від Stage 0.

3. **Stage 2 — ядро та насіння.**
   - Цільовий TCC збирає повне ядро на відповідній платформі.
   - Той самий runner збирає та виконує автономний seed.
   - Linux запускає повний `tests/tcc/run.sh`, QEMU ISA/CPU witnesses та перевірку повторюваності ядра.
   - Windows запускає `tests/windows-tcc/run.sh` та нативний Windows x64 seed witness.
   - CI artifacts містять source SHA, bootstrap SHA, target TCC SHA, seed SHA та точні контрольні результати.
   - Додатковий Stage 1 artifact зберігає побайтно перевірений виконуваний образ ядра й manifest із TCC/source SHA-256, розміром, платформою та кількістю успішних регресій.

## Чому Stage 0 відрізняється

Linux і Windows використовують різні platform-native Stage 0 binaries. Їхні SHA-256 не мають збігатися: executable, архітектура та платформне компонування різні. Спільним є source identity цільового TCC, який обидва Stage 0 збирають із `ec246b34fea6d0ff5851f954194a9cfa392067ce`.

Linux пакетна версія Ubuntu Noble: `0.9.27+git20200814.62c30a4a-1` ([Ubuntu package record](https://packages.ubuntu.com/noble/amd64/tcc)). Windows archive version і SHA закріплені в workflow; ті самі байти перевіряються до розпакування. Не підбирати іншу версію залежно від доступності mirror.

## Відтворення на runner

Linux Stage 0:

```bash
sudo apt-get update -q
sudo apt-get install -y -q 'tcc=0.9.27+git20200814.62c30a4a-1'
tcc -v
sha256sum "$(command -v tcc)"
```

Windows Stage 0 перевіряє архів до розпакування:

```text
SHA256: 34a721949a2583fdff725312da092fa0f5f1f284b702e6f811c6954714faabb2
Archive: tcc-0.9.27-win64-bin.zip
```

Подальша збірка Stage 1 і Stage 2 виконується штатними кроками `.github/workflows/mccarthy-core.yml`. Немає передачі executable з ПК власника, прихованого локального середовища або ручного bootstrap-кроку.

## Звітність та acceptance

Кожен runner зберігає manifest з полями:

- `bootstrap_origin`, `bootstrap_package` або `bootstrap_archive`;
- `bootstrap_banner`, `bootstrap_path`, `bootstrap_sha256`;
- `target_tcc_source_commit`, `target_tcc_banner`, `target_tcc_sha256`;
- `runner_os`, `runner_arch`, `source_commit`;
- SHA-256 зібраного seed і джерел, з яких його отримано.

На Windows Git Bash перед обчисленням SHA-256 шлях із `RUNNER_TEMP` переводиться через `cygpath -u` у POSIX-форму. У manifest записується чистий 64-символьний SHA-256 без escape-префікса, а початковий Windows-шлях залишається в полі `bootstrap_path` для походження.

Приймання кроку runner-bootstrap:

- [ ] Linux і Windows Stage 0 повністю запускаються на GitHub-hosted runners.
- [ ] Stage 0 версія/походження/hash записані в artifacts.
- [ ] Обидва Stage 0 збирають target TCC із того самого source commit.
- [ ] Target TCC збирає ядро й seed на своїй платформі.
- [ ] Linux і Windows публікують Stage 1 kernel image + manifest як GitHub Actions artifacts.
- [ ] Linux та Windows TCC suites завершуються SUCCESS на exact commit.
- [ ] Жоден крок не вимагає TCC із ПК власника.

## Межа твердження

Цей runner-bootstrap забезпечує відтворюваний ланцюг Stage 0 → target TCC → ядро/seed на GitHub-hosted runners. Він **не** означає, що evaluator або SENS-компілятор уже збирає ядро самостійно. Самозбірка ядра залишається наступною окремою інженерною метою.
