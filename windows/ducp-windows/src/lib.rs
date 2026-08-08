//! Platform-independent business rules for the ducp Windows application.

pub mod core {
    pub mod clipboard_history;
    pub mod clipboard_text;
    pub mod controller;
    pub mod gesture_classifier;
    pub mod key_content_extractor;
    pub mod product_metadata;
    pub mod settings;
    pub mod shortcut;
}

pub mod app;
pub mod platform;

pub use platform::{
    ClipboardClient, ClipboardListener, ExplorerFolderClient, InjectedEventTag, InputPoster,
    MouseHook, PathWriter, PlatformError, PlatformEvent, ProcessLauncher, SecurityClient,
    SecurityGate,
};

pub use app::{ABOUT_COMMAND_ID, EXIT_COMMAND_ID};
pub use core::clipboard_history::ClipboardHistory;
pub use core::clipboard_text::decode_clipboard_utf16;
pub use core::controller::{DoubleClickEvent, DucpController, COPY_WAIT_TIMEOUT};
pub use core::gesture_classifier::{
    GestureClassifier, GestureOutcome, GestureState, MouseEvent, MouseEventKind,
};
pub use core::key_content_extractor::KeyContentExtractor;
pub use core::product_metadata::ProductMetadata;
pub use core::settings::{PasteAction, PasteTrigger, Settings, SettingsStore, TextStrategy};
pub use core::shortcut::{Modifiers, Shortcut};
