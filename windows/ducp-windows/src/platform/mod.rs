pub mod clipboard_listener;
pub mod keyboard_poster;
pub mod message_window;
pub mod traits;

pub use traits::{
    ClipboardClient, ClipboardListener, InjectedEventTag, InputPoster, PlatformError, PlatformEvent,
};

#[cfg(windows)]
pub use clipboard_listener::{Win32ClipboardClient, Win32ClipboardListener};
#[cfg(windows)]
pub use keyboard_poster::Win32InputPoster;
