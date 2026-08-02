use super::settings::Settings;

/// In-memory, newest-first clipboard text history. It never owns a persistence mechanism.
#[derive(Debug, Default)]
pub struct ClipboardHistory {
    items: Vec<String>,
    limit: usize,
    baseline_sequence: Option<u32>,
    running: bool,
}

impl ClipboardHistory {
    pub fn new(limit: usize) -> Self {
        Self {
            items: Vec::new(),
            limit: normalize_limit(limit),
            baseline_sequence: None,
            running: false,
        }
    }

    pub fn start(&mut self, sequence: u32) {
        self.items.clear();
        self.baseline_sequence = Some(sequence);
        self.running = true;
    }

    pub fn stop(&mut self) {
        self.items.clear();
        self.baseline_sequence = None;
        self.running = false;
    }

    /// Refreshes the baseline before inspecting a payload, so an ignored payload is never
    /// reconsidered on a later listener notification.
    pub fn refresh(&mut self, sequence: u32, text: Option<&str>) {
        let Some(baseline) = self.baseline_sequence else {
            return;
        };
        if !self.running || sequence == baseline {
            return;
        }
        self.baseline_sequence = Some(sequence);

        let Some(text) = text.filter(|value| !value.is_empty()) else {
            return;
        };
        self.items.retain(|item| item != text);
        self.items.insert(0, text.to_owned());
        self.truncate_to_limit();
    }

    pub fn set_limit(&mut self, limit: usize) {
        self.limit = normalize_limit(limit);
        self.truncate_to_limit();
    }

    pub fn items(&self) -> &[String] {
        &self.items
    }

    pub const fn limit(&self) -> usize {
        self.limit
    }

    pub const fn is_running(&self) -> bool {
        self.running
    }

    fn truncate_to_limit(&mut self) {
        self.items.truncate(self.limit);
    }
}

fn normalize_limit(limit: usize) -> usize {
    limit.clamp(Settings::MIN_HISTORY_LIMIT, Settings::MAX_HISTORY_LIMIT)
}
