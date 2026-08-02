use std::fmt;

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum PlatformError {
    UnavailableWindow,
    AccessDenied,
    ClipboardBusy,
    InvalidFormat,
    UnexpectedWin32(u32),
}

impl fmt::Display for PlatformError {
    fn fmt(&self, formatter: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::UnavailableWindow => formatter.write_str("目标窗口不可用"),
            Self::AccessDenied => formatter.write_str("访问被拒绝"),
            Self::ClipboardBusy => formatter.write_str("剪贴板正忙"),
            Self::InvalidFormat => formatter.write_str("不支持的剪贴板格式"),
            Self::UnexpectedWin32(code) => write!(formatter, "Windows 错误 ({code})"),
        }
    }
}

impl std::error::Error for PlatformError {}

pub trait ClipboardClient: Send {
    fn sequence_number(&self) -> Result<u32, PlatformError>;
    fn read_unicode_text(&self) -> Result<Option<String>, PlatformError>;
    fn write_unicode_text(&mut self, text: &str) -> Result<(), PlatformError>;
}

pub trait InputPoster: Send {
    fn post_copy(&self) -> Result<(), PlatformError>;
    fn post_paste(&self) -> Result<(), PlatformError>;
}

pub trait ClipboardListener {
    fn start(&mut self, callback: Box<dyn FnMut() + Send>) -> Result<(), PlatformError>;
    fn stop(&mut self);
}

pub trait MouseHook: Send {
    fn start(
        &mut self,
        callback: Box<dyn FnMut(crate::MouseEvent) -> bool + Send>,
    ) -> Result<(), PlatformError>;
    fn stop(&mut self);
    fn is_running(&self) -> bool;
}

pub trait SecurityGate: Send {
    fn is_eligible(&self) -> bool;
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum PlatformEvent {
    ClipboardChanged,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
#[repr(transparent)]
pub struct InjectedEventTag(pub usize);

impl InjectedEventTag {
    pub const DUCP: Self = Self(0x4455_4350);
}
