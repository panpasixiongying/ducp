pub mod clipboard_listener;
pub mod input_hooks;
pub mod keyboard_poster;
pub mod message_window;
pub mod traits;

pub use traits::{
    ClipboardClient, ClipboardListener, InjectedEventTag, InputPoster, MouseHook, PlatformError,
    PlatformEvent, SecurityGate,
};

#[cfg(windows)]
pub use clipboard_listener::{Win32ClipboardClient, Win32ClipboardListener};
#[cfg(windows)]
pub use input_hooks::Win32MouseHook;
#[cfg(windows)]
pub use keyboard_poster::Win32InputPoster;
