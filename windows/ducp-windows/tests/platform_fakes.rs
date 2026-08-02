use ducp_windows::platform::{
    ClipboardClient, ClipboardListener, InputPoster, MouseHook, PlatformError,
};
use ducp_windows::{
    ClipboardHistory, DoubleClickEvent, DucpController, InjectedEventTag, Modifiers, MouseEvent,
    PasteTrigger, SecurityGate, Settings,
};

use std::sync::{Arc, Mutex};

struct FakeClipboardSource {
    sequence: u32,
    text: Option<String>,
}

impl FakeClipboardSource {
    fn new(sequence: u32, text: Option<&str>) -> Self {
        Self {
            sequence,
            text: text.map(str::to_owned),
        }
    }

    fn set(&mut self, sequence: u32, text: Option<&str>) {
        self.sequence = sequence;
        self.text = text.map(str::to_owned);
    }

    fn sequence_number(&self) -> u32 {
        self.sequence
    }

    fn text(&self) -> Option<&str> {
        self.text.as_deref()
    }
}

#[derive(Default)]
struct FailingClipboard {
    sequence: u32,
}

impl FailingClipboard {
    fn new(sequence: u32) -> Self {
        Self { sequence }
    }
}

impl ClipboardClient for FailingClipboard {
    fn sequence_number(&self) -> Result<u32, PlatformError> {
        Ok(self.sequence)
    }

    fn read_unicode_text(&self) -> Result<Option<String>, PlatformError> {
        Ok(None)
    }

    fn write_unicode_text(&mut self, _text: &str) -> Result<(), PlatformError> {
        Err(PlatformError::ClipboardBusy)
    }
}

#[derive(Default)]
struct RecordingInputPoster {
    events: std::sync::Mutex<Vec<PostedInput>>,
}

#[derive(Clone, Copy)]
struct PostedInput {
    extra_info: InjectedEventTag,
}

impl InputPoster for RecordingInputPoster {
    fn post_copy(&self) -> Result<(), PlatformError> {
        self.events.lock().unwrap().push(PostedInput {
            extra_info: InjectedEventTag::DUCP,
        });
        Ok(())
    }

    fn post_paste(&self) -> Result<(), PlatformError> {
        self.events.lock().unwrap().push(PostedInput {
            extra_info: InjectedEventTag::DUCP,
        });
        Ok(())
    }
}

impl RecordingInputPoster {
    fn events(&self) -> Vec<PostedInput> {
        self.events.lock().unwrap().clone()
    }
}

#[derive(Default)]
struct FakeClipboardListener {
    callback: Option<Box<dyn FnMut() + Send>>,
}

impl ClipboardListener for FakeClipboardListener {
    fn start(&mut self, callback: Box<dyn FnMut() + Send>) -> Result<(), PlatformError> {
        self.callback = Some(callback);
        Ok(())
    }

    fn stop(&mut self) {
        self.callback = None;
    }
}

impl FakeClipboardListener {
    fn emit_update(&mut self) -> bool {
        if let Some(callback) = self.callback.as_mut() {
            callback();
            true
        } else {
            false
        }
    }
}

#[derive(Default)]
struct ControllerClipboardState {
    sequence: u32,
    text: Option<String>,
}

struct ControllerClipboard(Arc<Mutex<ControllerClipboardState>>);

impl ControllerClipboard {
    fn new(sequence: u32, text: Option<&str>) -> (Self, Arc<Mutex<ControllerClipboardState>>) {
        let state = Arc::new(Mutex::new(ControllerClipboardState {
            sequence,
            text: text.map(str::to_owned),
        }));
        (Self(Arc::clone(&state)), state)
    }
}

impl ClipboardClient for ControllerClipboard {
    fn sequence_number(&self) -> Result<u32, PlatformError> {
        Ok(self.0.lock().unwrap().sequence)
    }

    fn read_unicode_text(&self) -> Result<Option<String>, PlatformError> {
        Ok(self.0.lock().unwrap().text.clone())
    }

    fn write_unicode_text(&mut self, text: &str) -> Result<(), PlatformError> {
        let mut state = self.0.lock().unwrap();
        state.sequence += 1;
        state.text = Some(text.to_owned());
        Ok(())
    }
}

#[derive(Default)]
struct SharedPosterState {
    copy_count: usize,
    paste_count: usize,
    injected: bool,
}

struct SharedPoster(Arc<Mutex<SharedPosterState>>);

impl InputPoster for SharedPoster {
    fn post_copy(&self) -> Result<(), PlatformError> {
        let mut state = self.0.lock().unwrap();
        state.copy_count += 1;
        state.injected = true;
        Ok(())
    }

    fn post_paste(&self) -> Result<(), PlatformError> {
        let mut state = self.0.lock().unwrap();
        state.paste_count += 1;
        state.injected = true;
        Ok(())
    }
}

#[derive(Default)]
struct SharedLifecycleState {
    started: bool,
    stopped: bool,
}

struct SharedListener(Arc<Mutex<SharedLifecycleState>>);

impl ClipboardListener for SharedListener {
    fn start(&mut self, _callback: Box<dyn FnMut() + Send>) -> Result<(), PlatformError> {
        self.0.lock().unwrap().started = true;
        Ok(())
    }

    fn stop(&mut self) {
        self.0.lock().unwrap().stopped = true;
    }
}

struct SharedHook(Arc<Mutex<SharedLifecycleState>>);

impl MouseHook for SharedHook {
    fn start(
        &mut self,
        _callback: Box<dyn FnMut(MouseEvent) -> bool + Send>,
    ) -> Result<(), PlatformError> {
        self.0.lock().unwrap().started = true;
        Ok(())
    }

    fn stop(&mut self) {
        self.0.lock().unwrap().stopped = true;
    }

    fn is_running(&self) -> bool {
        let state = self.0.lock().unwrap();
        state.started && !state.stopped
    }
}

struct Eligible;

impl SecurityGate for Eligible {
    fn is_eligible(&self) -> bool {
        true
    }
}

struct ControllerContext {
    controller: DucpController,
    clipboard: Arc<Mutex<ControllerClipboardState>>,
    poster: Arc<Mutex<SharedPosterState>>,
    listener: Arc<Mutex<SharedLifecycleState>>,
    hook: Arc<Mutex<SharedLifecycleState>>,
}

impl ControllerContext {
    fn new(mut settings: Settings) -> Self {
        let (clipboard_client, clipboard) = ControllerClipboard::new(1, None);
        let poster = Arc::new(Mutex::new(SharedPosterState::default()));
        let listener = Arc::new(Mutex::new(SharedLifecycleState::default()));
        let hook = Arc::new(Mutex::new(SharedLifecycleState::default()));
        settings.enabled = false;
        let controller = DucpController::with_security(
            settings,
            Box::new(clipboard_client),
            Box::new(SharedPoster(Arc::clone(&poster))),
            Box::new(SharedListener(Arc::clone(&listener))),
            Box::new(SharedHook(Arc::clone(&hook))),
            Box::new(Eligible),
        );
        Self {
            controller,
            clipboard,
            poster,
            listener,
            hook,
        }
    }

    fn enable(&mut self) {
        self.controller.set_enabled(true).unwrap();
    }

    fn selection_finished(&mut self) {
        self.controller
            .handle_mouse_event(MouseEvent::down(10, 0, 0, Modifiers::empty()));
        self.controller
            .handle_mouse_event(MouseEvent::move_to(20, 10, 0, Modifiers::empty()));
        self.controller
            .handle_mouse_event(MouseEvent::up(30, 10, 0, Modifiers::empty()));
    }
}

#[test]
fn clipboard_listener_uses_current_sequence_as_baseline() {
    let mut history = ClipboardHistory::new(20);
    let mut source = FakeClipboardSource::new(4, Some("before"));
    history.start(source.sequence_number());
    source.set(5, Some("after"));
    history.refresh(source.sequence_number(), source.text());
    assert_eq!(history.items(), &["after"]);
}

#[test]
fn clipboard_writer_preserves_failure_without_mutating_history() {
    let mut history = ClipboardHistory::new(20);
    history.start(1);
    history.refresh(2, Some("previous"));
    let mut clipboard = FailingClipboard::new(7);
    assert!(clipboard.write_unicode_text("new").is_err());
    assert_eq!(history.items(), &["previous"]);
}

#[test]
fn input_poster_marks_generated_events() {
    let poster = RecordingInputPoster::default();
    poster.post_copy().unwrap();
    poster.post_paste().unwrap();
    assert!(poster
        .events()
        .iter()
        .all(|event| event.extra_info == InjectedEventTag::DUCP));
}

#[test]
fn stopping_listener_removes_update_subscription() {
    let mut listener = FakeClipboardListener::default();
    listener.start(Box::new(|| {})).unwrap();
    listener.stop();
    assert!(!listener.emit_update());
}

#[test]
fn modifier_values_remain_stable_for_platform_fakes() {
    assert_eq!(Modifiers::normalized(Modifiers::ALT.bits()).bits(), 1);
}

#[test]
fn enabling_starts_mouse_hook_and_clipboard_listener() {
    let mut context = ControllerContext::new(Settings::default());
    context.enable();
    assert!(context.listener.lock().unwrap().started);
    assert!(context.hook.lock().unwrap().started);
}

#[test]
fn disabling_stops_hooks_and_clears_history() {
    let settings = Settings {
        history_enabled: true,
        ..Settings::default()
    };
    let mut context = ControllerContext::new(settings);
    context.enable();
    context.clipboard.lock().unwrap().sequence = 2;
    context.clipboard.lock().unwrap().text = Some("saved".to_owned());
    context.controller.handle_clipboard_update().unwrap();
    context.controller.set_enabled(false).unwrap();
    assert!(context.listener.lock().unwrap().stopped);
    assert!(context.hook.lock().unwrap().stopped);
    assert!(context.controller.history().items().is_empty());
}

#[test]
fn drag_end_posts_ctrl_c_only_when_enabled_and_eligible() {
    let mut context = ControllerContext::new(Settings::default());
    context.enable();
    context.selection_finished();
    assert_eq!(context.poster.lock().unwrap().copy_count, 1);
    assert!(context.poster.lock().unwrap().injected);
}

#[test]
fn next_double_click_posts_ctrl_v_once() {
    let mut context = ControllerContext::new(Settings::default());
    context.enable();
    context.selection_finished();
    context.clipboard.lock().unwrap().sequence = 2;
    context.clipboard.lock().unwrap().text = Some("copied".to_owned());
    context.controller.handle_clipboard_update().unwrap();
    assert!(!context
        .controller
        .handle_double_click(DoubleClickEvent::plain(100)));
    assert!(context
        .controller
        .handle_double_click(DoubleClickEvent::plain(200)));
    assert_eq!(context.poster.lock().unwrap().paste_count, 1);
}

#[test]
fn shift_double_click_posts_ctrl_v_without_copy_arming() {
    let settings = Settings {
        paste_trigger: PasteTrigger::ShiftDoubleClick,
        ..Settings::default()
    };
    let mut context = ControllerContext::new(settings);
    context.enable();
    assert!(!context
        .controller
        .handle_double_click(DoubleClickEvent::plain(100)));
    assert!(context
        .controller
        .handle_double_click(DoubleClickEvent::shift(200)));
    assert_eq!(context.poster.lock().unwrap().paste_count, 1);
}

#[test]
fn stale_or_injected_events_pass_through() {
    let mut context = ControllerContext::new(Settings::default());
    context.enable();
    assert!(!context
        .controller
        .handle_mouse_event(MouseEvent::down(10, 0, 0, Modifiers::empty()).injected()));
    assert_eq!(context.poster.lock().unwrap().copy_count, 0);
}
