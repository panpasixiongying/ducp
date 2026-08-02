use std::path::PathBuf;

use crate::{
    ClipboardClient, DucpController, ExplorerFolderClient, Modifiers, PathWriter, PlatformError,
    ProcessLauncher, Settings, SettingsStore, Shortcut,
};

pub const ABOUT_COMMAND_ID: u16 = 112;
pub const EXIT_COMMAND_ID: u16 = 113;

/// A key event delivered by the popup window while it owns keyboard focus.
#[derive(Clone, Debug, Eq, PartialEq)]
pub struct LocalKeyEvent {
    pub key_code: u16,
    pub modifiers: Modifiers,
    pub key_label: String,
    pub is_escape: bool,
}

impl LocalKeyEvent {
    pub fn new(key_code: u16, modifiers: Modifiers, key_label: impl Into<String>) -> Self {
        Self {
            key_code,
            modifiers: Modifiers::normalized(modifiers.bits()),
            key_label: key_label.into(),
            is_escape: false,
        }
    }

    pub fn escape() -> Self {
        Self {
            key_code: 0x1b,
            modifiers: Modifiers::empty(),
            key_label: "Esc".to_owned(),
            is_escape: true,
        }
    }

    pub fn alt_v() -> Self {
        Self::new(0x56, Modifiers::ALT, "V")
    }

    pub fn ctrl_q() -> Self {
        Self::new(0x51, Modifiers::CTRL, "Q")
    }

    pub fn unmodified(label: impl Into<String>) -> Self {
        let label = label.into();
        let key_code = label.as_bytes().first().copied().unwrap_or_default() as u16;
        Self::new(key_code, Modifiers::empty(), label)
    }
}

/// Installs key handling only for the lifespan of a visible popup. Implementations must not
/// register a process-wide accelerator or a global keyboard hook.
pub trait LocalShortcutHandler: Send {
    fn install(&mut self) -> Result<(), PlatformError>;
    fn remove(&mut self);
}

/// Portable default used by callers that receive keyboard messages directly from the popup.
#[derive(Default)]
pub struct NoopLocalShortcutHandler;

impl LocalShortcutHandler for NoopLocalShortcutHandler {
    fn install(&mut self) -> Result<(), PlatformError> {
        Ok(())
    }

    fn remove(&mut self) {}
}

/// State shared by the native tray, popup, and history windows.
///
/// The keyboard path is deliberately scoped to `popup_active`: callers must forward only popup
/// `WM_KEYDOWN` / `WM_SYSKEYDOWN` messages. No global shortcut registration is used.
pub struct AppState {
    settings: Settings,
    controller: DucpController,
    clipboard: Box<dyn ClipboardClient>,
    explorer: Box<dyn ExplorerFolderClient>,
    path_writer: Box<dyn PathWriter>,
    terminal: Box<dyn ProcessLauncher>,
    local_shortcut_handler: Box<dyn LocalShortcutHandler>,
    popup_active: bool,
    history_active: bool,
    recording: bool,
    current_folder: Option<PathBuf>,
    last_error: Option<PlatformError>,
}

impl AppState {
    pub fn new(
        settings: Settings,
        controller: DucpController,
        clipboard: Box<dyn ClipboardClient>,
        explorer: Box<dyn ExplorerFolderClient>,
        path_writer: Box<dyn PathWriter>,
        terminal: Box<dyn ProcessLauncher>,
        local_shortcut_handler: Box<dyn LocalShortcutHandler>,
    ) -> Self {
        Self {
            settings: settings.normalized(),
            controller,
            clipboard,
            explorer,
            path_writer,
            terminal,
            local_shortcut_handler,
            popup_active: false,
            history_active: false,
            recording: false,
            current_folder: None,
            last_error: None,
        }
    }

    /// Shows the popup lifecycle. An unavailable Explorer folder is not fatal, but a failed
    /// local handler leaves the popup inactive so application input remains untouched.
    pub fn open_menu(&mut self) -> Result<(), PlatformError> {
        self.refresh_explorer_folder();
        if self.popup_active {
            return Ok(());
        }
        if let Err(error) = self.local_shortcut_handler.install() {
            self.last_error = Some(error);
            return Err(error);
        }
        self.popup_active = true;
        self.last_error = None;
        Ok(())
    }

    pub fn close_menu(&mut self) {
        self.local_shortcut_handler.remove();
        self.popup_active = false;
        self.history_active = false;
        self.recording = false;
    }

    /// Handles a popup-local key event. Returns true only when the popup consumed it.
    pub fn handle_key(&mut self, event: LocalKeyEvent) -> bool {
        if !self.popup_active {
            return false;
        }
        if self.recording {
            return self.record_shortcut(event);
        }

        if self
            .settings
            .clipboard_shortcut
            .matches(event.key_code, event.modifiers)
        {
            self.history_active = true;
            return true;
        }
        false
    }

    pub fn begin_recording(&mut self) {
        if self.popup_active {
            self.recording = true;
        }
    }

    /// Stores a physical key plus normalized modifiers while recording is active. Escape cancels
    /// recording, and unmodified keys are deliberately left for the focused native control.
    pub fn record_shortcut(&mut self, event: LocalKeyEvent) -> bool {
        if !self.popup_active || !self.recording {
            return false;
        }
        if event.is_escape {
            self.recording = false;
            return true;
        }
        if !event.modifiers.has_modifier() {
            return false;
        }
        self.settings.clipboard_shortcut =
            Shortcut::new(event.key_code, event.modifiers, event.key_label);
        self.controller.update_settings(self.settings.clone());
        self.recording = false;
        true
    }

    pub fn open_history(&mut self) {
        if self.popup_active {
            self.history_active = true;
        }
    }

    pub fn close_history(&mut self) {
        self.history_active = false;
    }

    /// Writes before closing so a clipboard failure preserves the visible history panel and its
    /// typed error for recovery.
    pub fn select_history_item(&mut self, text: &str) -> bool {
        if !self.history_active {
            return false;
        }
        match self.clipboard.write_unicode_text(text) {
            Ok(()) => {
                self.history_active = false;
                self.last_error = None;
                true
            }
            Err(error) => {
                self.last_error = Some(error);
                false
            }
        }
    }

    pub fn apply_settings(&mut self, settings: Settings) -> Result<(), PlatformError> {
        let settings = settings.normalized();
        if self.settings.enabled != settings.enabled {
            self.controller.set_enabled(settings.enabled)?;
        }
        if self.settings.history_enabled != settings.history_enabled {
            self.controller
                .set_history_enabled(settings.history_enabled)?;
        }
        self.controller.update_settings(settings.clone());
        self.settings = settings;
        Ok(())
    }

    pub fn save_settings(&self, path: &std::path::Path) -> std::io::Result<()> {
        SettingsStore::save(path, &self.settings)
    }

    pub fn refresh_explorer_folder(&mut self) {
        match self.explorer.current_folder() {
            Ok(folder) => {
                self.current_folder = Some(folder);
                self.last_error = None;
            }
            Err(error) => {
                self.current_folder = None;
                self.last_error = Some(error);
            }
        }
    }

    pub fn copy_explorer_path(&mut self) -> bool {
        let Some(folder) = self.current_folder.as_deref() else {
            return false;
        };
        match self.path_writer.write_path(folder) {
            Ok(()) => {
                self.last_error = None;
                true
            }
            Err(error) => {
                self.last_error = Some(error);
                false
            }
        }
    }

    pub fn open_terminal(&mut self) -> bool {
        let Some(folder) = self.current_folder.as_deref() else {
            return false;
        };
        let result = if let Some(program) = self.terminal.find_windows_terminal() {
            self.terminal.launch(
                &program,
                &["-d".to_owned(), folder.to_string_lossy().into_owned()],
                folder,
            )
        } else {
            self.terminal.launch_powershell(folder)
        };
        match result {
            Ok(()) => {
                self.last_error = None;
                true
            }
            Err(error) => {
                self.last_error = Some(error);
                false
            }
        }
    }

    pub fn settings(&self) -> &Settings {
        &self.settings
    }

    pub fn history_items(&self) -> &[String] {
        self.controller.history().items()
    }

    pub const fn is_popup_active(&self) -> bool {
        self.popup_active
    }

    pub const fn history_is_open(&self) -> bool {
        self.history_active
    }

    pub const fn is_recording(&self) -> bool {
        self.recording
    }

    pub fn explorer_actions_enabled(&self) -> bool {
        self.current_folder.is_some()
    }

    pub const fn last_error(&self) -> Option<PlatformError> {
        self.last_error
    }

    pub fn shutdown(&mut self) {
        self.close_menu();
        self.controller.disable();
    }
}

impl Drop for AppState {
    fn drop(&mut self) {
        self.shutdown();
    }
}
