# Minimalprofil für nicht vertrauenswürdige Sitzungen · M0

**Status:** Additive API und Regressionstests; CI/Review stehen aus.
**Grenzen:** Contract 12.0, Sprachsemantik, GC-Vertrag und Value-Repräsentation bleiben unverändert.

## Geschlossenes Profil

Für nicht vertrauenswürdige Quellen verwenden Sie `Environment::untrusted()`. Standardmäßig verweigert es:

- das Starten externer Prozesse;
- Datei-Lese- und Schreibzugriffe;
- TCP connect und listen;\n- die monotone Uhr;
- registrierte Host-Capabilities;
- exakte Host-Capabilities.

Eine leere Allowlist verweigert alles. Zugriff wird nur über explizite Allowlist-Builder freigegeben. Eine Zeitquelle kann separat über `with_monotonic_clock()` bereitgestellt werden. `Environment::root()` behält das bisherige Verhalten für vertrauenswürdige Sitzungen. `Environment::untrusted_tcp(allowed_processes)` bleibt ein separater Kompatibilitätsmodus mit exakter Prozess-Allowlist.

Dies ist eine **Sitzungsrichtlinie, keine OS-Sandbox**. Der einbettende Prozess behält die Rechte seines Benutzers; feindlicher Code benötigt zusätzlich OS-Isolation.

## Ressourcenlimits

Der Profil-Konstruktor aktiviert Budgets nicht automatisch. Der Host lädt zuerst die vertrauenswürdigen Core-Bibliotheken und ruft danach `environment.activate_untrusted_runtime_limits()` auf. So werden Client-Budgets nicht durch vertrauenswürdigen Bootstrap verbraucht.

Aktuelle Laufzeitlimits: 100.000 zusätzliche cons-Zellen, 500.000 Evaluator-Dispatches, 4.096 Bit für exakte Zahlen, 256 Transcript-Zeilen und 4 MiB Transcript-Daten. Dies sind Implementierungsgrenzen, keine Garantien für RSS, Laufzeit oder Energie; sie ersetzen keine OS-Quoten.

## Prüfungen

Unit-Tests stellen sicher, dass verweigerte Raw-/Evaluated-Handler vor Aritätsprüfung oder Argumentauswertung nicht aufgerufen werden. Weitere Tests prüfen, dass eine Prozess-Allowlist allein weder Dateisystem- noch Netzwerkzugriff öffnet.
