# Minimalprofil für nicht vertrauenswürdige Sitzungen · M0

**Status:** Additive Implementierung auf einem Review-Branch.
**Umfang:** Keine Änderung an Contract 12.0, Sprachsemantik, GC-Vertrag oder Production-Value-Layout.

## Geschlossenes Profil

Verwenden Sie `Environment::untrusted()` für nicht vertrauenswürdige Quellen. Standardmäßig verweigert es Prozessstart, Datei-Lese-/Schreibzugriffe, TCP connect/listen, registrierte Host-Capabilities und exakte Host-Capabilities.

Berechtigungen werden nur über explizite Allowlist-Builder erteilt. Eine leere Allowlist verweigert alles. `Environment::root()` behält sein bisheriges vertrauenswürdiges Verhalten.

`Environment::untrusted_tcp(allowed_processes)` bleibt als Kompatibilitätsprofil erhalten: Es erlaubt nur die exakt übergebenen Prozessnamen und gewährt keine Datei- oder TCP-Rechte und übernimmt keine monotone Uhr.

Dies ist eine Sitzungsrichtlinie, keine OS-Sandbox: Der einbettende Prozess behält die Rechte seines Benutzers. Feindlicher Code benötigt zusätzlich OS-Isolation und systemweite CPU/RAM-Grenzen.

## Ressourcenbudgets

Der Konstruktor `untrusted()` aktiviert Budgets bewusst nicht automatisch. Nach dem Laden der vertrauenswürdigen Core-Bibliotheken ruft der Host separat auf:

    environment.activate_untrusted_runtime_limits();

Aktuelle Implementierungskonstanten: +100.000 cons-Zellen, 500.000 Evaluator-Dispatches, 4.096 Bit für exakte Zahlen, 256 Transcript-Zeilen und 4 MiB Transcript-Daten. Dies sind keine gemessenen RSS-, Laufzeit- oder Energiegrenzen und kein Ersatz für OS-seitige Quoten.

## Prüfung

Unit-Tests stellen sicher, dass verweigerte Raw-/Evaluated-Handler nicht vor der Arity-Prüfung oder Argumentauswertung aufgerufen werden. Integrationstests prüfen Host-Deny-by-default, explizite Prozess-Allowlisten, das kompatible Profil `untrusted_tcp` und das unveränderte Verhalten von `root()`.
