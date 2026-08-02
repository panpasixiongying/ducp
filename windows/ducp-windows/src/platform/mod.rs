pub mod clipboard_listener;
pub mod explorer_folder;
pub mod input_hooks;
pub mod keyboard_poster;
pub mod message_window;
pub mod path_clipboard;
pub mod security;
pub mod terminal_launcher;
pub mod traits;

pub use traits::{
    ClipboardClient, ClipboardListener, ExplorerFolderClient, InjectedEventTag, InputPoster,
    MouseHook, PathWriter, PlatformError, PlatformEvent, ProcessLauncher, SecurityClient,
    SecurityGate,
};

pub use path_clipboard::PathClipboardWriter;
pub use terminal_launcher::TerminalLauncher;

#[cfg(windows)]
pub use clipboard_listener::{Win32ClipboardClient, Win32ClipboardListener};
#[cfg(windows)]
pub use explorer_folder::Win32ExplorerFolderClient;
#[cfg(windows)]
pub use input_hooks::Win32MouseHook;
#[cfg(windows)]
pub use keyboard_poster::Win32InputPoster;
#[cfg(windows)]
pub use security::Win32SecurityClient;
#[cfg(windows)]
pub use terminal_launcher::Win32ProcessLauncher;
