use std::fs::{self, File, OpenOptions};
use std::io::{self, Write};
use std::path::Path;
use std::time::{SystemTime, UNIX_EPOCH};

use serde::{Deserialize, Serialize};

use super::shortcut::Shortcut;

#[derive(Clone, Copy, Debug, Default, Eq, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum PasteTrigger {
    #[default]
    NextDoubleClick,
    ShiftDoubleClick,
}

#[derive(Clone, Copy, Debug, Default, Eq, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum PasteAction {
    #[default]
    Immediate,
    Confirm,
}

#[derive(Clone, Copy, Debug, Default, Eq, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum TextStrategy {
    #[default]
    KeyContent,
    EntireSelection,
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(default, rename_all = "camelCase")]
pub struct Settings {
    pub enabled: bool,
    pub history_enabled: bool,
    pub history_limit: usize,
    pub clipboard_shortcut: Shortcut,
    pub paste_trigger: PasteTrigger,
    pub paste_action: PasteAction,
    pub text_strategy: TextStrategy,
}

impl Settings {
    pub const MIN_HISTORY_LIMIT: usize = 1;
    pub const MAX_HISTORY_LIMIT: usize = 100;

    pub fn normalized(mut self) -> Self {
        self.history_limit = self
            .history_limit
            .clamp(Self::MIN_HISTORY_LIMIT, Self::MAX_HISTORY_LIMIT);
        if !self.clipboard_shortcut.has_modifier() {
            self.clipboard_shortcut = Shortcut::default_alt_v();
        }
        self
    }
}

impl Default for Settings {
    fn default() -> Self {
        Self {
            enabled: false,
            history_enabled: false,
            history_limit: 20,
            clipboard_shortcut: Shortcut::default_alt_v(),
            paste_trigger: PasteTrigger::NextDoubleClick,
            paste_action: PasteAction::Immediate,
            text_strategy: TextStrategy::KeyContent,
        }
    }
}

/// JSON persistence for non-sensitive user settings. Clipboard history is intentionally absent
/// from `Settings` and can therefore never be written by this store.
pub struct SettingsStore;

impl SettingsStore {
    pub fn load(path: &Path) -> io::Result<Settings> {
        let contents = match fs::read(path) {
            Ok(contents) => contents,
            Err(error) if error.kind() == io::ErrorKind::NotFound => return Ok(Settings::default()),
            Err(error) => return Err(error),
        };

        match serde_json::from_slice::<Settings>(&contents) {
            Ok(settings) => Ok(settings.normalized()),
            Err(_) => Ok(Settings::default()),
        }
    }

    pub fn save(path: &Path, settings: &Settings) -> io::Result<()> {
        let parent = path.parent().unwrap_or_else(|| Path::new("."));
        fs::create_dir_all(parent)?;

        let serialized = serde_json::to_vec_pretty(&settings.clone().normalized())
            .map_err(|error| io::Error::new(io::ErrorKind::InvalidData, error))?;
        let temporary_path = temporary_path(path)?;
        let mut temporary = create_new_file(&temporary_path)?;

        let write_result = (|| {
            temporary.write_all(&serialized)?;
            temporary.write_all(b"\n")?;
            temporary.sync_all()?;
            drop(temporary);
            fs::rename(&temporary_path, path)
        })();

        if write_result.is_err() {
            let _ = fs::remove_file(&temporary_path);
        }
        write_result
    }
}

fn temporary_path(path: &Path) -> io::Result<std::path::PathBuf> {
    let parent = path.parent().unwrap_or_else(|| Path::new("."));
    let file_name = path
        .file_name()
        .and_then(|name| name.to_str())
        .ok_or_else(|| {
            io::Error::new(
                io::ErrorKind::InvalidInput,
                "settings path must have a file name",
            )
        })?;
    let nonce = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_nanos();

    Ok(parent.join(format!(".{file_name}.{}.{}.tmp", std::process::id(), nonce)))
}

fn create_new_file(path: &Path) -> io::Result<File> {
    OpenOptions::new().write(true).create_new(true).open(path)
}
