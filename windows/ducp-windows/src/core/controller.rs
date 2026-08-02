use std::time::{Duration, Instant};

use super::clipboard_history::ClipboardHistory;
use super::gesture_classifier::{
    GestureClassifier, GestureOutcome, GestureState, MouseEvent, MouseEventKind,
};
use super::key_content_extractor::KeyContentExtractor;
use super::settings::Settings;
use crate::platform::{
    ClipboardClient, ClipboardListener, InputPoster, MouseHook, PlatformError, SecurityGate,
};

pub const COPY_WAIT_TIMEOUT: Duration = Duration::from_millis(1_500);

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct DoubleClickEvent {
    pub timestamp_millis: u64,
    pub x: i32,
    pub y: i32,
    pub modifiers: crate::Modifiers,
    pub injected: bool,
}

impl DoubleClickEvent {
    pub const fn plain(timestamp_millis: u64) -> Self {
        Self {
            timestamp_millis,
            x: 0,
            y: 0,
            modifiers: crate::Modifiers::empty(),
            injected: false,
        }
    }

    pub const fn shift(timestamp_millis: u64) -> Self {
        Self {
            timestamp_millis,
            x: 0,
            y: 0,
            modifiers: crate::Modifiers::SHIFT,
            injected: false,
        }
    }

    pub const fn injected(timestamp_millis: u64) -> Self {
        let mut event = Self::plain(timestamp_millis);
        event.injected = true;
        event
    }
}

struct PendingCopy {
    baseline_sequence: u32,
    copied_at_millis: u64,
    deadline: Instant,
}

struct AlwaysEligible;

impl SecurityGate for AlwaysEligible {
    fn is_eligible(&self) -> bool {
        true
    }
}

pub struct DucpController {
    settings: Settings,
    enabled: bool,
    generation: u64,
    pending_copy: Option<PendingCopy>,
    pending_confirmation: bool,
    gesture: GestureClassifier,
    gesture_state: GestureState,
    history: ClipboardHistory,
    extractor: KeyContentExtractor,
    clipboard: Box<dyn ClipboardClient>,
    poster: Box<dyn InputPoster>,
    listener: Box<dyn ClipboardListener>,
    mouse_hook: Box<dyn MouseHook>,
    security: Box<dyn SecurityGate>,
}

impl DucpController {
    pub fn new(
        settings: Settings,
        clipboard: Box<dyn ClipboardClient>,
        poster: Box<dyn InputPoster>,
        listener: Box<dyn ClipboardListener>,
        mouse_hook: Box<dyn MouseHook>,
    ) -> Self {
        Self::with_security(
            settings,
            clipboard,
            poster,
            listener,
            mouse_hook,
            Box::new(AlwaysEligible),
        )
    }

    pub fn with_security(
        settings: Settings,
        clipboard: Box<dyn ClipboardClient>,
        poster: Box<dyn InputPoster>,
        listener: Box<dyn ClipboardListener>,
        mouse_hook: Box<dyn MouseHook>,
        security: Box<dyn SecurityGate>,
    ) -> Self {
        let history = ClipboardHistory::new(settings.history_limit);
        Self {
            settings,
            enabled: false,
            generation: 0,
            pending_copy: None,
            pending_confirmation: false,
            gesture: GestureClassifier::new(500),
            gesture_state: GestureState::idle(),
            history,
            extractor: KeyContentExtractor,
            clipboard,
            poster,
            listener,
            mouse_hook,
            security,
        }
    }

    pub fn set_enabled(&mut self, enabled: bool) -> Result<(), PlatformError> {
        if enabled == self.enabled {
            return Ok(());
        }
        if !enabled {
            self.disable();
            return Ok(());
        }
        if !self.security.is_eligible() {
            return Err(PlatformError::AccessDenied);
        }

        // Win32 invokes both callbacks on the UI thread that owns the adapters. The adapters
        // retain them only while enabled; the pointer is therefore valid until `disable` stops
        // both adapters. The application keeps the controller in its stable `Arc<Mutex<_>>`
        // allocation for the lifetime of the listeners.
        let controller_address = self as *mut Self as usize;
        self.listener.start(Box::new(move || {
            let controller = unsafe { &mut *(controller_address as *mut Self) };
            let _ = controller.handle_clipboard_update();
        }))?;
        if self.settings.history_enabled {
            let sequence = match self.clipboard.sequence_number() {
                Ok(sequence) => sequence,
                Err(error) => {
                    self.listener.stop();
                    return Err(error);
                }
            };
            self.history.start(sequence);
        }
        let controller_address = self as *mut Self as usize;
        if let Err(error) = self.mouse_hook.start(Box::new(move |event| {
            let controller = unsafe { &mut *(controller_address as *mut Self) };
            controller.handle_mouse_event(event)
        })) {
            self.listener.stop();
            self.history.stop();
            return Err(error);
        }
        self.enabled = true;
        self.generation = self.generation.wrapping_add(1);
        Ok(())
    }

    pub fn disable(&mut self) {
        self.mouse_hook.stop();
        self.listener.stop();
        self.enabled = false;
        self.generation = self.generation.wrapping_add(1);
        self.pending_copy = None;
        self.pending_confirmation = false;
        self.gesture.reset();
        self.gesture_state = GestureState::idle();
        self.history.stop();
    }

    pub const fn is_enabled(&self) -> bool {
        self.enabled
    }

    pub const fn generation(&self) -> u64 {
        self.generation
    }

    pub fn settings(&self) -> &Settings {
        &self.settings
    }

    pub fn update_settings(&mut self, settings: Settings) {
        self.settings = settings;
        self.history.set_limit(self.settings.history_limit);
        if self.enabled && self.settings.history_enabled && !self.history.is_running() {
            if let Ok(sequence) = self.clipboard.sequence_number() {
                self.history.start(sequence);
            }
        } else if !self.settings.history_enabled && self.history.is_running() {
            self.history.stop();
        }
    }

    pub fn history(&self) -> &ClipboardHistory {
        &self.history
    }

    pub fn set_history_enabled(&mut self, enabled: bool) -> Result<(), PlatformError> {
        self.settings.history_enabled = enabled;
        if enabled {
            let sequence = self.clipboard.sequence_number()?;
            self.history.start(sequence);
        } else {
            self.history.stop();
        }
        Ok(())
    }

    pub fn handle_mouse_event(&mut self, event: MouseEvent) -> bool {
        if !self.enabled || event.injected {
            return false;
        }
        let outcome = self
            .gesture
            .handle(event, &self.settings, &mut self.gesture_state);
        self.apply_outcome(outcome, event.timestamp_millis)
    }

    pub fn handle_double_click(&mut self, event: DoubleClickEvent) -> bool {
        if event.injected {
            return false;
        }
        let down = MouseEvent {
            kind: MouseEventKind::Down,
            timestamp_millis: event.timestamp_millis,
            x: event.x,
            y: event.y,
            modifiers: event.modifiers,
            injected: event.injected,
        };
        let up = MouseEvent {
            kind: MouseEventKind::Up,
            ..down
        };
        let down_handled = self.handle_mouse_event(down);
        let up_handled = self.handle_mouse_event(up);
        down_handled || up_handled
    }

    pub fn handle_clipboard_update(&mut self) -> Result<(), PlatformError> {
        if !self.enabled || !self.security.is_eligible() {
            return Ok(());
        }
        let sequence = self.clipboard.sequence_number()?;
        let now = Instant::now();
        let pending = self.pending_copy.take();
        if let Some(pending) = pending {
            if now <= pending.deadline && sequence != pending.baseline_sequence {
                let original = self.clipboard.read_unicode_text()?;
                let resolved = original.as_deref().map(|text| {
                    self.extractor
                        .resolved_text(text, self.settings.text_strategy)
                });
                if let (Some(original), Some(resolved)) = (original.as_deref(), resolved.as_deref())
                {
                    if resolved != original {
                        self.clipboard.write_unicode_text(resolved)?;
                    }
                    if self.history.is_running() {
                        self.history.refresh(sequence, Some(resolved));
                    }
                } else if self.history.is_running() {
                    self.history.refresh(sequence, None);
                }
                self.gesture_state
                    .record_successful_copy(pending.copied_at_millis);
                return Ok(());
            }
        }

        if self.history.is_running() {
            let text = self.clipboard.read_unicode_text()?;
            self.history.refresh(sequence, text.as_deref());
        }
        Ok(())
    }

    pub fn confirm_paste(&mut self) -> Result<bool, PlatformError> {
        if !self.pending_confirmation {
            return Ok(false);
        }
        if !self.enabled || !self.security.is_eligible() {
            self.pending_confirmation = false;
            self.gesture_state.resolve_confirmation();
            return Ok(false);
        }
        self.poster.post_paste()?;
        self.pending_confirmation = false;
        self.gesture_state.resolve_confirmation();
        Ok(true)
    }

    pub fn cancel_paste(&mut self) {
        self.pending_confirmation = false;
        self.gesture_state.resolve_confirmation();
    }

    pub const fn pending_confirmation(&self) -> bool {
        self.pending_confirmation
    }

    fn apply_outcome(&mut self, outcome: GestureOutcome, timestamp_millis: u64) -> bool {
        match outcome {
            GestureOutcome::Pass => false,
            GestureOutcome::Suppress => true,
            GestureOutcome::CopyCandidate => self.begin_copy(timestamp_millis),
            GestureOutcome::SuppressAndPaste => {
                if !self.security.is_eligible() || self.poster.post_paste().is_err() {
                    self.gesture.reset();
                    self.gesture_state = GestureState::idle();
                    return false;
                }
                true
            }
            GestureOutcome::SuppressAndShowConfirmation => {
                if !self.security.is_eligible() {
                    self.gesture.reset();
                    self.gesture_state = GestureState::idle();
                    return false;
                }
                self.pending_confirmation = true;
                self.gesture_state.begin_confirmation();
                true
            }
        }
    }

    fn begin_copy(&mut self, timestamp_millis: u64) -> bool {
        if !self.security.is_eligible() {
            return false;
        }
        let baseline = match self.clipboard.sequence_number() {
            Ok(sequence) => sequence,
            Err(_) => return false,
        };
        if self.poster.post_copy().is_err() {
            return false;
        }
        self.pending_copy = Some(PendingCopy {
            baseline_sequence: baseline,
            copied_at_millis: timestamp_millis,
            deadline: Instant::now() + COPY_WAIT_TIMEOUT,
        });
        true
    }
}
