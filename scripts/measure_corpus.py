"""Виміряти, скільком файлам наявного корпусу може скористатися Контракт 13.

Навіщо: власник сказав «всі старі тести на смітник історії». Перш ніж
архівувати, треба знати, чи можна їх ХОЧ ЯК перевикористати.
"""
import pathlib

def is_text(path):
    try:
        data = path.read_bytes()[:400]
    except Exception:
        return None
    if not data:
        return None
    return all(32 <= b < 127 or b in (10, 13, 9) for b in data)

text = []
binary = []
for p in sorted(pathlib.Path("tests").rglob("*.sens")):
    verdict = is_text(p)
    if verdict is None:
        continue
    (text if verdict else binary).append(str(p))

print(f"усього .sens у tests/: {len(text) + len(binary)}")
print(f"  текстові (джерело):  {len(text)}")
print(f"  двійкові (артефакт): {len(binary)}")
if text:
    print("\nтекстові:")
    for t in text:
        print("  ", t)
