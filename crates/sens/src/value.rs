use crate::bignum::BigInt;
use crate::domain_numeric::DomainNumericComposition;
use crate::semantic_registry::LegacyRegistrySlot;
use crate::BinaryNumber;
use crate::DomainIdentity;
use crate::{CoreDomainIdentity, Environment, Exactness, Expr, Text7};
use std::{any::Any, cmp::Ordering, fmt, ops::Neg, rc::Rc, str::FromStr};

thread_local! {
    // Людська проєкція D1 (`так`/`ні`) діє для REPL і Display; машинний вивід
    // файлових режимів CLI друкує точне двійкове слово (рішення власника: проєкція
    // належить REPL, машинний вивід двійковий).
    static HUMAN_PROJECTION: std::cell::Cell<bool> = const { std::cell::Cell::new(true) };
}

/// Вмикає/вимикає людську проєкцію D1 у `Display` для поточного потоку;
/// повертає попереднє значення.
pub fn set_human_projection(enabled: bool) -> bool {
    HUMAN_PROJECTION.with(|flag| flag.replace(enabled))
}

#[doc(hidden)]
#[derive(Clone)]
pub struct OpaqueHostResource(Rc<dyn Any>);

impl OpaqueHostResource {
    fn new<T: Any>(resource: T) -> Self {
        Self(Rc::new(resource))
    }

    fn downcast_ref<T: Any>(&self) -> Option<&T> {
        self.0.downcast_ref()
    }
}

impl fmt::Debug for OpaqueHostResource {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str("#<opaque-host-resource>")
    }
}

/// A reduced exact fraction owned by the language runtime, backed by the
/// hand-rolled `BigInt` in `bignum.rs` — "exact" has no numeric ceiling
/// short of available memory. Rust does this low-level numeric algorithm,
/// the same way it already did the bounded `i64` version this replaced;
/// sens itself never grows an arithmetic primitive (see
/// docs/language-core.md). `denominator` is always positive and the
/// fraction always reduced — the invariant `from_big` maintains on every
/// construction path.
/// Skorochenyi tochnyi drib, yakym volodiie runtime movy, na osnovi vlasnoruch
/// napysanoho `BigInt` u `bignum.rs` — "tochnyi" ne maie chyslovoi steli,
/// okrim dostupnoi pamiati. Rust robyt tsei nyzkorivnevyi chyslovyi
/// alhorytm tak samo, yak uzhe robyv obmezhenu `i64`-versiiu, yaku tse zaminylo;
/// sama sens nikoly ne rozshyriuie aryfmetychnyi prymityv (dyv.
/// docs/language-core.md). `denominator` zavzhdy dodatnyi, a drib zavzhdy
/// skorochenyi — invariant, yakyi `from_big` pidtrymuie na kozhnomu shliakhu
/// pobudovy.
/// Ein gekürzter exakter Bruch im Besitz der Sprachlaufzeit, basierend auf
/// dem von Hand geschriebenen `BigInt` in `bignum.rs` — "exakt" hat keine
/// numerische Obergrenze außer dem verfügbaren Speicher. Rust erledigt
/// diesen Low-Level-Zahlenalgorithmus, genauso wie es bereits die
/// begrenzte `i64`-Version tat, die dies ersetzt; sens selbst erweitert
/// nie ein arithmetisches Primitiv (siehe docs/language-core.md).
/// `denominator` ist immer positiv und der Bruch immer gekürzt — die
/// Invariante, die `from_big` bei jedem Konstruktionspfad aufrechterhält.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Rational {
    numerator: BigInt,
    denominator: BigInt,
}

/// Why a decimal literal didn't become a `Rational` — a typed failure so the
/// reader never has to guess between "this isn't a number" and "this is a
/// number we refused to build." The distinction matters because the two are
/// observably different per S2/S3: the first is an ordinary symbol, the second
/// must be a *named* failure, never a silent relabeling of a valid literal.
/// Chomu desiatkovyi literal ne stav `Rational` — typizovanyi proval, shchob
/// reader nikoly ne vhaduvav mizh "tse ne chyslo" i "tse chyslo, yake my
/// vidmovylys buduvaty." Rozriznennia vazhlyve, bo tsi dva vypadky sposterezhu-
/// vano rizni za S2/S3: pershyi — zvychainyi symvol, druhyi — *nazvanyi*
/// proval, nikoly ne movchazne perekvalifikuvannia validnoho literala.
/// Warum ein Dezimal-Literal kein `Rational` wurde — ein typisierter Fehler,
/// damit der Reader nie raten muss zwischen "das ist keine Zahl" und "das ist
/// eine Zahl, die wir zu bauen abgelehnt haben." Die Unterscheidung zählt,
/// denn die beiden Fälle sind laut S2/S3 beobachtbar verschieden: ersteres ist
/// ein gewöhnliches Symbol, letzteres ein *benannter* Fehler, niemals eine
/// stille Umbenennung eines gültigen Literals.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum DecimalLiteralError {
    /// The token is not a well-formed decimal/exponential literal at all
    /// (`.`, `1e`, `1e+`, `1e-`, `1.2.3`, `1ee3`, `--0.5`) — the reader keeps
    /// the current behavior and treats it as an ordinary symbol.
    /// Token vzahali ne ye korektnym desiatkovym/eksponentsiinym literalom
    /// (`.`, `1e`, `1e+`, `1e-`, `1.2.3`, `1ee3`, `--0.5`) — reader zberihaie
    /// potochnu povedinku y traktuie yoho yak zvychainyi symvol.
    /// Das Token ist überhaupt kein wohlgeformtes Dezimal-/Exponential-Literal
    /// (`.`, `1e`, `1e+`, `1e-`, `1.2.3`, `1ee3`, `--0.5`) — der Reader behält
    /// das bisherige Verhalten bei und behandelt es als gewöhnliches Symbol.
    InvalidSyntax,
    /// The token is a syntactically valid decimal literal, but constructing it
    /// would exceed a parser resource limit (an exponent magnitude beyond the
    /// hardcoded ±10000 cap that bounds the `10^N` digit-string allocation).
    /// This is the S3-shaped case: the limit must fail *named* (`NumericOverflow`),
    /// never silently turn a valid numeric literal into an identifier.
    /// Token — syntaksychno korektnyi desiatkovyi literal, ale yoho pobudova
    /// perevyshchyla b resursnu mezhu parsera (velychyna eksponenty ponad
    /// zakladenu mezhu ±10000, yaka obmezhuie alokatsiiu tsyfrovoi riadky `10^N`).
    /// Tse vypadok formy S3: mezha musi provaliuvatys *nazvano* (`NumericOverflow`),
    /// nikoly ne peretvoriuvaty movchky validnyi chyslovyi literal na identyfikator.
    /// Das Token ist ein syntaktisch gültiges Dezimal-Literal, aber seine
    /// Konstruktion würde eine Parser-Ressourcengrenze überschreiten (eine
    /// Exponentengröße jenseits der hartkodierten ±10000-Grenze, die die
    /// Ziffernstring-Allokation von `10^N` begrenzt). Das ist der S3-Fall: Die
    /// Grenze muss *benannt* fehlschlagen (`NumericOverflow`), niemals ein
    /// gültiges numerisches Literal still in einen Bezeichner verwandeln.
    ResourceLimitExceeded,
}

impl PartialOrd for Rational {
    fn partial_cmp(&self, other: &Self) -> Option<Ordering> {
        Some(self.cmp(other))
    }
}

impl Neg for Rational {
    type Output = Self;
    fn neg(self) -> Self {
        Self {
            numerator: self.numerator.neg(),
            denominator: self.denominator,
        }
    }
}

impl Ord for Rational {
    fn cmp(&self, other: &Self) -> Ordering {
        // Denominators are always positive (see `from_big`), so comparing by
        // cross-multiplication is exact — no float involved, no rounding.
        // Znamennyky zavzhdy dodatni (dyv. `from_big`), tozh porivniannia
        // khrest-navkhrest tochne — bez float, bez okruhlennia.
        // Nenner sind immer positiv (siehe `from_big`), daher ist der
        // Vergleich per Kreuzmultiplikation exakt — kein Float, keine Rundung.
        self.numerator
            .mul(&other.denominator)
            .cmp(&other.numerator.mul(&self.denominator))
    }
}

/// R2 (owner-directed, 2026-09-02, follows R1 in commit d7f3118): bounds
/// the decimal digit-count `from_decimal_literal` will ever materialize
/// for a scientific-notation literal's `10^N` multiplier -- exponent
/// *magnitude* is the direct, exact proxy for that digit-count here (an
/// exponent of N means N digits), so bounding one bounds the other with
/// no separate size computation needed. Was ±100_000 -- itself never
/// exercised at the boundary in tests (see `parser.rs`'s
/// `decimal_literals_within_the_resource_limit_still_parse`) because
/// `10^100000`'s GCD reduction is minutes-long; the previous comment
/// there called that boundary value itself "an internal DoS-hedge, not
/// a contract fact" -- exactly the license this lowers it under. Chosen
/// empirically, not guessed: ±10_000 gives a measured worst-case parse of
/// ~0.08s (`crates/wsm-guard-core/examples/profile_reader_scaling.rs`,
/// this session's scratch tool) while staying a 10x margin above every
/// currently-tested legitimate literal (`1e1000`/`1e-1000`/`1.25e1000`/
/// `1.25e-1000`, still comfortably inside the bound). Small enough that,
/// unlike the old ±100_000, the exact boundary itself is now cheap
/// enough to exercise directly in a test.
const MAX_DECIMAL_LITERAL_EXPONENT_MAGNITUDE: i32 = 10_000;

/// Скільки бітів може мати число, **записане літералом** у джерелі.
///
/// Межа експоненти (10 000) обмежує запис, але не результат: `1e10000` — це
/// 7 байтів джерела й **~33 220 бітів** значення, тобто посилення ~570×. Сесія
/// з `with_numeric_bit_limit(4096)` такий літерал не бачила взагалі — ліміт
/// діяв лише на обчислені результати (`eval/arithmetic.rs:92`).
///
/// Тому літерал обмежений тим самим числом бітів, що й типовий ліміт
/// недовіреного сеансу. Це прибирає посилення, не змінюючи синтаксису.
const MAX_DECIMAL_LITERAL_BITS: usize = 4096;

/// Private numeric-token separator, using the ASCII SYN control codepoint
/// (W7 coordinate 0010110) as an unambiguous shared internal marker.
pub(crate) const NUMERIC_EXPONENT_SEPARATOR: char = '\u{0016}';

impl Rational {
    pub fn new(numerator: i64, denominator: i64) -> Option<Self> {
        Self::from_big(BigInt::from_i64(numerator), BigInt::from_i64(denominator))
    }

    /// Parses a `numerator/denominator` literal directly as arbitrary-precision
    /// integers, for source tokens too large for `i64` (see `parser.rs`).
    /// Parsyt literal `chyselnyk/znamennyk` napriamu yak tsili dovilnoi
    /// tochnosti, dlia tokeniv kodu, zavelykykh dlia `i64` (dyv. `parser.rs`).
    /// Parst ein `Zähler/Nenner`-Literal direkt als beliebig genaue Ganzzahlen,
    /// für Quelltoken, die zu groß für `i64` sind (siehe `parser.rs`).
    pub fn from_literal(numerator: &str, denominator: &str) -> Option<Self> {
        let numerator = BigInt::from_str(numerator).ok()?;
        let denominator = BigInt::from_str(denominator).ok()?;
        Self::from_big(numerator, denominator)
    }

    /// Parses a decimal literal (like `0.5`, `3.14`, `1e-3`) directly into an exact
    /// arbitrary-precision `Rational`, preserving the full mathematical value
    /// without relying on intermediate floating-point approximations.
    ///
    /// Returns a typed error instead of an untyped `None` so the reader can tell
    /// apart two genuinely different outcomes (see `DecimalLiteralError`): text
    /// that is not a decimal literal at all, versus a syntactically valid literal
    /// the parser refused to build for a resource reason. The second must never
    /// silently degrade into an ordinary symbol (S3) — that would turn a valid
    /// numeric literal into an identifier only because of an internal limit.
    pub fn from_decimal_literal(text: &str) -> Result<Self, DecimalLiteralError> {
        // The numeric lexer maps surface spellings (`e`/`е`) to the shared
        // D7 SYN control coordinate. This sentinel is private to numeric
        // parsing; quoted D7 text remains unchanged.
        let text = text
            .to_lowercase()
            .chars()
            .map(|character| match character {
                'е' | 'e' => NUMERIC_EXPONENT_SEPARATOR,
                other => other,
            })
            .collect::<String>();
        let (base_str, exp_str) = if let Some((b, e)) = text.split_once(NUMERIC_EXPONENT_SEPARATOR)
        {
            (b, Some(e))
        } else {
            (text.as_str(), None)
        };

        if base_str.matches('.').count() > 1 {
            return Err(DecimalLiteralError::InvalidSyntax);
        }

        let scientific_exp: i32 = if let Some(e) = exp_str {
            let digits = e.strip_prefix(['+', '-']).unwrap_or(e);
            if digits.is_empty() || !digits.chars().all(|c| c.is_ascii_digit()) {
                return Err(DecimalLiteralError::InvalidSyntax);
            }
            e.parse()
                .map_err(|_| DecimalLiteralError::ResourceLimitExceeded)?
        } else {
            0
        };

        let (mantissa_str, decimal_exp) =
            if let Some((int_part, frac_part)) = base_str.split_once('.') {
                let decimal_exp = frac_part.len() as i32;
                let mut m = String::with_capacity(int_part.len() + frac_part.len());
                m.push_str(int_part);
                m.push_str(frac_part);
                (m, decimal_exp)
            } else {
                (base_str.to_string(), 0)
            };

        if mantissa_str.is_empty() || mantissa_str == "-" || mantissa_str == "+" {
            return Err(DecimalLiteralError::InvalidSyntax);
        }

        let mantissa =
            BigInt::from_str(&mantissa_str).map_err(|_| DecimalLiteralError::InvalidSyntax)?;
        let total_exp = scientific_exp
            .checked_sub(decimal_exp)
            .ok_or(DecimalLiteralError::ResourceLimitExceeded)?;

        if !(-MAX_DECIMAL_LITERAL_EXPONENT_MAGNITUDE..=MAX_DECIMAL_LITERAL_EXPONENT_MAGNITUDE)
            .contains(&total_exp)
        {
            return Err(DecimalLiteralError::ResourceLimitExceeded);
        }

        let abs_exp = total_exp.unsigned_abs() as usize;
        let mut multiplier_str = String::with_capacity(abs_exp + 1);
        multiplier_str.push('1');
        multiplier_str.extend(std::iter::repeat_n('0', abs_exp));

        let power_of_10 =
            BigInt::from_str(&multiplier_str).map_err(|_| DecimalLiteralError::InvalidSyntax)?;

        let built = if total_exp >= 0 {
            Self::from_big(mantissa.mul(&power_of_10), BigInt::from_i64(1))
                .ok_or(DecimalLiteralError::InvalidSyntax)?
        } else {
            Self::from_big(mantissa, power_of_10).ok_or(DecimalLiteralError::InvalidSyntax)?
        };
        // Літерал не може бути ширшим за типовий ліміт недовіреного сеансу:
        // інакше `1e10000` (7 байтів джерела) дає ~33 220 бітів значення.
        if built.bit_length() > MAX_DECIMAL_LITERAL_BITS {
            return Err(DecimalLiteralError::ResourceLimitExceeded);
        }
        Ok(built)
    }

    fn from_big(numerator: BigInt, denominator: BigInt) -> Option<Self> {
        if denominator.is_zero() {
            return None;
        }
        let (numerator, denominator) = if denominator.is_negative() {
            (numerator.neg(), denominator.neg())
        } else {
            (numerator, denominator)
        };
        let divisor = numerator.gcd(&denominator);
        if divisor.is_zero() {
            // Only when numerator is also zero (gcd(0, d) = d otherwise);
            // 0/d reduces to the canonical 0/1 without a division step.
            return Some(Self {
                numerator: BigInt::zero(),
                denominator: BigInt::from_i64(1),
            });
        }
        let (numerator, _) = numerator.div_rem(&divisor)?;
        let (denominator, _) = denominator.div_rem(&divisor)?;
        Some(Self {
            numerator,
            denominator,
        })
    }

    pub fn integer(value: i64) -> Self {
        Self {
            numerator: BigInt::from_i64(value),
            denominator: BigInt::from_i64(1),
        }
    }

    /// The wider of numerator/denominator bit width — see `BigInt::bit_length`
    /// for why this exists (an opt-in resource-limit check, not ordinary use).
    /// Shyrsha z dvokh velychyn chyselnyka/znamennyka v bitakh — dyv.
    /// `BigInt::bit_length`, chomu tse isnuie (optsiina perevirka obmezhennia
    /// resursu, ne zvychaine vykorystannia).
    pub fn bit_length(&self) -> usize {
        self.numerator
            .bit_length()
            .max(self.denominator.bit_length())
    }

    pub fn checked_div(self, divisor: Self) -> Option<Self> {
        if divisor.numerator.is_zero() {
            return None;
        }
        Self::from_big(
            self.numerator.mul(&divisor.denominator),
            self.denominator.mul(&divisor.numerator),
        )
    }

    pub fn checked_add(self, other: Self) -> Option<Self> {
        let numerator = self
            .numerator
            .mul(&other.denominator)
            .add(&other.numerator.mul(&self.denominator));
        Self::from_big(numerator, self.denominator.mul(&other.denominator))
    }

    pub fn checked_sub(self, other: Self) -> Option<Self> {
        let numerator = self
            .numerator
            .mul(&other.denominator)
            .sub(&other.numerator.mul(&self.denominator));
        Self::from_big(numerator, self.denominator.mul(&other.denominator))
    }

    pub fn checked_mul(self, other: Self) -> Option<Self> {
        Self::from_big(
            self.numerator.mul(&other.numerator),
            self.denominator.mul(&other.denominator),
        )
    }

    pub fn checked_neg(self) -> Option<Self> {
        Some(Self {
            numerator: self.numerator.neg(),
            denominator: self.denominator,
        })
    }

    pub fn as_f64(&self) -> f64 {
        self.numerator.to_f64() / self.denominator.to_f64()
    }

    pub fn is_integer(&self) -> bool {
        self.denominator.to_i64() == Some(1)
    }

    /// `Some(n)` only if this exact value is a whole number *and* representable
    /// as an `i64` within `f64`'s 2^53 exact-integer range — the one case
    /// `crates/sens/src/eval/arithmetic.rs`'s `exact_value` may cosmetically
    /// print through `Value::Number` instead of `Value::Rational` without ever
    /// losing precision doing so. Anything bigger stays `Value::Rational` (see
    /// `Display`, which omits `/1` for whole numbers) rather than risk exactly
    /// the silent-approximation the exact-number principle forbids.
    /// `Some(n)`, lyshe yakshcho tse tsile znachennia *i* vlazyt v `i64` v mezhakh
    /// 2^53-diapazonu tochnykh tsilykh `f64` — yedynyi vypadok, koly `exact_value`
    /// u `crates/sens/src/eval/arithmetic.rs` mozhe kosmetychno drukuvaty
    /// cherez `Value::Number` zamist `Value::Rational`, ne vtrachaiuchy tochnist.
    /// Use bilshe lyshaietsia `Value::Rational` (dyv. `Display`, shcho propuskaie
    /// `/1` dlia tsilykh chysel), a ne ryzykuie same tym tykhym nablyzhenniam, yake
    /// zaboroniaie pryntsyp tochnykh chysel.
    /// `Some(n)` nur, wenn dieser exakte Wert eine ganze Zahl ist *und* als
    /// `i64` innerhalb von `f64`s 2^53-Bereich exakter Ganzzahlen darstellbar
    /// — der eine Fall, in dem `exact_value` in
    /// `crates/sens/src/eval/arithmetic.rs` kosmetisch über `Value::Number`
    /// statt `Value::Rational` drucken darf, ohne dabei Genauigkeit zu
    /// verlieren. Alles Größere bleibt `Value::Rational` (siehe `Display`,
    /// das `/1` bei Ganzzahlen weglässt), statt genau die stille Approximation
    /// zu riskieren, die das Prinzip exakter Zahlen verbietet.
    pub fn as_precise_i64(&self) -> Option<i64> {
        if !self.is_integer() {
            return None;
        }
        const MAX_EXACT: i64 = 1 << 53;
        let value = self.numerator.to_i64()?;
        (-MAX_EXACT..=MAX_EXACT).contains(&value).then_some(value)
    }

    /// FASL support: numerator+denominator limb encoding.
    pub(crate) fn write_fasl(&self, out: &mut Vec<u8>) {
        self.numerator.write_fasl(out);
        self.denominator.write_fasl(out);
    }

    /// FASL inverse of `write_fasl`; None on corruption.
    pub(crate) fn read_fasl(bytes: &[u8], pos: &mut usize) -> Option<Self> {
        let numerator = BigInt::read_fasl(bytes, pos)?;
        let denominator = BigInt::read_fasl(bytes, pos)?;
        Self::from_big(numerator, denominator)
    }

    pub fn is_negative(&self) -> bool {
        self.numerator.is_negative()
    }

    /// Build an exact rational from explicit base-2 canonical wire parts.
    /// The tagged wire grammar selects this path; bare source numerals never do.
    pub(crate) fn from_binary_wire_parts(numerator: &str, denominator: &str) -> Option<Self> {
        let numerator = BigInt::from_binary_str(numerator).ok()?;
        let denominator = BigInt::from_binary_str(denominator).ok()?;
        Self::from_big(numerator, denominator)
    }

    /// Exact reduced binary numerator/denominator parts without any textual
    /// transport tag. Canonical binary framing consumes these values directly;
    /// `#q2:` is only the transitional reader-safe textual projection.
    pub(crate) fn binary_parts(&self) -> (String, String) {
        (
            self.numerator.to_binary_string(),
            self.denominator.to_binary_string(),
        )
    }

    /// Reader-safe canonical wire token. The #q2: tag keeps numeric values
    /// outside the exact eight-bit SENS function-token space even when the
    /// magnitude itself happens to have eight bits.
    pub(crate) fn to_binary_wire_token(&self) -> String {
        let (numerator, denominator) = self.binary_parts();
        format!("#q2:{numerator}/{denominator}")
    }
}

impl fmt::Display for Rational {
    fn fmt(&self, formatter: &mut fmt::Formatter<'_>) -> fmt::Result {
        if self.is_integer() {
            write!(formatter, "{}", self.numerator)
        } else {
            write!(formatter, "{}/{}", self.numerator, self.denominator)
        }
    }
}

/// A closure keeps executable forms together with their lexical environment.
/// Zamykannia zberihaie vykonuvani formy razom iz yikhnim leksychnym seredovyshchem.
/// Eine Closure bewahrt ausführbare Formen zusammen mit ihrer lexikalischen Umgebung auf.
#[derive(Clone, Debug)]
pub struct Closure {
    pub(crate) parameters: Vec<Rc<str>>,
    /// The dotted-list/bare-symbol rest parameter, if any — bound to a list
    /// of every argument past `parameters.len()`. `None` means the closure
    /// takes exactly `parameters.len()` arguments, no more.
    /// Variatyvnyi parametr (dotted-list/holyi symvol), yakshcho ye — zviazuietsia
    /// zi spyskom usikh arhumentiv ponad `parameters.len()`. `None` oznachaie,
    /// shcho zamykannia pryimaie tochno `parameters.len()` arhumentiv, ne bilshe.
    /// Der variadische Rest-Parameter (Dotted-List/nacktes Symbol), falls
    /// vorhanden — gebunden an eine Liste aller Argumente über
    /// `parameters.len()` hinaus. `None` bedeutet, die Closure nimmt genau
    /// `parameters.len()` Argumente, nicht mehr.
    pub(crate) rest: Option<Rc<str>>,
    pub(crate) body: Rc<[Expr]>,
    pub(crate) environment: Environment,
    /// Імена слотів кадру виклику: параметри, потім rest.
    pub(crate) slot_names: Rc<[Rc<str>]>,
    /// Тіло не може додати нове ім'я в кадр виклику (див. `Frame::pure`).
    pub(crate) pure: bool,
    /// Тіло з параметрами за номером слота і епоха розв'язання, для якої воно
    /// дійсне; нова епоха (новий макрос чи можливість хоста) — назад до `body`.
    pub(crate) resolved: Option<(Rc<[Expr]>, u64)>,
}

pub type BuiltinFunction =
    Rc<dyn Fn(&[Value], &crate::Environment, crate::Span) -> Result<Value, crate::LanguageError>>;

/// A primitive operation as a first-class value. Contract 2.1 introduced
/// callable builtin values; Contract 6.0 keeps that value-level property while
/// reserving Canon 0+7 *names*. A Canon callable can still be passed as a value,
/// but its registered EN/UK/SA/symbolic spellings cannot be rebound. Non-Canon
/// builtins remain ordinary lexical values. Arguments arrive pre-evaluated;
/// special forms never become Builtins (they are syntax, not values).
/// Prymityv yak pershoklasne znachennia. Kontrakt 6.0 ne zaboraie peredavaty
/// Canon-callable yak znachennia; vin rezervuie lyshe kanonichni imena vid
/// perevyznachennia. Ne-Canon builtiny zalyshaiutsia zvychainymy lexical values.
pub struct Builtin {
    pub name: &'static str,
    pub func: BuiltinFunction,
}

/// Immutable contiguous numeric storage for portable bulk-compute lowering.
#[derive(Clone, Debug)]
pub enum NumericBuffer {
    I32(std::sync::Arc<[i32]>),
    F32(std::sync::Arc<[f32]>),
}

impl PartialEq for NumericBuffer {
    fn eq(&self, other: &Self) -> bool {
        match (self, other) {
            (Self::I32(left), Self::I32(right)) => left == right,
            (Self::F32(left), Self::F32(right)) => {
                left.len() == right.len()
                    && left
                        .iter()
                        .zip(right.iter())
                        .all(|(left, right)| left.to_bits() == right.to_bits())
            }
            _ => false,
        }
    }
}

impl std::fmt::Debug for Builtin {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "#<builtin {}>", self.name)
    }
}

/// One cons cell: the head and tail live in a single heap block, so a
/// `Value::Pair` costs one allocation rather than two.
/// Odna kons-komirka: holova i khvist lezhat v odnomu heap-blotsi, tozh
/// `Value::Pair` koshtuie odnu alokatsiiu, a ne dvi.
#[derive(Clone, Debug)]
pub struct PairNode {
    pub head: Value,
    pub tail: Value,
}

/// Runtime data is independent of the parser and any host representation.
/// Dani vykonannia ne zalezhat vid parsera ta predstavlennia u khost-systemi.
/// Laufzeitdaten sind unabhängig vom Parser und von jeder Host-Darstellung.
#[derive(Clone, Debug)]
pub enum Value {
    Nil,
    Bool(bool),
    Number(f64, Exactness),
    /// Точне раціональне число. **У купі навмисно:** вбудований `Rational`
    /// резервував би місце під два `BigInt` у кожному `Value`, навіть для
    /// `Nil`. `Box` тримає цей payload поза enum; загальний розмір `Value`
    /// також визначається іншими inline-носіями й окремо перевіряється в
    /// `safety_cost_baseline.rs`. Точність не змінюється.
    Rational(Box<Rational>),
    /// Legacy unqualified Number or explicit exact-width signed D24+ integer.
    /// Те саме, що `Rational`: у купі, щоб не роздувати `Value`.
    BinaryNumber(Box<BinaryNumber>),
    /// Exact fraction composition over an existing D24+ domain; integer
    /// operands themselves use signed Dn words, not a NEG wrapper.
    /// Те саме, що `Rational`: у купі, щоб не роздувати `Value`.
    NumericComposition(Box<DomainNumericComposition>),
    /// Historical W8 compatibility slot, not a canonical semantic identity.
    ///
    /// A slot is useful only at a migration/transport seam. It cannot be
    /// promoted to D8 by payload equality; current semantic identity is carried
    /// exclusively by the exact-width `DomainIdentity` variant.
    Sid(LegacyRegistrySlot),
    /// Canonical domain-qualified Core identity.
    DomainIdentity(DomainIdentity),
    String(Rc<str>),
    /// Canonical SENS text: an exact UPC-7 cell stream. Never a human
    /// spelling, never Unicode/UTF-8, never a selected layout. Human layout
    /// projection lives at the reader/boundary layer.
    Text7(Text7),
    Symbol(Rc<str>),
    Pair(Rc<PairNode>),
    Closure(Rc<Closure>),
    Macro(Rc<Closure>),
    /// Legacy host implementation closure as a first-class value. This is an
    /// implementation projection, never the language identity key.
    Builtin(std::rc::Rc<Builtin>),
    /// Opaque value supplied by an embedding host. Source syntax cannot
    /// construct this variant, so a Lisp program may retain and pass a handle
    /// but cannot forge a host token.
    HostHandle {
        kind: Rc<str>,
        token: u64,
        resource: OpaqueHostResource,
    },
    /// Persistent vector: O(1) indexed access for numeric workloads
    /// Незмінний вектор. **Без `RefCell` навмисно:** `RefCell` дозволяв
    /// покласти вектор у нього самого, і це був ЄДИНИЙ шлях до циклу в
    /// моделі значень. Без внутрішньої мутабельності цикл неможливий —
    /// витік закрито без GC і без `Weak`.
    Vector(std::rc::Rc<Vec<Value>>),
    /// Fixed-width immutable numeric data. Unlike `Vector`, this is
    /// homogeneous, contiguous, and has no mutating language operation.
    NumericBuffer(NumericBuffer),
}

impl PartialEq for Value {
    fn eq(&self, other: &Self) -> bool {
        match (self, other) {
            (Value::Nil, Value::Nil) => true,
            (Value::Bool(left), Value::Bool(right)) => left == right,
            // Exactness is part of a number's identity (PLAN.md item 10, Path
            // A): (eq 3 3.0) is () because these are different values in the
            // model, even though (= 3 3.0) is t (same magnitude). See `=` in
            // arithmetic.rs for the magnitude-only comparison.
            // Exactness — chastyna identychnosti chysla (PLAN.md, punkt 10,
            // shliakh A): (eq 3 3.0) daie (), bo tse rizni znachennia v modeli,
            // khocha (= 3 3.0) daie t (ta sama velychyna). Dyv. `=` v
            // arithmetic.rs dlia porivniannia lyshe za velychynoiu.
            (Value::Number(left, left_exactness), Value::Number(right, right_exactness)) => {
                left == right && left_exactness == right_exactness
            }
            (Value::Rational(left), Value::Rational(right)) => left == right,
            (Value::BinaryNumber(left), Value::BinaryNumber(right)) => left == right,
            (Value::NumericComposition(left), Value::NumericComposition(right)) => left == right,
            (Value::Sid(left), Value::Sid(right)) => left == right,
            (Value::DomainIdentity(left), Value::DomainIdentity(right)) => left == right,
            (Value::String(left), Value::String(right)) => left == right,
            (Value::Symbol(left), Value::Symbol(right)) => left == right,
            (Value::Pair(left), Value::Pair(right)) => {
                if Rc::ptr_eq(left, right) {
                    return true;
                }
                // A long Lisp list is a tail-linked chain: recursive Value
                // equality would consume one call frame per CONS cell.
                // Match the same structural law using a bounded work stack.
                // Visit the head before the tail to keep proper-list stacks
                // small; sharing is an identity-preserving fast path.
                let mut pending = vec![(&left.tail, &right.tail), (&left.head, &right.head)];
                while let Some((a, b)) = pending.pop() {
                    match (a, b) {
                        (Value::Pair(a), Value::Pair(b)) => {
                            if !Rc::ptr_eq(a, b) {
                                pending.push((&a.tail, &b.tail));
                                pending.push((&a.head, &b.head));
                            }
                        }
                        (a, b) if a == b => {}
                        _ => return false,
                    }
                }
                true
            }
            // Vectors compare structurally, element by element — same rule
            // as Pair chains. Identity would make `(eq (vector 1) (vector 1))`
            // false while `(eq '(1) '(1))` is also false for Pairs... but the
            // docstring positions vectors as *values* for numeric workloads,
            // so structural equality is the consistent choice.
            (Value::Vector(left), Value::Vector(right)) => {
                left.len() == right.len() && left.iter().zip(right.iter()).all(|(l, r)| l == r)
            }
            (Value::NumericBuffer(left), Value::NumericBuffer(right)) => left == right,
            (
                Value::HostHandle {
                    kind: left_kind,
                    token: left_token,
                    ..
                },
                Value::HostHandle {
                    kind: right_kind,
                    token: right_token,
                    ..
                },
            ) => left_kind == right_kind && left_token == right_token,
            // Functions have identity: two separately created closures are not equal.
            // Funktsii maiut identychnist: dva okremo stvoreni zamykannia ne ye rivnymy.
            // Funktionen besitzen Identität: Zwei getrennt erzeugte Closures sind nicht gleich.
            (Value::Closure(left), Value::Closure(right)) => Rc::ptr_eq(left, right),
            (Value::Macro(left), Value::Macro(right)) => Rc::ptr_eq(left, right),
            // Text identity is exact cell-stream equality.
            (Value::Text7(left), Value::Text7(right)) => left == right,
            _ => false,
        }
    }
}

impl Value {
    /// Creates an embedding-owned opaque handle. Only a host integration can
    /// construct it; the reader deliberately has no corresponding syntax.
    pub fn host_handle(kind: impl Into<Rc<str>>, token: u64) -> Self {
        Self::host_resource(kind, token, ())
    }

    /// Creates an opaque handle that keeps a host-owned resource alive.
    ///
    /// The core can retain, clone, compare, and display this handle, but only
    /// the host that knows `T` can downcast the resource to use it.
    pub fn host_resource<T: Any>(kind: impl Into<Rc<str>>, token: u64, resource: T) -> Self {
        Self::HostHandle {
            kind: kind.into(),
            token,
            resource: OpaqueHostResource::new(resource),
        }
    }

    /// Returns the embedding-owned identity of an opaque handle.
    pub fn as_host_handle(&self) -> Option<(&str, u64)> {
        match self {
            Self::HostHandle { kind, token, .. } => Some((kind, *token)),
            _ => None,
        }
    }

    /// Borrows a host resource only when both its opaque kind and concrete type
    /// match. SENS source cannot construct or inspect host resources.
    pub fn as_host_resource<T: Any>(&self, kind: &str) -> Option<&T> {
        match self {
            Self::HostHandle {
                kind: actual_kind,
                resource,
                ..
            } if actual_kind.as_ref() == kind => resource.downcast_ref(),
            _ => None,
        }
    }

    /// Returns the explicit exact-width domain identity carried by this value.
    ///
    /// A historical W8/CoreDomainIdentity carrier is not a D8 value and MUST NOT be
    /// converted to one by matching its packed byte. Only the ratified
    /// DomainIdentity variant can pass this boundary.
    /// Вісім бітів без домену не дають виконуваної тотожності D8.
    pub fn as_domain_identity(&self) -> Option<DomainIdentity> {
        match self {
            Self::DomainIdentity(identity) => Some(*identity),
            _ => None,
        }
    }

    /// Build the canonical exact D1 predicate result from one host decision.
    ///
    /// The host `bool` exists only at this mechanism boundary. Language identity
    /// is the resulting `DomainIdentity::D1(PredicateBit)`, never the host value.
    pub fn predicate_bit(holds: bool) -> Self {
        let word = crate::Bit1::new(u8::from(holds))
            .expect("a host boolean always fits the exact one-bit carrier");
        Self::DomainIdentity(DomainIdentity::D1(crate::PredicateBit::from_word(word)))
    }

    /// Observe an exact D1 predicate result for host-side control mechanics.
    ///
    /// Number 0/1, host Bool, NIL, symbols, and every non-D1 domain are rejected.
    pub fn as_predicate_bit(&self) -> Option<bool> {
        match self {
            Self::DomainIdentity(DomainIdentity::D1(bit)) => Some(bit.word().packed_bits() == 1),
            _ => None,
        }
    }

    /// Explicit callable/Core-operation projection.
    ///
    /// D1/D2/D7 return None; D8 returns a Core identity only as a coordinate,
    /// and execution still requires a separately admitted law.
    pub fn as_core_domain_identity(&self) -> Option<CoreDomainIdentity> {
        self.as_domain_identity()
            .and_then(DomainIdentity::core_operation)
    }

    /// Builds one host-provided callable value without adding a new evaluator
    /// form.  The host chooses only the mechanism behind a binding; Lisp still
    /// decides whether and when to call the value through ordinary evaluation.
    ///
    /// The diagnostic name is intentionally generic.  The environment binding
    /// owns the user-visible surface spelling, whose authority stays with the
    /// embedding contract rather than with this core representation.
    pub fn host_function(function: BuiltinFunction) -> Self {
        Self::Builtin(std::rc::Rc::new(Builtin {
            name: "host-capability",
            func: function,
        }))
    }

    pub fn vector(values: impl IntoIterator<Item = Value>) -> Self {
        Self::Vector(std::rc::Rc::new(values.into_iter().collect()))
    }

    pub fn list(values: impl IntoIterator<Item = Value>) -> Self {
        values
            .into_iter()
            .collect::<Vec<_>>()
            .into_iter()
            .rev()
            .fold(Value::Nil, |tail, head| {
                Value::Pair(Rc::new(PairNode { head, tail }))
            })
    }

    pub fn is_atom(&self) -> bool {
        !matches!(self, Value::Pair(_))
    }
}

impl fmt::Display for Value {
    fn fmt(&self, formatter: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(formatter, "{}", render(self, true))
    }
}

impl Value {
    /// The `princ`/`display` half of the classic Lisp print-function pair
    /// (Common Lisp `princ`, Scheme `display`): human-facing output, no
    /// quotes or escapes around strings — as opposed to `Display`/`to_string`
    /// above, which is the `prin1`/`write` half (re-readable by `read`,
    /// strings quoted and escaped). Neither replaces the other; `print`
    /// (this crate's primitive, backed by `Display`) needs to round-trip
    /// through `read`, so it keeps quoting — `princ` exists for output
    /// that's meant to be read by a person or reassembled as raw text
    /// (e.g. a tool that emits new .my source), never re-parsed as data.
    /// «princ»/«display»-polovyna klasychnoi Lisp-pary funktsii druku
    /// (Common Lisp `princ`, Scheme `display`): vyvid dlia liudyny, bez
    /// lapok i ekranuvannia navkolo riadkiv — na vidminu vid `Display`/
    /// `to_string` vyshche, shcho ye «prin1»/«write»-polovynoiu (chytaietsia nazad
    /// cherez `read`, riadky v lapkakh i ekranovani). Zhodna ne zaminiuie inshu;
    /// `print` (prymityv tsoho kreita, na osnovi `Display`) maie korektno
    /// chytatys nazad cherez `read`, tozh zberihaie lapky — `princ` isnuie dlia
    /// vyvodu, pryznachenoho liudyni chy povtornomu skladanniu yak syryi tekst
    /// (napr. instrument, shcho vydaie novyi `.my`-syrtsevyi kod), nikoly ne
    /// dlia povtornoho parsynhu yak danykh.
    pub fn to_princ_string(&self) -> String {
        render(self, false)
    }

    /// Deterministic machine wire representation used by write-to-string.
    /// Human presentation deliberately remains on the existing rational view.
    pub fn to_canonical_wire_string(&self) -> String {
        render_canonical_wire(self)
    }
}

/// Shared by `Display` (`quote_strings: true`, escaped — `prin1`/`write`
/// semantics) and `Value::to_princ_string` (`quote_strings: false`, raw —
/// `princ`/`display` semantics). One recursive walk, one flag, so the two
/// output modes can never silently diverge on anything but string handling.
/// Spilne dlia `Display` (`quote_strings: true`, z ekranuvanniam —
/// semantyka `prin1`/`write`) i `Value::to_princ_string` (`quote_strings:
/// false`, syryi vyvid — semantyka `princ`/`display`). Odyn rekursyvnyi
/// obkhid, odyn praporets, tozh dva rezhymy vyvodu ne mozhut movchky roziitys
/// u chomus, krim obrobky riadkiv.
/// Межа глибини відображення.
///
/// Спина списку обходиться циклом, але **голова** кожного елемента входить
/// рекурсивно, тож вартість росте з **глибиною вкладеності**, а не з довжиною.
/// `x ← (list x)` × 17 дає глибину 131 072 за 17 кроків оцінювача — і друк
/// такого значення переповнює стек, бо `render` повертає `String`, а не `Result`.
///
/// Тому замість abort — видимий маркер. 4096 збігається з межами декодера
/// канонічного артефакту й структури читача: легітимні дані друкуються повністю.
const MAX_RENDER_DEPTH: usize = 4096;

fn render(value: &Value, quote_strings: bool) -> String {
    render_at(value, quote_strings, 0)
}

fn render_at(value: &Value, quote_strings: bool, depth: usize) -> String {
    if depth > MAX_RENDER_DEPTH {
        return "#<depth-limit>".to_string();
    }
    match value {
        Value::Builtin(builtin) => format!("#<builtin {}>", builtin.name),
        Value::HostHandle { kind, .. } => match kind.as_ref() {
            "tcp-connection" => "<tcp-connection>".to_string(),
            "tcp-listener" => "<tcp-listener>".to_string(),
            _ => format!("#<host-handle {kind}>"),
        },
        Value::Vector(v) => {
            let items: Vec<String> = v
                .iter()
                .map(|x| render_at(x, quote_strings, depth + 1))
                .collect();
            format!("#({})", items.join(" "))
        }
        Value::NumericBuffer(NumericBuffer::I32(values)) => {
            let items = values.iter().map(i32::to_string).collect::<Vec<_>>();
            format!("#i32({})", items.join(" "))
        }
        Value::NumericBuffer(NumericBuffer::F32(values)) => {
            let items = values
                .iter()
                .map(|number| {
                    if number.fract() == 0.0 {
                        format!("{number:.1}")
                    } else {
                        number.to_string()
                    }
                })
                .collect::<Vec<_>>();
            format!("#f32({})", items.join(" "))
        }
        Value::Nil => "()".to_string(),
        Value::Bool(true) => "t".to_string(),
        Value::Bool(false) => "()".to_string(),
        Value::Number(number, Exactness::Exact) => number.to_string(),
        // Rust's `{}` for f64 prints a whole number like 3.0 as "3", which
        // would silently erase the written-with-a-decimal-point intent this
        // whole redesign exists to preserve — force at least one decimal
        // digit so an inexact number always prints as inexact.
        // Rust's `{}` dlia f64 drukuie tsile chyslo na kshtalt 3.0 yak "3", shcho
        // movchky sterlo b same toi namir "napysano z krapkoiu", zarady
        // yakoho isnuie ves tsei redyzain — prymusovo drukuvaty shchonaimenshe
        // odnu desiatkovu tsyfru, shchob netochne chyslo zavzhdy drukuvalos yak
        // netochne.
        Value::Number(number, Exactness::Inexact) => {
            if number.fract() == 0.0 && number.is_finite() {
                format!("{number:.1}")
            } else {
                number.to_string()
            }
        }
        Value::Rational(number) => number.to_string(),
        // Human presentation remains ordinary decimal; canonical machine identity stays bits.
        Value::BinaryNumber(number) => number.to_decimal_string(),
        Value::NumericComposition(composite) => {
            let (negative, numerator, denominator) = composite.as_parts();
            let prefix = if negative { "-" } else { "" };
            match denominator {
                Some(d) => format!(
                    "{prefix}{}/{}",
                    numerator.to_unsigned_decimal_string(),
                    d.to_unsigned_decimal_string()
                ),
                None => format!("-{}", numerator.to_unsigned_decimal_string()),
            }
        }
        Value::Sid(sid) => sid.to_string(),
        // Human projection: an identity with a ratified `uk` surface shows as
        // that name — D1:1 as `так`, D1:0 as `ні`, D7:1000001 as `A` — because
        // a reader expects words, not a bit pattern. The exact bit word stays
        // the fallback for any identity without a surface name, so no
        // coordinate is lost: this is display only and never feeds back into
        // identity, equality or callability. The trit route reads packed bits
        // numerically and is untouched.
        Value::DomainIdentity(identity) => {
            if HUMAN_PROJECTION.with(|flag| flag.get()) {
                crate::semantic_registry::surface_for_domain_identity(*identity, "uk")
                    .map_or_else(|| identity.to_string(), |name| name.to_owned())
            } else {
                identity.to_string()
            }
        }
        Value::String(text) => {
            if quote_strings {
                let mut escaped = String::with_capacity(text.len() + 2);
                escaped.push('"');
                for ch in text.chars() {
                    match ch {
                        '"' => escaped.push_str("\\\""),
                        '\\' => escaped.push_str("\\\\"),
                        '\n' => escaped.push_str("\\n"),
                        '\t' => escaped.push_str("\\t"),
                        other => escaped.push(other),
                    }
                }
                escaped.push('"');
                escaped
            } else {
                text.to_string()
            }
        }
        // No layout is known at the Value level, so the human view shows the
        // exact cells rather than inventing a Unicode spelling.
        Value::Text7(text) => text.to_canonical_wire_token(),
        Value::Symbol(symbol) => symbol.to_string(),
        Value::Pair(_) => render_pair_at(value, quote_strings, depth),
        Value::Closure(_) => "<lambda>".to_string(),
        Value::Macro(_) => "<macro>".to_string(),
    }
}

fn render_canonical_wire(value: &Value) -> String {
    match value {
        Value::Number(number, Exactness::Exact) if number.is_finite() && number.fract() == 0.0 => {
            Rational::integer(*number as i64).to_binary_wire_token()
        }
        Value::Rational(number) => number.to_binary_wire_token(),
        Value::NumericComposition(composite) => format!(
            "#<D{}-NEG-RATIO-WIRE-UNSUPPORTED>",
            composite.domain_width()
        ),
        Value::BinaryNumber(number) => match number.numeric_domain_width() {
            // Keep the admitted numeric identity and its exact-width word in
            // the reader-safe D24+ carrier already recognized by the
            // canonical value reader. Never normalize this to an unqualified
            // #b value: that would discard the numeric domain.
            Some(width) => {
                let bits = number
                    .exact_numeric_domain_bits()
                    .expect("qualified numeric values retain their exact domain width");
                let payload: String = bits
                    .into_iter()
                    .map(|bit| if bit == 0 { '0' } else { '1' })
                    .collect();
                format!("#d{width}:{payload}")
            }
            None => format!("#b{}", number.bits()),
        },
        Value::Pair(_) => render_pair_canonical_wire(value),
        Value::Vector(values) => {
            let items = values
                .iter()
                .map(render_canonical_wire)
                .collect::<Vec<_>>();
            format!("#({})", items.join(" "))
        }
        // Canonical Text transport carries the exact UPC-7 cell stream.
        // Human rendering (Unicode/UTF-8/layout) is never accepted here.
        Value::Text7(text) => text.to_canonical_wire_token(),
        _ => render(value, true),
    }
}

fn render_pair_canonical_wire(value: &Value) -> String {
    let mut out = String::from("(");
    let mut current = value;
    let mut first = true;
    loop {
        match current {
            Value::Pair(node) => {
                if !first {
                    out.push(' ');
                }
                out.push_str(&render_canonical_wire(&node.head));
                current = &node.tail;
                first = false;
            }
            Value::Nil => {
                out.push(')');
                return out;
            }
            tail => {
                out.push_str(" . ");
                out.push_str(&render_canonical_wire(tail));
                out.push(')');
                return out;
            }
        }
    }
}

/// A proper list of two or more D7 identities carrying printable `uk`
/// surfaces is how SENS carries a multi-letter word. Render it as that word,
/// not as a row of separate characters: `(д а н і)` is noise, `дані` is the
/// value. A single-element D7 list `(а)` must keep its parentheses so it
/// stays distinct from the bare D7 identity `а` (`read(print(x)) == x`).
///
/// Returns `None` for anything that is not such a list, including singletons,
/// improper tails, and any non-D7 element, so ordinary lists keep their shape.
fn render_d7_word(value: &Value) -> Option<String> {
    let mut out = String::new();
    let mut current = value;
    let mut count = 0usize;
    loop {
        match current {
            Value::Pair(node) => {
                let Value::DomainIdentity(identity @ DomainIdentity::D7(_)) = node.head else {
                    return None;
                };
                let name = crate::semantic_registry::surface_for_domain_identity(identity, "uk")?;
                if name.is_empty() || name.chars().any(char::is_control) {
                    return None;
                }
                out.push_str(name);
                count += 1;
                current = &node.tail;
            }
            Value::Nil => break,
            _ => return None,
        }
    }
    if count < 2 { None } else { Some(out) }
}

fn render_pair_at(value: &Value, quote_strings: bool, depth: usize) -> String {
    if depth > MAX_RENDER_DEPTH {
        return "#<depth-limit>".to_string();
    }
    if let Some(word) = render_d7_word(value) {
        return word;
    }
    let mut out = String::from("(");
    let mut current = value;
    let mut first = true;
    loop {
        match current {
            Value::Pair(node) => {
                if !first {
                    out.push(' ');
                }
                out.push_str(&render_at(&node.head, quote_strings, depth + 1));
                current = &node.tail;
                first = false;
            }
            Value::Nil => {
                out.push(')');
                return out;
            }
            tail => {
                out.push_str(" . ");
                out.push_str(&render_at(tail, quote_strings, depth + 1));
                out.push(')');
                return out;
            }
        }
    }
}

impl Drop for Value {
    fn drop(&mut self) {
        if !matches!(self, Value::Pair(_)) {
            return;
        }

        let mut worklist = Vec::new();
        worklist.push(std::mem::replace(self, Value::Nil));

        while let Some(value) = worklist.pop() {
            let mut value = std::mem::ManuallyDrop::new(value);
            match &mut *value {
                Value::Pair(node) => {
                    // SAFETY: `value` is wrapped in `ManuallyDrop`, so reading the `Rc` out moves it exactly once and the original field is never dropped afterwards.
                    let node = unsafe { std::ptr::read(node) };
                    if let Ok(mut inner) = Rc::try_unwrap(node) {
                        let head = std::mem::replace(&mut inner.head, Value::Nil);
                        let tail = std::mem::replace(&mut inner.tail, Value::Nil);
                        if matches!(head, Value::Pair(_)) {
                            worklist.push(head);
                        }
                        if matches!(tail, Value::Pair(_)) {
                            worklist.push(tail);
                        }
                    }
                }
                _ => {
                    // SAFETY: this arm leaves the contents untouched, so dropping the whole `ManuallyDrop` value here runs the normal destructor exactly once.
                    unsafe { std::mem::ManuallyDrop::drop(&mut value) };
                }
            }
        }
    }
}


#[cfg(test)]
mod value_drop_safety_tests {
    use super::Value;

    /// Exercise the production iterative Drop path under both ordinary Rust
    /// tests and Miri. This is an implementation witness, not a SENS language
    /// guarantee.
    #[test]
    fn iterative_drop_walks_both_pair_edges_and_shared_nodes() {
        // Miri interprets every instruction, so keep its graph small while
        // retaining the same left/right/shared-strong-reference paths.
        #[cfg(miri)]
        const DEPTH: usize = 256;
        #[cfg(not(miri))]
        const DEPTH: usize = 10_000;

        let left = Value::list((0..DEPTH).map(|_| Value::Bool(true)));
        let right = Value::list((0..DEPTH).map(|_| Value::Bool(false)));
        let shared = Value::list((0..DEPTH).map(|_| Value::Nil));

        let root = Value::list([left, right, shared.clone(), shared]);
        drop(root);
    }
}

#[cfg(test)]
mod render_d7_word_tests {
    use super::Value;
    use crate::{Bit7, DomainIdentity};

    fn d7(uk: &str) -> Value {
        let bits = crate::d7_keyboard::encode(uk, crate::d7_keyboard::D7Mode::Uk)
            .expect("valid D7 uk glyph")[0];
        Value::DomainIdentity(DomainIdentity::D7(crate::D7DataWord::from_word(
            Bit7::new(bits).expect("7-bit D7 coordinate"),
        )))
    }

    #[test]
    fn singleton_d7_list_keeps_parentheses() {
        let single = Value::list([d7("а")]);
        assert_eq!(single.to_string(), "(а)");
        assert_ne!(single.to_string(), d7("а").to_string());

        let nested = Value::list([Value::list([d7("а")]), Value::list([d7("б")])]);
        assert_eq!(nested.to_string(), "((а) (б))");
    }

    #[test]
    fn multi_letter_d7_list_renders_as_word() {
        let word = Value::list([d7("д"), d7("а"), d7("н"), d7("і")]);
        assert_eq!(word.to_string(), "дані");
    }
}
