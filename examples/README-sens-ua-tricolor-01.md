# SENS UA Tricolor 0.2

Поточний приклад: `examples/binary/d7-first-program.sens`.

Згенерувати піксельне зображення:
```sh
python scripts/sens_ua_tricolor.py encode examples/binary/d7-first-program.sens /tmp/d7.png
python scripts/sens_ua_tricolor.py decode /tmp/d7.png /tmp/d7-restored.sens
cmp examples/binary/d7-first-program.sens /tmp/d7-restored.sens
```

У самому PNG — тільки чорні, червоні й білі RGB-пікселі. Без написів, контурів, рамок і метаданих. Один промінь кодує payload, сім інших є його растровими поворотами.
