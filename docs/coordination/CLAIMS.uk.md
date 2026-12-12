# Заявки на доріжки (CLAIMS)

Канал координації замість #5029 (закритий для коментарів).

Формат рядка: `доріжка | login | файли | base SHA | статус`

Перед заявкою виконати `gh pr list --state open` і перевірити перетин.
Якщо доріжка вже в чиємусь PR — брати іншу, а не створювати п'ятий дублікат.

| доріжка | login | файли | base SHA | статус |
|---|---|---|---|---|
| B · схема рядка v2 | sdvova | docs/contract-13/ROW-SCHEMA-V2.uk.md | 94c81df895 | відмова — PR #6730 закрито як дублікат #6727–#6729 |
| A · закон meta-eval-mutual-d4 | sdvova | tests/semantic/meta-eval-mutual-d4-law.lisp, tests/semantic/meta-eval-mutual-d4-mutant.lisp | 94c81df895 | у роботі |
