# Bootstrap TinyCC із ПК власника

**Чинне рішення власника від 28.12.2026:** bootstrap береться з уже встановленої на ПК власника версії TinyCC. Не завантажувати автоматично старий 0.9.27 і не встановлювати/оновлювати компілятор на ПК.

## Bootstrap і target — різні ідентичності

- Bootstrap — фактичний executable TCC із ПК власника. Його визначають шлях, повний `tcc -v`, архітектура та SHA-256 файла.
- Target — вихідний код TinyCC, який збирається bootstrap. Нинішній target pin: `ec246b34fea6d0ff5851f954194a9cfa392067ce`, banner `0.9.28rc 2026-12-27 mob@ec246b3`.
- Збіг версій не припускається. Кожен компілятор ідентифікується окремо.

## Поточний статус

HEAD на момент переходу: `db751c667585e9d1a62394e611879d3a937d40bc`.

У workflow `.github/workflows/mccarthy-core.yml` поки залишився старий Windows bootstrap 0.9.27 (SHA-256 `34a721949a2583fdff725312da092fa0f5f1f284b702e6f811c6954714faabb2`); Linux бере TCC з пакета hosted runner. Це історичний CI-механізм, який ще належить замінити.

CI #307 на цьому SHA пройшов Linux (19/19 наборів; QEMU Conroe 22/22) і Windows (17/17 наборів, включно з нативним Windows x64 seed). Цей PASS підтверджує target 0.9.28rc та поточні тести, але **не** підтверджує bootstrap із ПК власника.

Запит на отримання read-only ідентичності локального TCC передано opencode: [повідомлення #219](https://github.com/juv4uk/ecosystem/issues/219#issuecomment-8136115304). До відповіді точна версія, шлях і hash PC bootstrap залишаються невідомими; їх не можна вигадувати.

## Знімок локального TCC

Зняти й записати:

- повний шлях до `tcc.exe`;
- повний вивід `tcc -v`;
- архітектуру виконуваного файла;
- SHA-256 цього самого файла;
- дату/час вимірювання та походження файла;
- підтвердження, що ним реально збирається SENS на ПК.

Перевірка read-only. Не встановлювати пакети й не змінювати системне оточення власника.

### Збирач ідентичності

У репозиторії є read-only PowerShell-збирач
`windows/identify-tcc-bootstrap.ps1`. Запуск із кореня репозиторію:

```powershell
powershell.exe -NoProfile -File .\mccarthy-core\windows\identify-tcc-bootstrap.ps1 -TccPath "C:\повний\шлях\до\tcc.exe"
```

Потрібен саме абсолютний шлях до конкретного файла; пошук через `PATH`
навмисно заборонений, щоб не зафіксувати не той екземпляр. Скрипт не
встановлює, не копіює й не змінює TCC: читає PE machine type, виконує
`tcc.exe -v`, обчислює SHA-256 і друкує один JSON-звіт у stdout.
Вивід потрібно зберегти разом із джерелом/походженням binary.

Цей знімок доводить ідентичність файла, але сам по собі **не доводить**,
що ним успішно збирається SENS. Після знімка окремо потрібен нативний
Windows build/test із тим самим абсолютним `TCC` через наявні
`windows/build-tcc.sh` і `tests/windows-tcc/run.sh`; результат треба
пов'язати з тим самим SHA-256 bootstrap файла. Не вважати CI із іншим
компілятором заміною цього свідка.

## Доставка до CI

Windows CI має отримати саме PC tcc.exe, байт-у-байт, та перевірити його SHA-256. Linux CI не може запускати Windows executable: якщо він використовує цей bootstrap, йому потрібен нативний Linux binary тієї самої bootstrap-версії й upstream/build revision, із власним SHA-256. Обидва platform binaries мають походити з одного підтвердженого TCC source/build identity; не підбирати іншу версію лише для зручності runner. Кожна платформа перевіряє власний hash і повний banner до першої компіляції.

Доставка — незмінні перевірені артефакти або контрольовані platform-native runners. Якщо точний PC binary і відповідний Linux binary ще недоступні, це відкрита частина #6865; не позначати перехід завершеним.

## Приймання

- [ ] PC binary ідентифіковано за шляхом, banner, архітектурою та SHA-256.
- [ ] Windows CI використовує саме цей PC tcc.exe із тим самим SHA-256.
- [ ] Якщо Linux CI використовує bootstrap, йому доступний native Linux binary тієї самої версії/source revision з окремим SHA-256.
- [ ] Кожен workflow перевіряє platform-specific hash і повний banner до збірки.
- [ ] Старі Windows 0.9.27 та Linux hosted-package bootstraps усунуті як неявні джерела.
- [ ] Target pin `ec246b34...` залишається окремо перевіреним.
- [ ] Новий exact-SHA Linux і Windows CI проходить усі набори.

Пов'язано: [#6859](https://github.com/juv4uk/sens/issues/6859), [#6865](https://github.com/juv4uk/sens/issues/6865).