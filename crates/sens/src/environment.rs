use crate::arena::{Arena, ArenaHandles, CellRef, Edge};
use crate::clock::{default_monotonic_clock, MonotonicClock};
use crate::{DomainIdentity, ErrorKind, LanguageError, PairNode, Span, Value};
use std::{
    cell::RefCell,
    collections::{hash_map::Entry, HashMap},
    path::PathBuf,
    rc::Rc,
};

/// Session-wide print transcript plus a consumer cursor, so hot hosts
/// (REPL, LSP, swarm TCP) can take only the lines appended since their
/// last read instead of re-cloning the whole history per evaluation.
///
/// The transcript is no longer a separate `Rc` inside every `Environment`:
/// it now lives in the shared session state (`SessionState`), so each
/// environment carries only its lexical frame and that one session handle.
/// `cap` is an opt-in ceiling on retained lines for long sessions; `None`
/// keeps the historical unbounded behaviour bit-for-bit.
#[derive(Debug, Default)]
pub struct Transcript {
    lines: Vec<String>,
    taken: usize,
    cap: Option<usize>,
    /// Межа на ЗАГАЛЬНУ кількість байтів утримуваного тексту.
    ///
    /// `cap` рахує **рядки**, а не байти: одна строка на 100 МБ проходила
    /// повз нього, не зворушивши лічильник. Для недовіреного сеансу це
    /// означало необмежене зростання памʼяті через `print` одного довгого рядка.
    byte_cap: Option<usize>,
    /// Скільки байтів зараз утримується в `lines`.
    bytes: usize,
}

impl Transcript {
    fn push(&mut self, line: String) {
        if let Some(cap) = self.cap {
            if cap == 0 {
                return;
            }
        }
        // Рядкова межа — перед побудуванням, як і байтова.
        while self.cap.is_some_and(|cap| self.lines.len() >= cap) {
            // Rotation: the oldest line is evicted and the consumer
            // cursor shifts with it, so `output_take_new` still returns
            // exactly the lines the consumer has not seen yet.
            self.evict_oldest();
        }
        let incoming = line.len();
        if let Some(byte_cap) = self.byte_cap {
            // Один рядок, довший за весь бюджет, не приймається взагалі:
            // інакше він витіснить усі попередні й усе одно перевищить межу.
            if incoming > byte_cap {
                return;
            }
            while self.bytes.saturating_add(incoming) > byte_cap && !self.lines.is_empty() {
                self.evict_oldest();
            }
        }
        self.bytes = self.bytes.saturating_add(incoming);
        self.lines.push(line);
    }

    /// Прибрати найстаріший рядок, узгодивши курсор споживача й лічильник байтів.
    fn evict_oldest(&mut self) {
        if self.lines.is_empty() {
            return;
        }
        let removed = self.lines.remove(0);
        self.bytes = self.bytes.saturating_sub(removed.len());
        self.taken = self.taken.saturating_sub(1);
    }

    fn snapshot(&self) -> Vec<String> {
        self.lines.clone()
    }

    fn take_new(&mut self) -> Vec<String> {
        // `taken.min(len)` — не зайва обережність: індексний зріз `[taken..]`
        // **панікує**, якщо `taken` випередить `lines`. Інваріант зараз
        // тримається (витіснення зменшує обидва), але паніка тут означала б
        // убитий процес замість порожнього результату — ціна `min` нульова.
        let start = self.taken.min(self.lines.len());
        let new = self.lines[start..].to_vec();
        self.taken = self.lines.len();
        new
    }
}

/// Dropping a deeply nested `Environment` chain (thousands of `let`/currying
/// levels) would otherwise recurse through `Rc<RefCell<Frame>>`'s default
/// `Drop` one stack frame per level and could overflow the stack. `Environment`
/// has its own `Drop` below (mirroring `Value::Pair`'s iterative Drop in
/// `value.rs`) that walks the parent chain with an explicit worklist instead,
/// so this is fixed, not just documented as a live risk.
///
/// Layout is `(frame, _, session_state)`. The middle slot used to hold a
/// per-environment `Rc<RefCell<Transcript>>`; the transcript now belongs to the
/// shared `SessionState`, so the slot is a zero-sized placeholder that keeps the
/// historical field order without adding any per-environment weight.
/// Resource budget refusal when constructing more cons cells than the session allows.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum ConsAllocationError {
    LimitReached,
}

#[derive(Clone, Debug)]
pub struct Environment(Rc<RefCell<Frame>>, (), Rc<RefCell<SessionState>>);

#[derive(Debug)]
struct Frame {
    /// Кадр виклику замикання: параметри лежать у масиві `slots` за номером,
    /// імена — у `slot_names` (той самий порядок), тож пошук за іменем теж
    /// їх бачить. `None` — звичайний кадр без слотів (корінь, `child`).
    slot_names: Option<Rc<[Rc<str>]>>,
    slots: Box<[Value]>,
    /// Тіло цього виклику не може додати нове ім'я в кадр (без `def`, `eval`,
    /// макросів і можливостей хоста) — розв'язувач може дивитися крізь нього.
    pure: bool,
    values: HashMap<Rc<str>, Value>,
    parent: Option<Environment>,
}

impl Frame {
    fn empty(parent: Option<Environment>) -> Self {
        Frame {
            slot_names: None,
            slots: Box::new([]),
            pure: false,
            values: HashMap::new(),
            parent,
        }
    }

    fn slot_index(&self, name: &str) -> Option<usize> {
        self.slot_names
            .as_ref()?
            .iter()
            .position(|slot| **slot == *name)
    }
}

/// Opt-in resource/capability limits for one session, shared across every
/// lexical child. `None` remains the trusted native profile: unrestricted for
/// that dimension once the host capability layer is installed. Embeddings can
/// opt into narrower policies without changing language semantics.
/// Mechanically selected language Core profile.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum CoreProfile {
    Core1,
    Core2,
    Core3,
    Core4,
}

/// Підлога порогу високої позначки для `arena_handles`. Карта обслуговується
/// (прибираються мертві записи), щойно її довжина сягає поточного порогу;
/// після прибирання поріг вертається до цієї підлоги, доки живий набір її не
/// переросте.
const ARENA_HANDLES_HWM_FLOOR: usize = 2048;

/// Типова межа нехвостової рекурсії оцінювача: помітно нижча за глибину, на якій
/// 8-МіБ стек Rust переповнюється. Читач обмежує структуру 768.
const DEFAULT_MAX_EVAL_DEPTH: usize = 1024;

/// Процесна типова межа, яку може підняти виконуваний файл, що сам запустив
/// оцінювач на потоці з великим стеком. `0` — не задано, діє `DEFAULT_MAX_EVAL_DEPTH`.
static PROCESS_MAX_EVAL_DEPTH: std::sync::atomic::AtomicUsize =
    std::sync::atomic::AtomicUsize::new(0);

/// Задає типову межу глибини нехвостової рекурсії для всіх сесій процесу, яким
/// не задано `with_max_eval_depth`. **Викликати лише після того, як оцінювач
/// працюватиме на потоці зі стеком, достатнім для цієї глибини** (у debug-збірці
/// один рівень коштує до ~5 КіБ стека, у release менше).
pub fn set_process_max_eval_depth(depth: usize) {
    PROCESS_MAX_EVAL_DEPTH.store(depth, std::sync::atomic::Ordering::Relaxed);
}

fn process_max_eval_depth() -> usize {
    match PROCESS_MAX_EVAL_DEPTH.load(std::sync::atomic::Ordering::Relaxed) {
        0 => DEFAULT_MAX_EVAL_DEPTH,
        depth => depth,
    }
}

/// Shared session state: the opt-in resource/capability limits plus the print
/// transcript, allocated once per session and shared by every lexical child.
#[derive(Debug)]
struct SessionState {
    /// Селектори, узяті з програм таблиць при першому виклику.
    table_selectors: std::collections::HashMap<DomainIdentity, Value>,
    selected_core_profile: Option<CoreProfile>,
    cons_limit: Option<usize>,
    cons_count: usize,
    /// Remaining evaluator dispatches; None is the trusted local profile.
    eval_steps_remaining: Option<usize>,
    /// Поточна глибина Rust-рекурсії оцінювача.
    ///
    /// Хвостові виклики йдуть циклом і стек не ростуть, але **нехвостова**
    /// рекурсія (`(+ 1 (f))`) кличе `evaluate` зсередини `evaluate_step` і
    /// накопичує кадри. Без межі це дає abort переповнення стеку — не
    /// `LanguageError`, а вбитий процес, ще до вичерпання бюджету кроків.
    eval_depth: usize,
    /// Межа глибини нехвостової рекурсії; `None` — типова `DEFAULT_MAX_EVAL_DEPTH`.
    max_eval_depth: Option<usize>,
    /// Опт-ін перемикач арени для `cons`. Коли ввімкнено, єдина точка
    /// алокації `cons_values` виділяє комірку в `arena` і читає значення
    /// назад крізь арену. Вимкнено — подання `Value::Pair(Rc<PairNode>)`
    /// незмінне, як і вся решта виконавця.
    arena_enabled: bool,
    /// Арена комірок, що обслуговує шов `cons_values` за увімкненого
    /// перемикача. Порожня, доки перемикач вимкнено.
    arena: Arena,
    /// Відповідність «адреса `Rc<PairNode>` → (слабкий власник, дескриптор
    /// комірки)» для значень, відновлених із арени. Слабкий власник
    /// ([`std::rc::Weak`]) тримає САМУ алокацію `Rc<PairNode>` живучою, тож
    /// її адреса не може бути перевикористана, поки запис існує. Без цього
    /// звільнена адреса `Rc` збігалася б із новою парою, і `cons` зшивав би
    /// ребро на чужу (застарілу) комірку — саме це й ламало bootstrap FASL.
    /// Сам `Value` при цьому не змінюється.
    arena_handles: ArenaHandles,
    /// Високий поріг для періодичного прибирання мертвих записів у
    /// `arena_handles`, щоб карта не росла назавжди.
    arena_handles_hwm: usize,
    numeric_bit_limit: Option<usize>,
    /// Exact program-name policy. `None` = unrestricted, `Some([])` = deny all.
    process_allowlist: Option<Vec<String>>,
    /// None for trusted CLI; Some([]) denies every host mechanism.
    host_capability_allowlist: Option<Vec<String>>,
    /// Filesystem roots are stored as caller-supplied paths. The host layer,
    /// not the language core, owns canonicalization/symlink enforcement.
    fs_read_roots: Option<Vec<PathBuf>>,
    /// Optional maximum file-read size. None preserves the trusted historical profile.
    fs_read_byte_limit: Option<usize>,
    /// Per-operation ceiling for host input materialized as bytes or text.
    /// None preserves the trusted historical profile.
    host_input_byte_limit: Option<usize>,
    fs_write_byte_limit: Option<usize>,
    fs_write_roots: Option<Vec<PathBuf>>,
    /// (host-or-bind-address, first-port, last-port), inclusive.
    tcp_connect_allowlist: Option<Vec<(String, u16, u16)>>,
    tcp_listen_allowlist: Option<Vec<(String, u16, u16)>>,
    /// Canonical language-owned bindings keyed by exact semantic domain.
    /// Equal payloads in different D1-D9 domains remain distinct HashMap keys.
    /// Residency alone never inserts a mechanism slot.
    domain_code_slots: HashMap<DomainIdentity, Value>,
    /// Результати завершених bootstrap-запусків за точним доменним ключем.
    /// Це стан завантажувача, не реєстр значень чи допуску функцій SENS.
    bootstrap_results: HashMap<DomainIdentity, Value>,
    /// Historical exact-eight compatibility slots. These are intentionally
    /// separate storage so a legacy byte can never collide with a canonical
    /// domain identity merely from its packed payload.
    legacy_code_slots: HashMap<crate::CoreDomainIdentity, Value>,
    /// Сесійний транскрипт друку. Живе тут, у спільному стані сесії, а не
    /// окремим `Rc` у кожному `Environment`.
    transcript: Transcript,
    /// Явна можливість годинника, спільна для середовищ цієї сесії.
    monotonic_clock: Option<Rc<dyn MonotonicClock>>,
}

impl Default for SessionState {
    fn default() -> Self {
        SessionState {
            table_selectors: Default::default(),
            selected_core_profile: None,
            cons_limit: None,
            cons_count: 0,
            eval_steps_remaining: None,
            eval_depth: 0,
            max_eval_depth: None,
            // Арена — ТИПОВЕ подання `cons`: кожна сесія народжується з
            // увімкненим швом арени. `Rc`-подання `Value` лишається
            // незмінним; арена стоїть поверх нього.
            arena_enabled: true,
            arena: Arena::default(),
            arena_handles: ArenaHandles::new(),
            arena_handles_hwm: ARENA_HANDLES_HWM_FLOOR,
            numeric_bit_limit: None,
            process_allowlist: None,
            host_capability_allowlist: None,
            fs_read_roots: None,
            fs_read_byte_limit: None,
            host_input_byte_limit: None,
            fs_write_byte_limit: None,
            fs_write_roots: None,
            tcp_connect_allowlist: None,
            tcp_listen_allowlist: None,
            domain_code_slots: HashMap::new(),
            bootstrap_results: HashMap::new(),
            legacy_code_slots: HashMap::new(),
            transcript: Transcript::default(),
            monotonic_clock: default_monotonic_clock(),
        }
    }
}

impl SessionState {
    /// Обмежити зростання `arena_handles` періодичним прибиранням за порогом
    /// високої позначки [`SessionState::arena_handles_hwm`].
    ///
    /// Слабкий власник у кожному записі тримає алокацію `Rc<PairNode>`
    /// живучою, тож записи мертвих пар треба прибирати явно — інакше карта
    /// росла б упродовж усієї довгої сесії. Політика:
    ///
    /// * доки довжина менша за поріг — нічого не робимо (амортизовано дешево);
    /// * щойно довжина сягає порогу — викидаємо записи з мертвим власником;
    /// * поріг піднімаємо лише тоді, коли ЖИВИЙ набір сам його переріс;
    ///   інакше вертаємо до [`ARENA_HANDLES_HWM_FLOOR`].
    ///
    /// Живі записи не викидаються ніколи: викинути живий запис означало б
    /// втратити комірку-опору для ще живої пари, тобто змінити семантику
    /// `cons`. Тому межа — це саме поріг, за яким прибираються мертві, а не
    /// жорстка стеля кількості.
    fn prune_dead_arena_handles(&mut self) {
        if self.arena_handles.len() < self.arena_handles_hwm {
            return;
        }
        self.arena_handles
            .retain(|_, (owner, _)| owner.strong_count() > 0);
        self.arena_handles_hwm = self
            .arena_handles
            .len()
            .saturating_mul(2)
            .max(ARENA_HANDLES_HWM_FLOOR);
    }
}

impl Environment {
    pub fn root() -> Self {
        Self(
            Rc::new(RefCell::new(Frame::empty(None))),
            (),
            Rc::new(RefCell::new(SessionState::default())),
        )
    }

    /// Надати цій сесії явну можливість монотонного годинника.
    ///
    /// Сесії WASI починають без неї. Хост має явно встановити джерело часу;
    /// сама збірка для WASI не імпортує системний годинник.
    pub fn with_monotonic_clock(self, clock: Rc<dyn MonotonicClock>) -> Self {
        self.2.borrow_mut().monotonic_clock = Some(clock);
        self
    }

    /// Відібрати в сесії можливість монотонного годинника.
    pub fn without_monotonic_clock(self) -> Self {
        self.2.borrow_mut().monotonic_clock = None;
        self
    }

    pub(crate) fn unix_time(&self) -> Option<std::time::Duration> {
        self.2
            .borrow()
            .monotonic_clock
            .as_ref()
            .and_then(|clock| clock.unix_time())
    }

    pub(crate) fn monotonic_nanoseconds(&self) -> Option<u128> {
        self.2
            .borrow()
            .monotonic_clock
            .as_ref()
            .map(|clock| clock.monotonic_nanoseconds())
    }

    /// Піднімає межу глибини нехвостової рекурсії оцінювача (типово 1024).
    ///
    /// **Викликач відповідає за стек.** Межа 1024 підібрана під 8-МіБ стек Rust;
    /// більшу межу можна ставити лише тоді, коли оцінювач справді працює на
    /// потоці з відповідно більшим стеком, інакше замість названої помилки
    /// процес буде вбито переповненням стеку.
    pub fn with_max_eval_depth(self, depth: usize) -> Self {
        self.2.borrow_mut().max_eval_depth = Some(depth);
        self
    }

    /// Opts this session into a maximum `cons` allocation count — past it,
    /// `cons` returns `ErrorKind::OutOfMemory` instead of succeeding.
    pub fn with_cons_limit(self, limit: usize) -> Self {
        self.2.borrow_mut().cons_limit = Some(limit);
        self
    }

    /// Opts this session into a bounded print transcript: at most `limit`
    /// lines are retained, evicting oldest-first. `output_take_new` still
    /// returns only the lines the consumer has not seen yet. Without this
    /// call the transcript stays unbounded (the historical behaviour).
    pub fn with_transcript_cap(self, limit: usize) -> Self {
        self.2.borrow_mut().transcript.cap = Some(limit);
        self
    }

    /// Opts this session into a ceiling on retained transcript **bytes**.
    ///
    /// `with_transcript_cap` counts lines, not bytes: a single very long line
    /// passed straight through it. The untrusted profile sets this
    /// automatically; an embedder keeping the unbounded transcript can leave it
    /// unset for bit-for-bit historical behaviour.
    pub fn with_transcript_byte_cap(self, limit: usize) -> Self {
        self.2.borrow_mut().transcript.byte_cap = Some(limit);
        self
    }

    /// Opts this session into a maximum bit width for exact arithmetic
    /// results — past it arithmetic returns `ErrorKind::NumericOverflow`.
    pub fn with_numeric_bit_limit(self, limit: usize) -> Self {
        self.2.borrow_mut().numeric_bit_limit = Some(limit);
        self
    }

    /// Mechanical resource budget for untrusted network sessions.
    /// Activate only AFTER Core4 and other trusted bootstrap libraries load.
    /// Counts include nested and tail-position evaluator dispatches.
    pub fn activate_untrusted_runtime_limits(&self) {
        const CONS_ADDITIONAL: usize = 100_000;
        const EVAL_DISPATCHES: usize = 500_000;
        const NUMERIC_BITS: usize = 4096;
        const PRINT_LINES: usize = 256;
        // Рядкова межа не обмежує БАЙТИ: одна строка на 100 МБ проходила
        // повз неї. 4 МіБ — достатньо для діагностики й мало для зловживання.
        const PRINT_BYTES: usize = 4 * 1024 * 1024;
        const HOST_INPUT_BYTES: usize = 4 * 1024 * 1024;

        let mut state = self.2.borrow_mut();
        // Preserve the already-accounted bootstrap allocations: never reset
        // cons_count, or the arena could have unaccounted surviving values.
        state.cons_limit = Some(state.cons_count.saturating_add(CONS_ADDITIONAL));
        state.eval_steps_remaining = Some(EVAL_DISPATCHES);
        state.numeric_bit_limit = Some(NUMERIC_BITS);
        state.host_input_byte_limit = Some(HOST_INPUT_BYTES);
        state.transcript.cap = Some(PRINT_LINES);
        state.transcript.byte_cap = Some(PRINT_BYTES);
    }

    /// Mechanism test/embedding hook; no additional SENS function is defined.
    pub fn with_eval_step_budget(self, steps: usize) -> Self {
        self.2.borrow_mut().eval_steps_remaining = Some(steps);
        self
    }

    /// A zero budget is a named failure, not successful SENS evaluation.
    pub(crate) fn consume_eval_step(&self) -> Result<(), ()> {
        let mut state = self.2.borrow_mut();
        if let Some(remaining) = state.eval_steps_remaining.as_mut() {
            if *remaining == 0 {
                return Err(());
            }
            *remaining -= 1;
        }
        Ok(())
    }

    /// Restricts process execution to exact program names.
    pub fn with_process_allowlist(self, programs: Vec<String>) -> Self {
        self.2.borrow_mut().process_allowlist = Some(programs);
        self
    }

    /// Недовірений TCP-сеанс: лише явно названі процеси можуть отримати
    /// host-виклик; файли, сокети, модель і точні island-механізми заборонені.
    pub fn untrusted_tcp(allowed_processes: Vec<String>) -> Self {
        let allowed_host = if allowed_processes.is_empty() {
            Vec::new()
        } else {
            vec![
                "process-run-raw".to_owned(),
                "процес-запустити-сирий".to_owned(),
            ]
        };
        Self::root()
            .with_process_allowlist(allowed_processes)
            .with_host_capability_allowlist(allowed_host)
            .with_fs_read_roots(Vec::new())
            .with_fs_write_roots(Vec::new())
            .with_tcp_connect_allowlist(Vec::new())
            .with_tcp_listen_allowlist(Vec::new())
    }

    /// Host-механізм — не значення та не семантика SENS.
    pub fn with_host_capability_allowlist(self, names: Vec<String>) -> Self {
        self.2.borrow_mut().host_capability_allowlist = Some(names);
        self
    }

    pub(crate) fn is_host_capability_allowed(&self, name: &str) -> bool {
        match &self.2.borrow().host_capability_allowlist {
            None => true,
            Some(names) => names.iter().any(|allowed| allowed == name),
        }
    }

    /// У недовіреному сеансі host-механізми із точними identity не допускаються.
    pub(crate) fn are_exact_host_capabilities_allowed(&self) -> bool {
        self.2.borrow().host_capability_allowlist.is_none()
    }

    /// Restricts host filesystem reads (`read-file`, `read-file-bytes`,
    /// `read-dir`, `load`) to paths under one of these roots. Canonicalization
    /// and symlink checks are deliberately performed by `sens-host`.
    pub fn with_fs_read_roots(self, roots: Vec<PathBuf>) -> Self {
        self.2.borrow_mut().fs_read_roots = Some(roots);
        self
    }

    /// Opts this session into a maximum number of bytes returned by one file read.
    ///
    /// The host checks the opened file size before reading and enforces the same
    /// ceiling while streaming, returning OutOfMemory without publishing partial
    /// bytes if the file is too large. None preserves the trusted historical profile.
    pub fn with_fs_read_byte_limit(self, limit: usize) -> Self {
        self.2.borrow_mut().fs_read_byte_limit = Some(limit);
        self
    }

    /// Opts this session into a separate per-operation host input byte ceiling.
    /// Trusted roots keep this unset; untrusted runtime activation sets 4 MiB.
    #[doc(hidden)]
    pub fn with_host_input_byte_limit(self, limit: usize) -> Self {
        self.2.borrow_mut().host_input_byte_limit = Some(limit);
        self
    }

    /// Configured per-operation host input byte ceiling.
    #[doc(hidden)]
    pub fn host_input_byte_limit(&self) -> Option<usize> {
        self.2.borrow().host_input_byte_limit
    }

    /// Opts this session into a maximum number of bytes accepted by one file write.
    ///
    /// The host stops converting a SENS byte list before copying byte max+1
    /// into its transport buffer. None preserves the trusted historical profile.
    pub fn with_fs_write_byte_limit(self, limit: usize) -> Self {
        self.2.borrow_mut().fs_write_byte_limit = Some(limit);
        self
    }

    /// Restricts host filesystem writes (`write-file`, `write-file-bytes`) to
    /// paths under one of these roots.
    pub fn with_fs_write_roots(self, roots: Vec<PathBuf>) -> Self {
        self.2.borrow_mut().fs_write_roots = Some(roots);
        self
    }

    /// Restricts outbound TCP connects to explicit host + inclusive port
    /// ranges. `None` remains unrestricted; an empty list is deny-all.
    pub fn with_tcp_connect_allowlist(self, entries: Vec<(String, u16, u16)>) -> Self {
        self.2.borrow_mut().tcp_connect_allowlist = Some(entries);
        self
    }

    /// Restricts TCP listen/bind operations independently from connect.
    pub fn with_tcp_listen_allowlist(self, entries: Vec<(String, u16, u16)>) -> Self {
        self.2.borrow_mut().tcp_listen_allowlist = Some(entries);
        self
    }

    /// Host-owned canonicalization needs a snapshot of the configured roots;
    /// exposing data does not give the core any filesystem behavior itself.
    pub fn fs_read_roots(&self) -> Option<Vec<PathBuf>> {
        self.2.borrow().fs_read_roots.clone()
    }

    /// Configured per-read byte ceiling for host adapters.
    pub fn fs_read_byte_limit(&self) -> Option<usize> {
        self.2.borrow().fs_read_byte_limit
    }

    /// Configured per-write byte ceiling for host adapters.
    pub fn fs_write_byte_limit(&self) -> Option<usize> {
        self.2.borrow().fs_write_byte_limit
    }

    pub fn fs_write_roots(&self) -> Option<Vec<PathBuf>> {
        self.2.borrow().fs_write_roots.clone()
    }

    pub fn is_tcp_connect_allowed(&self, host: &str, port: u16) -> bool {
        match &self.2.borrow().tcp_connect_allowlist {
            Some(entries) => entries.iter().any(|(allowed_host, first, last)| {
                allowed_host == host && *first <= port && port <= *last
            }),
            None => true,
        }
    }

    pub fn is_tcp_listen_allowed(&self, address: &str, port: u16) -> bool {
        match &self.2.borrow().tcp_listen_allowlist {
            Some(entries) => entries.iter().any(|(allowed_address, first, last)| {
                allowed_address == address && *first <= port && port <= *last
            }),
            None => true,
        }
    }

    /// Called by `cons` before allocating; `Err(())` means the configured
    /// limit (if any) is already reached. No-op when unbounded.
    /// Увійти в один рівень нехвостової рекурсії оцінювача.
    ///
    /// Повертає сторож, який зменшує лічильник у `Drop` — тож вихід через `?`
    /// теж його знімає. Межа навмисно нижча за глибину, на якій Rust-стек
    /// переповнюється: краще названа помилка, ніж убитий процес.
    pub(crate) fn enter_eval_depth(&self) -> Result<EvalDepthGuard<'_>, ()> {
        // 1024 — компроміс: достатньо для реальних нехвостових програм, і
        // помітно нижче за глибину, на якій 8-МіБ стек Rust переповнюється.
        // Читач обмежує структуру 768, тож ця межа не має ламати наявні дані.
        let mut state = self.2.borrow_mut();
        let max_depth = state.max_eval_depth.unwrap_or_else(process_max_eval_depth);
        if state.eval_depth >= max_depth {
            return Err(());
        }
        state.eval_depth += 1;
        drop(state);
        Ok(EvalDepthGuard { environment: self })
    }

    /// Залишок бюджету комірок CONS у поточному сеансі.
    ///
    /// Це лише знімок для обмеження джерела вводу. Остаточне списання все
    /// одно виконує try_alloc_cons_n після успішного читання списку.
    #[doc(hidden)]
    pub fn remaining_cons_budget(&self) -> Option<usize> {
        let state = self.2.borrow();
        state.cons_limit.map(|limit| limit.saturating_sub(state.cons_count))
    }

    /// Побудувати список із потоку, який може повертати помилки.
    ///
    /// За скінченного бюджету споживає не більше ніж доступний залишок плюс
    /// один елемент-свідок переповнення. Комірки списуються один раз після
    /// успішного завершення джерела й перед побудовою Value.
    #[doc(hidden)]
    pub fn try_cons_list<I>(
        &self,
        values: I,
        span: Span,
    ) -> Result<Value, LanguageError>
    where
        I: IntoIterator<Item = Result<Value, LanguageError>>,
    {
        let mut values = values.into_iter();
        let mut items = Vec::new();

        if let Some(remaining) = self.remaining_cons_budget() {
            loop {
                match values.next() {
                    Some(Ok(_)) if items.len() >= remaining => {
                        return Err(LanguageError::new(
                            ErrorKind::OutOfMemory,
                            "list: resource limit reached · dosiahnuto mezhi resursu",
                            span,
                        ));
                    }
                    Some(Ok(value)) => items.push(value),
                    Some(Err(error)) => return Err(error),
                    None => break,
                }
            }
        } else {
            for value in values {
                items.push(value?);
            }
        }

        self.try_alloc_cons_n(items.len()).map_err(|_| {
            LanguageError::new(
                ErrorKind::OutOfMemory,
                "list: resource limit reached · dosiahnuto mezhi resursu",
                span,
            )
        })?;
        Ok(Value::list(items))
    }

    /// Побудувати список, **зарядивши** кожну його комірку.
    ///
    /// Обмежений потік зупиняється на одному елементі понад залишок бюджету;
    /// довірене необмежене оточення зберігає історичну поведінку.
    pub fn cons_list<I>(&self, values: I) -> Result<Value, LanguageError>
    where
        I: IntoIterator<Item = Value>,
    {
        self.try_cons_list(values.into_iter().map(Ok), Span { start: 0, end: 0 })
    }

    pub(crate) fn try_alloc_cons(&self) -> Result<(), ConsAllocationError> {
        self.try_alloc_cons_n(1)
    }

    /// Зарахувати `n` cons-комірок одразу.
    ///
    /// **Навіщо.** `try_alloc_cons` рахує по одній, і ним користувався лише
    /// примітив `cons`. Але `список`, `приєднати`, хвіст решти параметрів і
    /// `quote` будують **багато** пар за один виклик — і жоден із них ліміт не
    /// бачив. Найгірший випадок: `приєднати` копіює входи, тож `x ← (приєднати x x)`
    /// подвоює кількість пар за ~3 диспетчери й вичерпує памʼять задовго до
    /// того, як `cons_count` дійде до ліміту.
    ///
    /// Тому зараховуємо одразу стільки, скільки буде створено, і відмовляємо
    /// **до** побудування — fail-closed, як і решта SENS.
    pub fn try_alloc_cons_n(&self, n: usize) -> Result<(), ConsAllocationError> {
        if n == 0 {
            return Ok(());
        }
        let mut limits = self.2.borrow_mut();
        if let Some(limit) = limits.cons_limit {
            if limits.cons_count.saturating_add(n) > limit {
                return Err(ConsAllocationError::LimitReached);
            }
        }
        limits.cons_count = limits.cons_count.saturating_add(n);
        Ok(())
    }

    // ── Арена як BACKING-STORE для `cons` (єдина точка — `cons_values`) ────

    /// Опт-ін: зробити арену BACKING-STORE для `cons`. Без цього виклику
    /// єдина точка алокації `cons_values` лишається на `Rc::new(PairNode)`.
    /// Перемикач живе в спільному стані сесії, тож сигнатури виконавця
    /// не змінюються.
    pub fn with_arena_cons(self) -> Self {
        self.2.borrow_mut().arena_enabled = true;
        self
    }

    /// Чи ввімкнено арену для `cons` у цій сесії.
    pub(crate) fn arena_cons_enabled(&self) -> bool {
        self.2.borrow().arena_enabled
    }

    /// Шов алокації `cons`: зареєструвати одну нову комірку арени.
    /// Існуючі діти вже є точними Value: їх не можна рекурсивно
    /// матеріалізувати на кожному кроці (100k CONS → O(n²) та WASM stack overflow).
    /// Дескриптори Edge::Cell забезпечують обхід арени/GC, а та сама
    /// пара Rc<PairNode> лишається виконавним значенням із поділеними хвостами.
    pub(crate) fn arena_cons(&self, head: Value, tail: Value) -> Value {
        let mut guard = self.2.borrow_mut();
        let state: &mut SessionState = &mut guard;
        // Обмеження зростання карти за порогом високої позначки.
        state.prune_dead_arena_handles();
        let head_edge = arena_edge_for(&state.arena, &state.arena_handles, &head);
        let tail_edge = arena_edge_for(&state.arena, &state.arena_handles, &tail);
        let cell = state.arena.alloc_with(head_edge, tail_edge);
        // Створюємо лише кореневу пару, без рекурсивного read-back
        // усіх дочірніх Edge::Cell. Наявні Rc залишаються розділеними;
        // кожен CONS виконує O(1) роботи, а арена зберігає точні ребра.
        let node = Rc::new(PairNode { head, tail });
        state
            .arena_handles
            .insert(Rc::as_ptr(&node) as usize, (Rc::downgrade(&node), cell));
        Value::Pair(node)
    }

    /// Кількість слотів арени (свідок).
    pub fn arena_len(&self) -> usize {
        self.2.borrow().arena.len()
    }

    /// Скільки записів зараз у `arena_handles` (свідок межі зростання).
    pub fn arena_handles_len(&self) -> usize {
        self.2.borrow().arena_handles.len()
    }

    /// Чи має це значення живу комірку-опору в арені.
    pub fn arena_backs(&self, value: &Value) -> bool {
        let state = self.2.borrow();
        match value {
            Value::Pair(node) => match state.arena_handles.get(&(Rc::as_ptr(node) as usize)) {
                Some((owner, cell)) => {
                    owner.strong_count() > 0 && state.arena.cell(*cell).is_some()
                }
                None => false,
            },
            _ => false,
        }
    }

    /// Скільки комірок арени досяжні з цих значень-коренів (свідок).
    pub fn arena_reachable_count(&self, roots: &[Value]) -> usize {
        let state = self.2.borrow();
        let cells = arena_root_cells(&state.arena_handles, roots);
        state.arena.reachable(&cells).len()
    }

    /// Скільки комірок арени недосяжні з цих значень-коренів (сміття).
    pub fn arena_garbage_count(&self, roots: &[Value]) -> usize {
        let state = self.2.borrow();
        let cells = arena_root_cells(&state.arena_handles, roots);
        state.arena.garbage(&cells).len()
    }

    /// Зібрати недосяжне з цих значень-коренів; повертає кількість
    /// вигрібених комірок. Досяжні комірки лишаються живими.
    pub fn arena_collect(&self, roots: &[Value]) -> usize {
        let mut state = self.2.borrow_mut();
        let cells = arena_root_cells(&state.arena_handles, roots);
        state.arena.collect(&cells).len()
    }

    pub(crate) fn numeric_bit_limit(&self) -> Option<usize> {
        self.2.borrow().numeric_bit_limit
    }

    /// Return the explicitly selected Core profile, if a profile loader selected one.
    pub fn selected_core_profile(&self) -> Option<CoreProfile> {
        self.2.borrow().selected_core_profile
    }

    /// Mechanism-only selector. Core meaning remains owned by SENS contracts.
    pub(crate) fn select_core_profile(&self, profile: CoreProfile) {
        self.2.borrow_mut().selected_core_profile = Some(profile);
    }

    /// Native root sessions are unrestricted (`None`). An embedding can set
    /// an exact allowlist; an empty allowlist is an explicit deny-all policy.
    pub fn is_process_allowed(&self, program: &str) -> bool {
        match &self.2.borrow().process_allowlist {
            Some(programs) => programs.iter().any(|allowed| allowed == program),
            None => true,
        }
    }

    /// Чи це кадр верхнього рівня сесії (без lexical parent).
    pub(crate) fn is_root(&self) -> bool {
        self.0.borrow().parent.is_none()
    }

    /// Результат фактично завершеного bootstrap, спільний для кадрів сесії.
    pub(crate) fn completed_bootstrap_result(&self, identity: DomainIdentity) -> Option<Value> {
        self.2.borrow().bootstrap_results.get(&identity).cloned()
    }

    pub(crate) fn complete_bootstrap(&self, identity: DomainIdentity, value: Value) {
        self.2
            .borrow_mut()
            .bootstrap_results
            .insert(identity, value);
    }

    pub(crate) fn table_selector(&self, identity: DomainIdentity) -> Option<Value> {
        self.2.borrow().table_selectors.get(&identity).cloned()
    }

    pub(crate) fn keep_table_selector(&self, identity: DomainIdentity, value: Value) {
        self.2.borrow_mut().table_selectors.insert(identity, value);
    }

    /// Кореневий кадр цієї сесії.
    pub(crate) fn session_root(&self) -> Environment {
        let mut current = self.clone();
        loop {
            let parent = current.0.borrow().parent.clone();
            match parent {
                Some(parent) => current = parent,
                None => return current,
            }
        }
    }

    /// Canonical exact-domain language slot.
    pub(crate) fn domain_code_slot(&self, identity: impl Into<DomainIdentity>) -> Option<Value> {
        let identity = identity.into();
        self.2.borrow().domain_code_slots.get(&identity).cloned()
    }

    /// Чи має точна доменна identity зв'язування в цьому середовищі.
    /// Зайнятість не доводить, що прив'язане значення можна викликати.
    /// Whether an exact domain identity has a runtime binding in this environment.
    /// Occupancy alone does not establish that the bound value is callable.
    pub fn has_domain_code_slot(&self, identity: impl Into<DomainIdentity>) -> bool {
        let identity = identity.into();
        self.2.borrow().domain_code_slots.contains_key(&identity)
    }

    /// Binds one concrete mechanism to one already-known exact-domain identity.
    /// Width/residency alone never grants callability.
    pub(crate) fn bind_domain_code_slot_once(
        &self,
        identity: impl Into<DomainIdentity>,
        value: Value,
    ) -> bool {
        let identity = identity.into();
        let mut limits = self.2.borrow_mut();
        // Exact domain identity (width AND payload) is the whole key.
        // Vacant/Occupied prevents a second lookup and forbids overwrites.
        match limits.domain_code_slots.entry(identity) {
            Entry::Vacant(slot) => {
                slot.insert(value);
                true
            }
            Entry::Occupied(_) => false,
        }
    }

    /// Transitional historical exact-eight compatibility lookup.
    ///
    /// Kept under the old method name so this slice does not grow CoreDomainIdentity API
    /// surface. New canonical code uses domain_code_slot.
    pub(crate) fn code_slot(&self, sid: crate::CoreDomainIdentity) -> Option<Value> {
        self.2.borrow().legacy_code_slots.get(&sid).cloned()
    }

    /// Transitional historical exact-eight compatibility binding.
    ///
    /// New canonical code uses bind_domain_code_slot_once.
    pub(crate) fn bind_code_slot_once(&self, sid: crate::CoreDomainIdentity, value: Value) -> bool {
        let mut limits = self.2.borrow_mut();
        // Historical W8 never shares a keyspace with exact D8.
        match limits.legacy_code_slots.entry(sid) {
            Entry::Vacant(slot) => {
                slot.insert(value);
                true
            }
            Entry::Occupied(_) => false,
        }
    }

    /// A child frame is the future lexical boundary captured by a closure. It
    /// shares all session policy/limits (and thus the transcript) with its
    /// parent.
    pub fn child(&self) -> Self {
        Self(
            Rc::new(RefCell::new(Frame::empty(Some(self.clone())))),
            (),
            self.2.clone(),
        )
    }

    /// Кадр виклику замикання: значення параметрів за номером слота.
    pub(crate) fn child_with_slots(
        &self,
        names: Rc<[Rc<str>]>,
        slots: Vec<Value>,
        pure: bool,
    ) -> Self {
        let mut frame = Frame::empty(Some(self.clone()));
        frame.slot_names = Some(names);
        // Slots are immutable after parameter binding: discard unused Vec capacity.
        frame.slots = slots.into_boxed_slice();
        frame.pure = pure;
        Self(Rc::new(RefCell::new(frame)), (), self.2.clone())
    }

    /// Значення `Local(depth, index)`: слот `index` кадру на `depth` кроків вище.
    pub(crate) fn get_local(&self, depth: u32, index: u32) -> Option<Value> {
        let mut frame = Rc::clone(&self.0);
        for _ in 0..depth {
            let parent = frame
                .borrow()
                .parent
                .as_ref()
                .map(|parent| Rc::clone(&parent.0))?;
            frame = parent;
        }
        let current = frame.borrow();
        current.slots.get(index as usize).cloned()
    }

    /// Імена параметрів кадрів, крізь які розв'язувач може бачити: від цього
    /// кадру вгору, доки кадри мають слоти; нечистий кадр — останній (його
    /// тіло може визначити нове ім'я, що затінить глибші).
    pub(crate) fn lexical_slot_scopes(&self) -> Vec<Rc<[Rc<str>]>> {
        let mut scopes = Vec::new();
        let mut frame = Rc::clone(&self.0);
        loop {
            let parent = {
                let current = frame.borrow();
                let Some(names) = &current.slot_names else {
                    break;
                };
                scopes.push(Rc::clone(names));
                if !current.pure {
                    break;
                }
                current.parent.as_ref().map(|parent| Rc::clone(&parent.0))
            };
            match parent {
                Some(parent) => frame = parent,
                None => break,
            }
        }
        scopes
    }

    /// Перепід'єднує лише безпосереднього lexical parent цього frame.
    /// Це host/UI-механізм для стабільного user-frame поверх змінної
    /// програмної поверхні; Lisp-семантику він не розширює.
    /// Відхиляє цикли та parent з іншим станом сесії.
    pub fn reparent(&self, parent: Environment) -> Result<(), &'static str> {
        if !Rc::ptr_eq(&self.2, &parent.2) {
            return Err("new parent must share session state");
        }

        let mut current = Some(parent.clone());
        while let Some(environment) = current {
            if Rc::ptr_eq(&self.0, &environment.0) {
                return Err("reparent would create an environment cycle");
            }
            current = environment.0.borrow().parent.clone();
        }

        self.0.borrow_mut().parent = Some(parent);
        Ok(())
    }

    pub fn print(&self, line: String) {
        self.2.borrow_mut().transcript.push(line);
    }

    pub fn output_snapshot(&self) -> Vec<String> {
        self.2.borrow().transcript.snapshot()
    }

    pub fn output_take_new(&self) -> Vec<String> {
        self.2.borrow_mut().transcript.take_new()
    }

    /// Snapshot of every visible binding, root-first, shadowed names resolved
    /// to their innermost value.
    pub fn snapshot(&self) -> Vec<(Rc<str>, Value)> {
        let mut frames = Vec::new();
        let mut current = Some(self.clone());
        while let Some(env) = current {
            frames.push(env.0.clone());
            current = env.0.borrow().parent.clone();
        }
        let mut out: Vec<(Rc<str>, Value)> = Vec::new();
        for frame in frames.iter().rev() {
            let f = frame.borrow();
            let slots = f
                .slot_names
                .iter()
                .flat_map(|names| names.iter().zip(f.slots.iter()));
            for (name, value) in slots.chain(f.values.iter()) {
                match out.iter_mut().find(|(n, _)| n == name) {
                    Some(slot) => slot.1 = value.clone(),
                    None => out.push((name.clone(), value.clone())),
                }
            }
        }
        out.sort_by(|a, b| a.0.cmp(&b.0));
        out
    }

    pub fn define(&self, name: impl Into<Rc<str>>, value: Value) {
        let name = name.into();
        let mut frame = self.0.borrow_mut();
        match frame.slot_index(&name) {
            Some(index) => frame.slots[index] = value,
            None => {
                frame.values.insert(name, value);
            }
        }
    }

    /// Updates the nearest already-existing lexical binding and never creates one.
    ///
    /// This is the storage mechanism used by the exact D5 SET/SETQ residents.
    /// Semantic authority remains with the D5 domain law; this method only mutates
    /// the selected environment cell after the evaluator has resolved the target.
    pub(crate) fn update_nearest_existing(&self, name: &str, value: Value) -> bool {
        let mut frame = Rc::clone(&self.0);
        loop {
            let parent = {
                let mut current = frame.borrow_mut();
                if let Some(index) = current.slot_index(name) {
                    current.slots[index] = value;
                    return true;
                }
                if let Some(slot) = current.values.get_mut(name) {
                    *slot = value;
                    return true;
                }
                current.parent.as_ref().map(|parent| Rc::clone(&parent.0))
            };
            let Some(next) = parent else {
                return false;
            };
            frame = next;
        }
    }

    pub fn get(&self, name: &str) -> Option<Value> {
        // Walk the frames themselves: cloning an `Environment` per step would
        // run its `Drop` for every step of every lookup.
        let mut frame = Rc::clone(&self.0);
        loop {
            let parent = {
                let current = frame.borrow();
                if let Some(index) = current.slot_index(name) {
                    return Some(current.slots[index].clone());
                }
                if let Some(value) = current.values.get(name) {
                    return Some(value.clone());
                }
                current.parent.as_ref().map(|parent| Rc::clone(&parent.0))
            };
            frame = parent?;
        }
    }
}

impl Drop for Environment {
    fn drop(&mut self) {
        // Only the last owner of a frame frees it. Its parent chain is then
        // released iteratively: each frame that dies gives up its parent
        // before it drops, so no drop recurses through the chain (a deep
        // recursion would overflow the stack). Dropping a shared handle only
        // decrements a reference count and allocates nothing.
        if Rc::strong_count(&self.0) != 1 {
            return;
        }
        let Ok(mut frame) = self.0.try_borrow_mut() else {
            return;
        };
        let mut next = frame.parent.take();
        drop(frame);
        while let Some(environment) = next {
            next = if Rc::strong_count(&environment.0) == 1 {
                environment
                    .0
                    .try_borrow_mut()
                    .ok()
                    .and_then(|mut parent_frame| parent_frame.parent.take())
            } else {
                None
            };
            // `environment` now has no parent, so its own drop is shallow.
            drop(environment);
        }
    }
}

/// Ребро арени для значення-дитини: `Edge::Cell`, якщо дитина вже має ЖИВУ
/// комірку в арені, інакше листове `Edge::Atom` (вузол без комірки не чорніє).
///
/// Запис визнається чинним лише коли слабкий власник ще живий
/// (`strong_count() > 0`) І комірку не вигріб колектор. Завдяки тому, що
/// `Weak` тримає алокацію `Rc` живою, адреса не перевикористовується, тож
/// застарілий запис фізично не може збігтися з новою парою.
fn arena_edge_for(arena: &Arena, handles: &ArenaHandles, value: &Value) -> Edge {
    if let Value::Pair(node) = value {
        if let Some((owner, cell)) = handles.get(&(Rc::as_ptr(node) as usize)) {
            if owner.strong_count() > 0 && arena.cell(*cell).is_some() {
                return Edge::Cell(*cell);
            }
        }
    }
    Edge::Atom(value.clone())
}

/// Дескриптори-корені для значень: беруться лише ті, що мають живу комірку в арені.
fn arena_root_cells(handles: &ArenaHandles, roots: &[Value]) -> Vec<CellRef> {
    roots
        .iter()
        .filter_map(|value| match value {
            Value::Pair(node) => handles
                .get(&(Rc::as_ptr(node) as usize))
                .filter(|(owner, _)| owner.strong_count() > 0)
                .map(|(_, cell)| *cell),
            _ => None,
        })
        .collect()
}

#[derive(Clone, Debug)]
pub struct Session {
    pub environment: Environment,
}

impl Session {
    /// Construct only the mechanical root environment for programs made from
    /// already-admitted exact domain words. No Lisp macro definitions or Core4
    /// library are installed. Opt-in: `Session::default()` retains its
    /// historical macro-loaded embedding contract.
    ///
    /// Use `load_macro_library(&mut session)` before any program requiring
    /// macros, or `load_core_library(&mut session)` for the full Lisp-owned
    /// core bootstrap. This constructor does not invent any domain semantics.
    pub fn bare() -> Self {
        Self {
            environment: Environment::root(),
        }
    }
}

impl Default for Session {
    fn default() -> Self {
        let mut session = Self {
            environment: Environment::root(),
        };
        // `Default` не може повернути `Result`, тож відмова тут неминуче стає
        // панікою. Але повідомлення мусить нести ПРИЧИНУ: без неї збій на
        // старті виглядає як «щось зламалося» і не дає жодної зачіпки —
        // а коштує він усього: REPL, WASM і кожен embedder вмирають разом.
        crate::load_macro_library(&mut session).unwrap_or_else(|error| {
            panic!("embedded lib/macro.lisp must bootstrap a default Session: {error}")
        });
        crate::install_default_language_mechanisms(&session.environment);
        session
    }
}

/// Знімає рівень глибини оцінювача при виході з області — включно з `?`.
pub(crate) struct EvalDepthGuard<'a> {
    environment: &'a Environment,
}

impl Drop for EvalDepthGuard<'_> {
    fn drop(&mut self) {
        let mut state = self.environment.2.borrow_mut();
        state.eval_depth = state.eval_depth.saturating_sub(1);
    }
}

#[cfg(test)]
mod safety_cycle_tests {
    use super::*;
    use std::sync::{
        atomic::{AtomicUsize, Ordering},
        Arc,
    };

    #[test]
    fn closure_stored_in_its_captured_frame_forms_a_strong_cycle() {
        struct DropProbe(Arc<AtomicUsize>);

        impl Drop for DropProbe {
            fn drop(&mut self) {
                self.0.fetch_add(1, Ordering::SeqCst);
            }
        }

        let dropped = Arc::new(AtomicUsize::new(0));
        let mut session = Session::bare();
        session.environment.define(
            "safety-resource",
            Value::host_resource("safety-test", 99, DropProbe(Arc::clone(&dropped))),
        );

        crate::eval_program("(визначити self (функція () self))", &mut session)
            .expect("SENS DEFINE/LAMBDA should create a recursive closure");

        let weak_frame = Rc::downgrade(&session.environment.0);
        drop(session);

        // Frame owns the recursive binding; Closure captures the same Environment.
        // This intentionally forms Frame -> Closure -> Environment -> Frame.
        // The opaque host resource proves the cycle retains the whole frame.
        assert!(weak_frame.upgrade().is_some());
        assert_eq!(dropped.load(Ordering::SeqCst), 0);

        // Break the cycle explicitly so this test does not leak.
        let frame = weak_frame.upgrade().expect("cycle kept the Frame alive");
        frame.borrow_mut().values.remove("self");
        drop(frame);

        assert!(weak_frame.upgrade().is_none());
        assert_eq!(dropped.load(Ordering::SeqCst), 1);
    }
}

/// Можливості хоста: закрити останню ділянку карти fail-open.
///
/// `is_host_capability_allowed` — `pub(crate)`, тож інтеграційні тести в `tests/`
/// її не бачать. Через це вона була єдиною можливістю без покриття, хоч має ту
/// саму форму, що й решта: `None` = дозволено все, `Some([])` = заборонено все.
#[cfg(test)]
mod host_capability_tests {
    use super::*;

    #[test]
    fn default_environment_allows_every_host_capability() {
        let root = Environment::root();
        // Фіксація поточної поведінки: типовий стан — fail-open.
        assert!(root.is_host_capability_allowed("clock.monotonic"));
        assert!(root.is_host_capability_allowed("network.tcp"));
        assert!(root.is_host_capability_allowed("будь-що-взагалі"));
    }

    #[test]
    fn empty_host_capability_allowlist_denies_everything() {
        let denied = Environment::root().with_host_capability_allowlist(Vec::new());
        assert!(
            !denied.is_host_capability_allowed("clock.monotonic"),
            "порожній allowlist мусить забороняти все, а не дозволяти"
        );
        assert!(!denied.is_host_capability_allowed(""));
    }

    #[test]
    fn host_capability_allowlist_matches_exactly() {
        let restricted =
            Environment::root().with_host_capability_allowlist(vec!["clock.monotonic".to_owned()]);
        assert!(restricted.is_host_capability_allowed("clock.monotonic"));
        // Точний збіг, не префікс і не підрядок.
        assert!(!restricted.is_host_capability_allowed("clock"));
        assert!(!restricted.is_host_capability_allowed("clock.monotonic.extra"));
        assert!(!restricted.is_host_capability_allowed("Clock.Monotonic"));
    }
}

#[cfg(test)]
mod session_bootstrap_tests {
    //! `Session::default()` не може повернути помилку — вона стає панікою.
    //! Тому єдиний спосіб дізнатися про зламану вбудовану бібліотеку макросів
    //! ДО релізу — прогнати це в тестах. Без такого тесту зіпсований
    //! `lib/macro.lisp` валить REPL, WASM і кожен embedder одразу.
    //!
    //! Перша версія цих тестів перевіряла `arena_len() > 0` — і впала в CI:
    //! bootstrap не зобов'язаний виділяти комірки арени (вона заповнюється
    //! лише `cons`-путями). Твердження про арену було моїм припущенням, а не
    //! властивістю. Тепер тест перевіряє рівно те, що справді є: побудова
    //! проходить без паніки, і сесія приходить із робочим оточенням.

    use crate::Session;

    #[test]
    fn default_session_bootstraps_the_embedded_macro_library() {
        // Сама побудова — це й є перевірка: `load_macro_library` виконує
        // вбудовану програму, і будь-яка помилка розбору чи виконання
        // зробила б цей вираз панікою з причиною в повідомленні.
        let session = Session::default();
        // Переконуємось, що оточення справді існує й доступне — інакше
        // «побудова пройшла» нічого не варте.
        assert!(
            session
                .environment
                .get("неіснуюче-ім'я-для-перевірки")
                .is_none(),
            "свіже оточення не мусить мати випадкових зв'язувань"
        );
    }

    #[test]
    fn two_default_sessions_are_independent() {
        // Bootstrap не мусить мати спільного змінного стану: друга сесія
        // не повинна залежати від того, чи створювали першу.
        let first = Session::default();
        let second = Session::default();
        assert!(first
            .environment
            .get("неіснуюче-ім'я-для-перевірки")
            .is_none());
        assert!(second
            .environment
            .get("неіснуюче-ім'я-для-перевірки")
            .is_none());
    }
}


#[cfg(test)]
mod bounded_cons_list_tests {
    use super::*;
    use std::{cell::Cell, rc::Rc};

    #[test]
    fn fallible_list_builder_reads_only_one_item_past_the_budget() {
        let environment = Environment::root().with_cons_limit(5);
        let pulled = Rc::new(Cell::new(0));
        let observed = Rc::clone(&pulled);
        let values = (0..10_000).map(move |_| {
            observed.set(observed.get() + 1);
            Ok(Value::Nil)
        });

        let error = environment
            .try_cons_list(values, Span::default())
            .expect_err("the sixth element exceeds a five-cell budget");
        assert_eq!(error.kind, ErrorKind::OutOfMemory);
        assert_eq!(pulled.get(), 6);
    }

    #[test]
    fn cons_list_accepts_exact_budget_and_rejects_the_next_cell() {
        let environment = Environment::root().with_cons_limit(5);
        assert!(matches!(
            environment.cons_list((0..5).map(|_| Value::Nil)),
            Ok(Value::Pair(_))
        ));
        assert_eq!(environment.remaining_cons_budget(), Some(0));
        assert_eq!(
            environment.cons_list([Value::Nil]).expect_err("budget exhausted").kind,
            ErrorKind::OutOfMemory
        );
    }

    #[test]
    fn trusted_environment_keeps_host_input_unbounded() {
        let trusted = Environment::root();
        assert_eq!(trusted.host_input_byte_limit(), None);
        assert_eq!(trusted.remaining_cons_budget(), None);
        assert!(matches!(
            trusted.cons_list((0..600).map(|_| Value::Nil)),
            Ok(Value::Pair(_))
        ));
    }

    #[test]
    fn untrusted_activation_sets_a_separate_host_input_ceiling() {
        let environment = Environment::root();
        environment.activate_untrusted_runtime_limits();
        assert_eq!(environment.host_input_byte_limit(), Some(4 * 1024 * 1024));
    }
}
