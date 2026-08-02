use serde::{Deserialize, Deserializer, Serialize};

/// Application-defined modifier bits. They deliberately do not mirror Win32 flags so settings
/// remain stable across platform API changes.
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq, Serialize)]
pub struct Modifiers(u32);

impl Modifiers {
    pub const ALT: Self = Self(1 << 0);
    pub const CTRL: Self = Self(1 << 1);
    pub const SHIFT: Self = Self(1 << 2);
    pub const WIN: Self = Self(1 << 3);
    pub const ALL: Self = Self(Self::ALT.0 | Self::CTRL.0 | Self::SHIFT.0 | Self::WIN.0);

    pub const fn empty() -> Self {
        Self(0)
    }

    pub const fn normalized(raw: u32) -> Self {
        Self(raw & Self::ALL.0)
    }

    pub const fn bits(self) -> u32 {
        self.0
    }

    pub const fn has_modifier(self) -> bool {
        self.0 != 0
    }

    pub const fn contains(self, other: Self) -> bool {
        self.0 & other.0 == other.0
    }
}

impl<'de> Deserialize<'de> for Modifiers {
    fn deserialize<D>(deserializer: D) -> Result<Self, D::Error>
    where
        D: Deserializer<'de>,
    {
        u32::deserialize(deserializer).map(Self::normalized)
    }
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize)]
pub struct Shortcut {
    pub key_code: u16,
    pub modifiers: Modifiers,
    pub key_label: String,
}

impl Shortcut {
    pub fn new(key_code: u16, modifiers: Modifiers, key_label: impl Into<String>) -> Self {
        Self {
            key_code,
            modifiers: Modifiers::normalized(modifiers.bits()),
            key_label: key_label.into(),
        }
    }

    pub fn default_alt_v() -> Self {
        Self::new(0x56, Modifiers::ALT, "V")
    }

    pub fn matches(&self, key_code: u16, modifiers: Modifiers) -> bool {
        self.key_code == key_code && self.modifiers == Modifiers::normalized(modifiers.bits())
    }

    pub fn display_name(&self) -> String {
        let mut parts = Vec::with_capacity(5);
        if self.modifiers.contains(Modifiers::ALT) {
            parts.push("Alt".to_owned());
        }
        if self.modifiers.contains(Modifiers::CTRL) {
            parts.push("Ctrl".to_owned());
        }
        if self.modifiers.contains(Modifiers::SHIFT) {
            parts.push("Shift".to_owned());
        }
        if self.modifiers.contains(Modifiers::WIN) {
            parts.push("Win".to_owned());
        }
        parts.push(if self.key_label.is_empty() {
            format!("KeyCode {}", self.key_code)
        } else {
            self.key_label.clone()
        });
        parts.join("+")
    }

    pub const fn has_modifier(&self) -> bool {
        self.modifiers.has_modifier()
    }
}

impl Default for Shortcut {
    fn default() -> Self {
        Self::default_alt_v()
    }
}

impl<'de> Deserialize<'de> for Shortcut {
    fn deserialize<D>(deserializer: D) -> Result<Self, D::Error>
    where
        D: Deserializer<'de>,
    {
        #[derive(Deserialize)]
        struct RawShortcut {
            key_code: u16,
            modifiers: Modifiers,
            key_label: String,
        }

        let raw = RawShortcut::deserialize(deserializer)?;
        Ok(Self::new(raw.key_code, raw.modifiers, raw.key_label))
    }
}
