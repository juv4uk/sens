// Прив'язки до kernel32.dll — машинна частина.
// ЗГЕНЕРОВАНО з lib/winapi/kernel32.yaml — не редагувати вручну.
//
// SENS-програма бачить лише кириличні назви з відповідного .sx.
// Цей файл — те, що виконує sens-win-host.

/// Один зовнішній виклик.
#[derive(Debug, Clone, Copy)]
pub struct WinApiBinding {
    /// Назва, яку бачить програма SENS.
    pub sens: &'static str,
    /// Імʼя функції в DLL.
    pub symbol: &'static str,
    /// Сигнатура в нотації C ABI.
    pub signature: &'static str,
    /// Звідки взято доказ.
    pub evidence: &'static str,
}

pub const DLL: &str = "kernel32.dll";
/// sha256 файлу, з якого взято rea:-докази. None — усі докази doc:.
pub const ARTIFACT_SHA256: Option<&str> = None;
/// Ідентифікатор прогону REA, щоб висновок можна було відтворити.
pub const REA_RUN: Option<&str> = None;

pub static BINDINGS: &[WinApiBinding] = &[
    WinApiBinding { sens: "тіки", symbol: "GetTickCount", signature: "() -> u32", evidence: "doc:sysinfoapi/nf-sysinfoapi-gettickcount" },
    WinApiBinding { sens: "тіки-64", symbol: "GetTickCount64", signature: "() -> u64", evidence: "doc:sysinfoapi/nf-sysinfoapi-gettickcount64" },
    WinApiBinding { sens: "система-сирі-дані", symbol: "GetSystemInfo", signature: "(ptr SystemInfo) -> void", evidence: "doc:sysinfoapi/nf-sysinfoapi-getsysteminfo" },
    WinApiBinding { sens: "память-стан", symbol: "GlobalMemoryStatusEx", signature: "(ptr MemoryStatusEx) -> i32", evidence: "doc:sysinfoapi/nf-sysinfoapi-globalmemorystatusex" },
    WinApiBinding { sens: "система-часи", symbol: "GetSystemTimes", signature: "(ptr FileTime, ptr FileTime, ptr FileTime) -> i32", evidence: "doc:sysinfoapi/nf-sysinfoapi-getsystemtimes" },
    WinApiBinding { sens: "спати", symbol: "Sleep", signature: "(u32) -> void", evidence: "doc:synchapi/nf-synchapi-sleep" },
];
