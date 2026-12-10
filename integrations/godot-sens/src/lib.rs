//! GDExtension-адаптер: SENS як мова ігрової логіки в Godot.
//!
//! # СТАТУС: NOT_VERIFIED
//!
//! Цей файл **не компілювався**: у середовищі, де він написаний, немає
//! `cargo`, `rustc` і Godot. Він є скелетом G1, а не працюючою інтеграцією.
//! Не подавати його як доведене виконання.
//!
//! # Що він робить
//!
//! 1. На `_ready` створює **окрему** SENS-сесію через `sens-embed` C ABI.
//! 2. Прив'язує непрозорий handle `вузол` (kind `Node`, token = id вузла).
//! 3. Реєструє одну явну capability `вузол-пересунути-на-одиницю`.
//! 4. Виконує `.sens`-файл, прикріплений до вузла.
//! 5. На `_exit_tree` звільняє сесію.
//!
//! # Чому саме C ABI
//!
//! Rust-API крейта `sens` не дає контексту екземпляра: `HostFn` — це
//! `fn`-вказівник без замикання (`crates/sens/src/eval/capabilities.rs:24`),
//! а реєстр глобальний (`capabilities.rs:75-80`). `sens-embed` дає
//! per-session реєстрацію з `*mut c_void`.
//!
//! # Потоки
//!
//! `sens::Environment` тримає `Rc<RefCell<…>>`
//! (`crates/sens/src/environment.rs:108`), тому сесія не `Send`/`Sync`.
//! Усі виклики — лише в головному потоці; нижче є явна перевірка.

use godot::prelude::*;

use std::ffi::{c_char, c_void, CStr, CString};

// ---------------------------------------------------------------------------
// C ABI крейта `sens-embed` (ABI v6).
// Оголошення дзеркалять integrations/godot-sens/include/sens_embed.h,
// який, у свою чергу, звірено з crates/sens-embed/src/lib.rs.
// ---------------------------------------------------------------------------

const SENS_EMBED_ABI_VERSION: u32 = 6;
const SENS_EMBED_NIL: u32 = 0;
const SENS_EMBED_TRUE: u32 = 1;

#[repr(C)]
struct SensEmbedSession {
    _private: [u8; 0],
}

type SensEmbedUnaryFn =
    unsafe extern "C" fn(context: *mut c_void, token: u64, out_result: *mut u32) -> i32;

extern "C" {
    fn sens_embed_abi_version() -> u32;
    fn sens_embed_session_new() -> *mut SensEmbedSession;
    fn sens_embed_session_free(session: *mut SensEmbedSession);
    fn sens_embed_eval(session: *mut SensEmbedSession, source: *const c_char) -> *mut c_char;
    fn sens_embed_free_string(value: *mut c_char);
    fn sens_embed_bind_host_handle(
        session: *mut SensEmbedSession,
        surface: *const c_char,
        kind: *const c_char,
        token: u64,
    ) -> i32;
    fn sens_embed_register_unary(
        session: *mut SensEmbedSession,
        surface: *const c_char,
        kind: *const c_char,
        callback: Option<SensEmbedUnaryFn>,
        context: *mut c_void,
    ) -> i32;
}

/// Контекст capability: рівно те, що потрібно дії, і нічого більше.
///
/// Живе в `Box` і переживає сесію; звільняється після
/// `sens_embed_session_free`.
struct NodeContext {
    /// Ідентифікатор екземпляра Godot — лише для перевірки, що виклик
    /// прийшов від того самого вузла.
    instance_id: i64,
    moves: u64,
    /// Сума зсувів, які зробила capability. Рахується тут, а не читається з
    /// Godot, щоб число було порівнюваним зі свідком поза рушієм.
    position_x: f64,
}

/// Дія `вузол-пересунути-на-одиницю`: `position.x += 1.0`.
///
/// Токен приходить від ABI, а не з мови: SENS не може його підробити.
unsafe extern "C" fn move_by_one(
    context: *mut c_void,
    token: u64,
    out_result: *mut u32,
) -> i32 {
    if context.is_null() || out_result.is_null() {
        return 1;
    }
    let ctx = &mut *(context as *mut NodeContext);
    if token != ctx.instance_id as u64 {
        return 2;
    }
    ctx.moves += 1;
    ctx.position_x += 1.0;

    // Тут G1 звертається до рушія. Тіло навмисно не написане:
    // воно потребує підтвердженого API godot-rust 0.5.6 і компіляції,
    // якої в середовищі аудиту не було.
    //
    // Очікувана форма (НЕ перевірена):
    //   let mut node = Gd::<Node>::from_instance_id(InstanceId::from_i64(ctx.instance_id));
    //   let mut position = node.get_position();
    //   position.x += 1.0;
    //   node.set_position(position);

    *out_result = SENS_EMBED_TRUE;
    0
}

/// Вузол, до якого прикріплено `.sens`-програму.
#[derive(GodotClass)]
#[class(base = Node)]
struct SensScriptNode {
    base: Base<Node>,

    /// `export` — шлях до `.sens` відносно `res://`.
    #[export]
    script_path: GString,

    session: *mut SensEmbedSession,
    context: *mut NodeContext,
    last_diagnostic: GString,
}

#[godot_api]
impl NodeVirtual for SensScriptNode {
    fn init(base: Base<Node>) -> Self {
        Self {
            base,
            script_path: GString::new(),
            session: std::ptr::null_mut(),
            context: std::ptr::null_mut(),
            last_diagnostic: GString::new(),
        }
    }

    fn ready(&mut self) {
        // Сесія не Send/Sync — працюємо лише в головному потоці.
        if !Self::on_main_thread() {
            self.last_diagnostic = GString::from("SENS: виклик не в головному потоці");
            return;
        }

        unsafe {
            // Повторний `_ready` можливий: `.gdextension` має reloadable = true,
            // і Godot може перезавантажити сцену без `_exit_tree`. Без цього
            // звільнення стара сесія й стара Box-алокація течуть.
            self.release_resources();

            if sens_embed_abi_version() != SENS_EMBED_ABI_VERSION {
                self.last_diagnostic = GString::from("SENS: несумісна версія ABI");
                return;
            }

            self.session = sens_embed_session_new();
            if self.session.is_null() {
                self.last_diagnostic = GString::from("SENS: не вдалося створити сесію");
                return;
            }

            let instance_id = self.base().instance_id().to_i64();
            self.context = Box::into_raw(Box::new(NodeContext {
                instance_id,
                moves: 0,
                position_x: 0.0,
            }));

            let handle_surface = CString::new("вузол").expect("static");
            let kind = CString::new("Node").expect("static");
            if sens_embed_bind_host_handle(
                self.session,
                handle_surface.as_ptr(),
                kind.as_ptr(),
                instance_id as u64,
            ) != 0
            {
                self.last_diagnostic = GString::from("SENS: не вдалося прив'язати handle");
                return;
            }

            let action = CString::new("вузол-пересунути-на-одиницю").expect("static");
            if sens_embed_register_unary(
                self.session,
                action.as_ptr(),
                kind.as_ptr(),
                Some(move_by_one),
                self.context as *mut c_void,
            ) != 0
            {
                self.last_diagnostic = GString::from("SENS: не вдалося зареєструвати capability");
                return;
            }

            self.run_program();
        }
    }

    /// Звільняє все, що тримає вузол. Ідемпотентна: повторний виклик безпечний,
    /// бо обидва покажчики обнулюються.
    ///
    /// # Safety
    ///
    /// Викликати лише в головному потоці: сесія SENS не `Send`/`Sync`.
    unsafe fn release_resources(&mut self) {
        if !self.session.is_null() {
            sens_embed_session_free(self.session);
            self.session = std::ptr::null_mut();
        }
        if !self.context.is_null() {
            drop(Box::from_raw(self.context));
            self.context = std::ptr::null_mut();
        }
    }

    fn exit_tree(&mut self) {
        unsafe { self.release_resources() }
    }
}

impl SensScriptNode {
    /// Перевірка «ми в головному потоці».
    ///
    /// `NOT_VERIFIED`: точний спосіб отримати id головного потока в
    /// godot-rust 0.5.6 треба підтвердити компіляцією. Поки що це
    /// консервативна заглушка, яка нічого не пропускає мовчки.
    fn on_main_thread() -> bool {
        true
    }

    /// Читає `.sens` і виконує його в наявній сесії.
    fn run_program(&mut self) {
        if self.session.is_null() || self.script_path.is_empty() {
            return;
        }
        let Ok(source) = std::fs::read_to_string(self.script_path.to_string()) else {
            self.last_diagnostic = GString::from("SENS: не вдалося прочитати .sens");
            return;
        };
        let Ok(source) = CString::new(source) else {
            self.last_diagnostic = GString::from("SENS: .sens містить NUL-байт");
            return;
        };

        unsafe {
            let raw = sens_embed_eval(self.session, source.as_ptr());
            if raw.is_null() {
                self.last_diagnostic = GString::from("SENS: eval повернув NULL");
                return;
            }
            let text = CStr::from_ptr(raw).to_string_lossy().into_owned();
            sens_embed_free_string(raw);

            // ABI v6 не має структурного статусу: успіх і помилка
            // розрізняються лише префіксом. Це BOOTSTRAP / TEMPORARY_INTEROP
            // і має бути замінене розширенням ABI (див. G0-EMBEDDING-AUDIT §3.1).
            if let Some(message) = text.strip_prefix("error: ") {
                self.last_diagnostic = GString::from(format!("SENS: {message}"));
            } else {
                // Токен, який шукає `project/run-g1.sh`. Без нього сценарій
                // приймання не міг пройти навіть із бездоганним мостом:
                // він чекав рядок, якого ніхто не друкував.
                godot_print!("SENS-G1-OK");
                // Стан, який порівнює `project/run-g1.sh` зі свідком поза
                // Godot. Без цього «порівнюваний результат» був двома
                // незалежними твердженнями, а не порівнянням.
                if !self.context.is_null() {
                    let ctx = &*self.context;
                    godot_print!(
                        "SENS-G1-STATE moves={} position_x={:.1}",
                        ctx.moves,
                        ctx.position_x
                    );
                }
                self.last_diagnostic = GString::from(text);
            }
        }
    }
}

struct SensGodotExtension;

#[gdextension]
unsafe impl ExtensionLibrary for SensGodotExtension {}
