use super::settings::{PasteAction, PasteTrigger, Settings};
use super::shortcut::Modifiers;

const COPY_ARM_DURATION_MILLIS: u64 = 60_000;

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum MouseEventKind {
    Down,
    Move,
    Up,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct MouseEvent {
    pub kind: MouseEventKind,
    pub timestamp_millis: u64,
    pub x: i32,
    pub y: i32,
    pub modifiers: Modifiers,
    pub injected: bool,
}

impl MouseEvent {
    pub const fn down(timestamp_millis: u64, x: i32, y: i32, modifiers: Modifiers) -> Self {
        Self {
            kind: MouseEventKind::Down,
            timestamp_millis,
            x,
            y,
            modifiers,
            injected: false,
        }
    }

    pub const fn move_to(timestamp_millis: u64, x: i32, y: i32, modifiers: Modifiers) -> Self {
        Self {
            kind: MouseEventKind::Move,
            timestamp_millis,
            x,
            y,
            modifiers,
            injected: false,
        }
    }

    pub const fn up(timestamp_millis: u64, x: i32, y: i32, modifiers: Modifiers) -> Self {
        Self {
            kind: MouseEventKind::Up,
            timestamp_millis,
            x,
            y,
            modifiers,
            injected: false,
        }
    }

    pub const fn injected(mut self) -> Self {
        self.injected = true;
        self
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum GestureOutcome {
    Pass,
    Suppress,
    CopyCandidate,
    SuppressAndPaste,
    SuppressAndShowConfirmation,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum GestureState {
    Idle,
    CopiedAwaitingPaste { expires_at_millis: u64 },
    AwaitingConfirmation,
}

impl GestureState {
    pub const fn idle() -> Self {
        Self::Idle
    }

    pub fn record_successful_copy(&mut self, now_millis: u64) {
        if *self != Self::AwaitingConfirmation {
            *self = Self::CopiedAwaitingPaste {
                expires_at_millis: now_millis.saturating_add(COPY_ARM_DURATION_MILLIS),
            };
        }
    }

    pub fn begin_confirmation(&mut self) {
        *self = Self::AwaitingConfirmation;
    }

    pub fn resolve_confirmation(&mut self) {
        *self = Self::Idle;
    }

    pub const fn suspends_copy_monitoring(self) -> bool {
        matches!(self, Self::AwaitingConfirmation)
    }

    fn decision_for_double_click(&mut self, trigger: PasteTrigger, now_millis: u64) -> bool {
        if *self == Self::AwaitingConfirmation {
            return false;
        }

        match trigger {
            PasteTrigger::ShiftDoubleClick => {
                *self = Self::Idle;
                true
            }
            PasteTrigger::NextDoubleClick => {
                let valid = matches!(
                    *self,
                    Self::CopiedAwaitingPaste {
                        expires_at_millis
                    } if now_millis < expires_at_millis
                );
                *self = Self::Idle;
                valid
            }
        }
    }
}

#[derive(Clone, Copy, Debug)]
struct Click {
    timestamp_millis: u64,
    x: i32,
    y: i32,
    modifiers: Modifiers,
}

/// Deterministically classifies primary-button events. Platform code supplies system double-click
/// timing and dimensions when it constructs this value.
#[derive(Clone, Debug)]
pub struct GestureClassifier {
    double_click_interval_millis: u64,
    double_click_distance: i32,
    drag_threshold: i32,
    last_click: Option<Click>,
    mouse_down: Option<Click>,
    max_drag_distance_squared: i64,
    suppress_next_up: bool,
}

impl GestureClassifier {
    pub fn new(double_click_interval_millis: u64) -> Self {
        Self::with_thresholds(double_click_interval_millis, 6, 3)
    }

    pub fn with_thresholds(
        double_click_interval_millis: u64,
        double_click_distance: i32,
        drag_threshold: i32,
    ) -> Self {
        Self {
            double_click_interval_millis,
            double_click_distance: double_click_distance.max(0),
            drag_threshold: drag_threshold.max(0),
            last_click: None,
            mouse_down: None,
            max_drag_distance_squared: 0,
            suppress_next_up: false,
        }
    }

    pub fn reset(&mut self) {
        self.last_click = None;
        self.mouse_down = None;
        self.max_drag_distance_squared = 0;
        self.suppress_next_up = false;
    }

    pub fn handle(
        &mut self,
        event: MouseEvent,
        settings: &Settings,
        state: &mut GestureState,
    ) -> GestureOutcome {
        match event.kind {
            MouseEventKind::Down => self.handle_down(event, settings, state),
            MouseEventKind::Move => self.handle_move(event),
            MouseEventKind::Up => self.handle_up(event, state),
        }
    }

    fn handle_down(
        &mut self,
        event: MouseEvent,
        settings: &Settings,
        state: &mut GestureState,
    ) -> GestureOutcome {
        let click = Click {
            timestamp_millis: event.timestamp_millis,
            x: event.x,
            y: event.y,
            modifiers: event.modifiers,
        };

        if self.is_double_click(click)
            && self.trigger_matches(click, settings.paste_trigger)
            && state.decision_for_double_click(settings.paste_trigger, click.timestamp_millis)
        {
            self.suppress_next_up = true;
            self.last_click = None;
            self.mouse_down = None;
            self.max_drag_distance_squared = 0;
            return match settings.paste_action {
                PasteAction::Immediate => GestureOutcome::SuppressAndPaste,
                PasteAction::Confirm => GestureOutcome::SuppressAndShowConfirmation,
            };
        }

        self.last_click = Some(click);
        self.mouse_down = Some(click);
        self.max_drag_distance_squared = 0;
        GestureOutcome::Pass
    }

    fn handle_move(&mut self, event: MouseEvent) -> GestureOutcome {
        if let Some(down) = self.mouse_down {
            self.max_drag_distance_squared = self
                .max_drag_distance_squared
                .max(distance_squared(down.x, down.y, event.x, event.y));
        }
        GestureOutcome::Pass
    }

    fn handle_up(&mut self, event: MouseEvent, state: &GestureState) -> GestureOutcome {
        if self.suppress_next_up {
            self.suppress_next_up = false;
            self.mouse_down = None;
            self.max_drag_distance_squared = 0;
            return GestureOutcome::Suppress;
        }

        let Some(down) = self.mouse_down.take() else {
            return GestureOutcome::Pass;
        };
        let final_distance = distance_squared(down.x, down.y, event.x, event.y);
        let threshold_squared = i64::from(self.drag_threshold).pow(2);
        let dragged = self.max_drag_distance_squared > threshold_squared
            || final_distance > threshold_squared;
        self.max_drag_distance_squared = 0;

        if dragged {
            self.last_click = None;
            if !state.suspends_copy_monitoring() {
                return GestureOutcome::CopyCandidate;
            }
        }
        GestureOutcome::Pass
    }

    fn is_double_click(&self, click: Click) -> bool {
        let Some(previous) = self.last_click else {
            return false;
        };
        click
            .timestamp_millis
            .saturating_sub(previous.timestamp_millis)
            <= self.double_click_interval_millis
            && distance_squared(previous.x, previous.y, click.x, click.y)
                <= i64::from(self.double_click_distance).pow(2)
    }

    fn trigger_matches(&self, click: Click, trigger: PasteTrigger) -> bool {
        trigger != PasteTrigger::ShiftDoubleClick || click.modifiers.contains(Modifiers::SHIFT)
    }
}

fn distance_squared(x1: i32, y1: i32, x2: i32, y2: i32) -> i64 {
    let x = i64::from(x1) - i64::from(x2);
    let y = i64::from(y1) - i64::from(y2);
    x * x + y * y
}
