; Перший практичний крок до заліза: SENS читає факти про хост.
;
; Capability `system-info-raw` зареєстрована sens-host::install().
; Вона повертає рядок виду:
;   platform=windows logical_cpus=4 page_size=4096 total_mb=16384 available_mb=8192
;
; Жодного правила мови тут немає: це механічне читання ОС.
; На Linux той самий виклик дає platform=linux.

(system-info-raw)
