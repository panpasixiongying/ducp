use std::path::Path;

use super::traits::{ClipboardClient, PathWriter, PlatformError};

pub struct PathClipboardWriter<C> {
    clipboard: C,
}

impl<C> PathClipboardWriter<C> {
    pub fn new(clipboard: C) -> Self {
        Self { clipboard }
    }

    pub fn into_inner(self) -> C {
        self.clipboard
    }
}

impl<C: ClipboardClient> PathWriter for PathClipboardWriter<C> {
    fn write_path(&mut self, path: &Path) -> Result<(), PlatformError> {
        let text = path.to_string_lossy();
        if text.is_empty() {
            return Err(PlatformError::InvalidFormat);
        }
        self.clipboard.write_unicode_text(&text)
    }
}
