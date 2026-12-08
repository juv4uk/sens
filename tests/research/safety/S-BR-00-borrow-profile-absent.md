# S-BR-00 — Borrow / unique profile absent

**Статус:** NOT_VERIFIED / NOT_APPLICABLE

P3 (unique XOR shared borrow subset) не є чинним language profile.
Повний Rust-style borrow checker **не** планується на весь cons-heap.

Виконувані негативні тести «two mutable aliases» з’являться лише після
окремого research profile `sens-borrow-research` без зміни Contract 12.0.
