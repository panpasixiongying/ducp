//! Application-facing state and Win32 presentation code.

pub mod app_state;

#[cfg(windows)]
pub mod about_window;
#[cfg(windows)]
pub mod history_window;
#[cfg(windows)]
pub mod popup_window;
#[cfg(windows)]
pub mod tray_icon;

pub use app_state::{
    AppState, LocalKeyEvent, LocalShortcutHandler, NoopLocalShortcutHandler, ABOUT_COMMAND_ID,
    EXIT_COMMAND_ID,
};
