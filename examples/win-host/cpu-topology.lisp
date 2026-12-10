; Фізичні ядра, пакунки й кеші процесора — з SENS.
;
; Capability «топологія-процесора-сира» читає GetLogicalProcessorInformation
; (Windows) або /proc/cpuinfo (Linux). Арність нульова.
;
; Очікуваний вивід (числа залежать від машини):
;   cores=4 packages=1 l2_kb=1024 l3_kb=6144

(топологія-процесора-сира)
