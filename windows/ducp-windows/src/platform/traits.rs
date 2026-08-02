use std::fmt;
use std::path::{Path, PathBuf};

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum PlatformError {
    Unavailable,
    NotExplorer,
    UnavailableWindow,
    AccessDenied,
    ClipboardBusy,
    InvalidFormat,
    UnexpectedWin32(u32),
}

impl fmt::Display for PlatformError {
    fn fmt(&self, formatter: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::Unavailable => formatter.write_str("当前操作不可用"),
            Self::NotExplorer => formatter.write_str("前台窗口不是文件资源管理器"),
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

pub trait SecurityClient: SecurityGate {}

impl<T: SecurityGate + ?Sized> SecurityClient for T {}

pub trait ExplorerFolderClient: Send {
    fn current_folder(&self) -> Result<PathBuf, PlatformError>;
}

pub trait ProcessLauncher: Send {
    fn find_windows_terminal(&self) -> Option<PathBuf>;
    fn launch(
        &mut self,
        program: &Path,
        arguments: &[String],
        working_directory: &Path,
    ) -> Result<(), PlatformError>;
    fn launch_powershell(&mut self, working_directory: &Path) -> Result<(), PlatformError>;
}

pub trait PathWriter: Send {
    fn write_path(&mut self, path: &Path) -> Result<(), PlatformError>;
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
