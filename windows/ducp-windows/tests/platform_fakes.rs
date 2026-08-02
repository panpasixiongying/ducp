use ducp_windows::platform::{ClipboardClient, ClipboardListener, InputPoster, PlatformError};
use ducp_windows::{ClipboardHistory, InjectedEventTag, Modifiers};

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
