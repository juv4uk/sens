# BitView → T5M: перший вимірювальний експеримент

<!-- SPDX-License-Identifier: SEE LICENSE IN LICENSE -->

**Статус чисел:** INVALIDATED — TIMER_AND_COUNTER_BUGS  
**Статус механізму:** експериментальний direct encoder готового visible bit-view → T5M.  
**Це не повний SENS Translator** людської .lisp-проєкції.

## 1. Що реально було реалізовано

Файл research/zig-codecs/translator.zig читає вже готовий текстовий bit-view: послідовність exact-width слів 0/1, розділених пробілами/рядками, з коментарями ;. Він без проміжного масиву слів одразу формує T5M фізичні байти.

Він **не**:
- читає українську людську програму .lisp;
- розбирає повну Lisp/D2 структуру;
- розрізняє callable-head, quoted/data чи інші source roles;
- резолвить українські surface names через domain tables;
- перевіряє семантичний допуск domain identity або runtime callability.

Коректна назва поточного експерименту — **BitView → T5M direct encoder**. Це може стати нижнім transport adapter під Translator, але не доводить реалізації повного Translator.

## 2. Історичний експеримент і його межі

PR #6374 додав прототип, вимірювач і сирі результати для 16 extensionless visible bit-view файлів lib/. Старий шлях у цьому тесті:

    visible bit-view → parseWords → ArrayList(t5m.Word) → t5m.encode → bytes

Новий шлях:

    visible bit-view → encodeBitViewToT5m → bytes

Це порівняння двох способів сформувати T5M bytes із **вже сформованих точних бітових слів**. Воно не порівнює український .lisp reader, domain projection або структурну трансляцію програми.

Авторський звіт повідомляв 16/16 байтових збігів і 2/2 unit tests. Ці результати залишаються історичним свідченням PR, але не були повторно запущені в межах цього review. Вони не виправляють помилки таймера нижче.

## 3. Чому первинні числа недійсні

### 3.1. Новий timer включав обидва шляхи

У первинному translator_bench.zig було:

~~~zig
const t0 = Timestamp.now();
run_old_path();
old_ns = Timestamp.now() - t0;

run_new_path();
new_ns = Timestamp.now() - t0;
~~~

Отже:
- old_ns вимірював старий шлях окремо;
- new_ns вимірював **старий + новий** шлях разом.

Тому опубліковані 23,48 ms, 1,56× повільніше та 56% slower не є виміром нового encoder і відкликаються. З них не можна зробити висновок ані про сповільнення, ані про прискорення.

### 3.2. Колонка trits містила allocator bytes

Вимірювач заповнював поле trits значенням correct_counter.bytes. Це сума байтів запитів до allocator API під час перевірочного проходу, а не кількість logical trits.

Правильна кількість logical trits для цього bit-view:
sum(word.width) + (word_count - 1).

### 3.3. Allocation accounting не охоплював resize/remap

Початковий CountingAllocator рахував alloc, але resize і remap лише делегував child allocator. Через це realloc міг не відображатися у лічильнику callback-ів. Старі твердження «2 allocations проти 1» не можна трактувати як повну кількість allocator operations або реально створених блоків.

## 4. Виправлення в коді

У наступній редакції translator_bench.zig:
- старий і новий шляхи мають незалежні часові інтервали;
- порядок чергується AB/BA, щоб не міряти кожен шлях завжди другим;
- scratch allocations кожного повтору йдуть через page_allocator, а не накопичуються в process arena;
- logical trits рахуються окремо від байтів;
- alloc, resize та remap callback-и мають окремі лічильники й запитані розміри;
- функція прототипу має точну назву encodeBitViewToT5m.

Ці виправлення ще не створюють нових performance results. Вони лише роблять наступний вимір коректнішим.

## 5. Поточний статус

| Величина | Статус |
|---|---|
| BitView → T5M prototype | Є, експериментальний |
| Unit tests, reported by original PR | 2/2, не повторено в цьому review |
| Historical file parity, reported by original PR | 16/16, scope обмежений visible bit-view |
| Historical old_ns | Історичне значення старого шляху, не незалежний paired process benchmark |
| Historical new_ns | **INVALID** — містить старий + новий шлях |
| Historical 1.56× slowdown | **WITHDRAWN** |
| Historical trits field | **INVALID** — це allocator requested bytes |
| Historical allocation comparison | Неповний облік resize/remap |
| Corrected benchmark | Очікує повторного запуску на pinned corpus/toolchain |
| Full Ukrainian .lisp → exact words Translator | **NOT IMPLEMENTED / NOT BENCHMARKED** |
| Peak RSS та незалежні process-level confidence intervals | **NOT MEASURED** |

Не посилатися на старі new_ns як на доказ продуктивності. Після наступного прогону зберегти нові raw samples окремо, не переписуючи історичний файл так, ніби він був коректним.

## 6. Відтворення та наступний gate

Після green CI compile/test gate, на зафіксованому commit і тому самому pinned корпусі:

~~~bash
zig test research/zig-codecs/translator.zig
zig build-exe research/zig-codecs/translator_bench.zig -O ReleaseFast -femit-bin=/tmp/tbench
/tmp/tbench <extensionless-visible-bit-view-files...>
~~~

Повторний measurement report має:
1. перевірити byte parity перед таймінгом;
2. звітувати окремо old/new time intervals;
3. зберігати raw data, toolchain, host і exact input set;
4. не плутати in-process repetitions із незалежними process launches;
5. не називати це повним Translator benchmark, доки вхід не буде людською .lisp-проєкцією.

---

## 7. Спроба оптимізації: таблиця класів байтів — не допомогла

Пункт 5 попереднього розділу вимагає не називати це повним benchmark, доки вхід не буде людською `.lisp`-проєкцією. Це слушно: вимірювався **видимий бітовий перегляд**, а не `.lisp`. Тому нижче — не «повний benchmark», а **порівняння двох реалізацій одного шару** на фіксованому вході.

### Гіпотеза

Вузькість Translator — ланцюг із п'яти порівнянь на кожен байт джерела. Замінив на таблицю з 256 записів, обчислену на етапі компіляції (`CLASS[byte]` → `space` / `comment` / `digit` / `invalid`), і `switch` замість `or`-ланцюга.

### Результат: не швидше

| Версія | Старий шлях | Translator | Відношення |
| :--- | ---: | ---: | ---: |
| Ланцюг `if` (злито в #6374) | 15,1–17,0 мс | 22,8–26,3 мс | ≈1,6× |
| Таблиця класів | 15,0–16,5 мс | 24,1–26,7 мс | ≈1,6× |

Три прогони кожної версії, той самий корпус із 16 файлів. Розкид **між прогонами** ±8%, тобто різниця **між версіями менша за шум**.

### Чому

Вузькість не в розгалуженні, а в **структурі**.

Старий шлях має два **щільні** цикли, кожен з яких компілятор оптимізує окремо: другий іде масивом слів, де довжина кожного слова вже відома. Злитий цикл змішує класифікацію джерела з видачею тритів і заважає конвеєру.

### Що зроблено з кодом

**Нічого.** Табличну версію не злив: у репозиторії лишився простий варіант — він не повільніший і його легше читати. Цей розділ фіксує експеримент, щоб його не повторювали.

### Правило

Це вже другий експеримент з тим самим висновком:

| Спроба | Що змінювалося | Час Translator |
| :--- | :--- | ---: |
| №0 (базова) | два проходи: лічба + видача | 23,5 мс |
| №1 | один прохід, буфер за верхньою межею | 23,5 мс |
| №2 | таблиця класів замість ланцюга `if` | 24–27 мс |

Обидві «правильні» за архітектурою — і обидві не швидші.

> **«Менше алокацій» і «один прохід» не є критеріями приймання.** Критерій — виміряний час на повній трансляції, і він не виводиться з архітектури.
