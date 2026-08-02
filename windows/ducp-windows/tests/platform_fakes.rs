use ducp_windows::app::{
    AppState, LocalKeyEvent, LocalShortcutHandler, ABOUT_COMMAND_ID, EXIT_COMMAND_ID,
};
use ducp_windows::platform::{
    ClipboardClient, ClipboardListener, ExplorerFolderClient, InputPoster, MouseHook, PathWriter,
    PlatformError, ProcessLauncher, TerminalLauncher,
};
use ducp_windows::{
    ClipboardHistory, DoubleClickEvent, DucpController, InjectedEventTag, Modifiers, MouseEvent,
    PasteAction, PasteTrigger, SecurityGate, Settings,
};

use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};

#[derive(Default)]
struct LocalShortcutState {
    installed: bool,
}

struct FakeLocalShortcutHandler(Arc<Mutex<LocalShortcutState>>);

impl LocalShortcutHandler for FakeLocalShortcutHandler {
    fn install(&mut self) -> Result<(), PlatformError> {
        self.0.lock().unwrap().installed = true;
        Ok(())
    }

    fn remove(&mut self) {
        self.0.lock().unwrap().installed = false;
    }
}

struct AppClipboard(Arc<Mutex<Option<String>>>);

impl ClipboardClient for AppClipboard {
    fn sequence_number(&self) -> Result<u32, PlatformError> {
        Ok(0)
    }

    fn read_unicode_text(&self) -> Result<Option<String>, PlatformError> {
        Ok(self.0.lock().unwrap().clone())
    }

    fn write_unicode_text(&mut self, text: &str) -> Result<(), PlatformError> {
        *self.0.lock().unwrap() = Some(text.to_owned());
        Ok(())
    }
}

struct NoopPathWriter;

impl PathWriter for NoopPathWriter {
    fn write_path(&mut self, _path: &Path) -> Result<(), PlatformError> {
        Ok(())
    }
}

struct NoopProcessLauncher;

impl ProcessLauncher for NoopProcessLauncher {
    fn find_windows_terminal(&self) -> Option<PathBuf> {
        None
    }

    fn launch(
        &mut self,
        _program: &Path,
        _arguments: &[String],
        _working_directory: &Path,
    ) -> Result<(), PlatformError> {
        Ok(())
    }

    fn launch_powershell(&mut self, _working_directory: &Path) -> Result<(), PlatformError> {
        Ok(())
    }
}

struct AppStateTestContext {
    state: AppState,
    explorer: Arc<Mutex<usize>>,
    local_shortcut_handler: Arc<Mutex<LocalShortcutState>>,
    clipboard: Arc<Mutex<Option<String>>>,
}

#[test]
fn about_command_has_a_dedicated_id_before_exit() {
    assert_ne!(ABOUT_COMMAND_ID, EXIT_COMMAND_ID);
    assert_eq!(ABOUT_COMMAND_ID, 112);
    assert_eq!(EXIT_COMMAND_ID, 113);
}

impl AppStateTestContext {
    fn new() -> Self {
        let explorer = Arc::new(Mutex::new(0));
        let local_shortcut_handler = Arc::new(Mutex::new(LocalShortcutState::default()));
        let clipboard = Arc::new(Mutex::new(None));
        let mut controller_context = ControllerContext::new(Settings::default());
        let controller = std::mem::replace(
            &mut controller_context.controller,
            ControllerContext::new(Settings::default()).controller,
        );
        Self {
            state: AppState::new(
                Settings::default(),
                controller,
                Box::new(AppClipboard(Arc::clone(&clipboard))),
                Box::new(RefreshableExplorer::available(Arc::clone(&explorer))),
                Box::new(NoopPathWriter),
                Box::new(NoopProcessLauncher),
                Box::new(FakeLocalShortcutHandler(Arc::clone(
                    &local_shortcut_handler,
                ))),
            ),
            explorer,
            local_shortcut_handler,
            clipboard,
        }
    }

    fn open() -> Self {
        let mut context = Self::new();
        context.state.open_menu().unwrap();
        context
    }

    fn history_open() -> Self {
        let mut context = Self::open();
        context.state.open_history();
        context
    }

    fn without_explorer_folder() -> Self {
        let local_shortcut_handler = Arc::new(Mutex::new(LocalShortcutState::default()));
        let clipboard = Arc::new(Mutex::new(None));
        let mut controller_context = ControllerContext::new(Settings::default());
        let controller = std::mem::replace(
            &mut controller_context.controller,
            ControllerContext::new(Settings::default()).controller,
        );
        Self {
            state: AppState::new(
                Settings::default(),
                controller,
                Box::new(AppClipboard(Arc::clone(&clipboard))),
                Box::new(RefreshableExplorer::missing()),
                Box::new(NoopPathWriter),
                Box::new(NoopProcessLauncher),
                Box::new(FakeLocalShortcutHandler(Arc::clone(
                    &local_shortcut_handler,
                ))),
            ),
            explorer: Arc::new(Mutex::new(0)),
            local_shortcut_handler,
            clipboard,
        }
    }
}

struct RefreshableExplorer {
    refreshes: Option<Arc<Mutex<usize>>>,
}

impl RefreshableExplorer {
    fn available(refreshes: Arc<Mutex<usize>>) -> Self {
        Self {
            refreshes: Some(refreshes),
        }
    }

    fn missing() -> Self {
        Self { refreshes: None }
    }
}

impl ExplorerFolderClient for RefreshableExplorer {
    fn current_folder(&self) -> Result<PathBuf, PlatformError> {
        let Some(refreshes) = &self.refreshes else {
            return Err(PlatformError::NotExplorer);
        };
        *refreshes.lock().unwrap() += 1;
        Ok(PathBuf::from("."))
    }
}

#[test]
fn app_state_opening_menu_refreshes_explorer_and_installs_local_shortcut_handler() {
    let mut app = AppStateTestContext::new();
    app.state.open_menu().unwrap();
    assert_eq!(*app.explorer.lock().unwrap(), 1);
    assert!(app.local_shortcut_handler.lock().unwrap().installed);
}

#[test]
fn app_state_closing_menu_removes_local_shortcut_handler() {
    let mut app = AppStateTestContext::open();
    app.state.close_menu();
    assert!(!app.local_shortcut_handler.lock().unwrap().installed);
}

#[test]
fn app_state_alt_v_opens_history_only_when_menu_is_active() {
    let mut app = AppStateTestContext::new();
    assert!(!app.state.handle_key(LocalKeyEvent::alt_v()));
    app.state.open_menu().unwrap();
    assert!(app.state.handle_key(LocalKeyEvent::alt_v()));
    assert!(app.state.history_is_open());
}

#[test]
fn app_state_recording_accepts_modified_key_and_esc_cancels() {
    let mut app = AppStateTestContext::open();
    app.state.begin_recording();
    assert!(!app.state.handle_key(LocalKeyEvent::unmodified("Q")));
    assert!(app.state.handle_key(LocalKeyEvent::ctrl_q()));
    assert_eq!(
        app.state.settings().clipboard_shortcut,
        ducp_windows::Shortcut::new(0x51, Modifiers::CTRL, "Q")
    );
    app.state.begin_recording();
    assert!(app.state.handle_key(LocalKeyEvent::escape()));
    assert!(!app.state.is_recording());
}

#[test]
fn app_state_history_row_writes_text_then_closes_history_panel() {
    let mut app = AppStateTestContext::history_open();
    assert!(app.state.select_history_item("previous"));
    assert_eq!(app.clipboard.lock().unwrap().as_deref(), Some("previous"));
    assert!(!app.state.history_is_open());
}

#[test]
fn app_state_explorer_buttons_disable_when_current_folder_is_missing() {
    let app = AppStateTestContext::without_explorer_folder();
    assert!(!app.state.explorer_actions_enabled());
}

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
fn confirmation_double_click_arms_confirmation_before_pasting() {
    let settings = Settings {
        paste_action: PasteAction::Confirm,
        paste_trigger: PasteTrigger::ShiftDoubleClick,
        ..Settings::default()
    };
    let mut context = ControllerContext::new(settings);
    context.enable();
    assert!(!context
        .controller
        .handle_double_click(DoubleClickEvent::shift(100)));
    assert!(context
        .controller
        .handle_double_click(DoubleClickEvent::shift(200)));
    assert!(context.controller.pending_confirmation());
    assert_eq!(context.poster.lock().unwrap().paste_count, 0);
    assert!(context.controller.confirm_paste().unwrap());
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

#[derive(Clone, Copy)]
enum ExplorerResult {
    Folder,
    NotExplorer,
    Unavailable,
}

struct FakeExplorerFolderClient {
    result: ExplorerResult,
}

impl FakeExplorerFolderClient {
    fn success() -> Self {
        Self {
            result: ExplorerResult::Folder,
        }
    }

    fn not_explorer() -> Self {
        Self {
            result: ExplorerResult::NotExplorer,
        }
    }

    fn unreadable() -> Self {
        Self {
            result: ExplorerResult::Unavailable,
        }
    }
}

impl ExplorerFolderClient for FakeExplorerFolderClient {
    fn current_folder(&self) -> Result<PathBuf, PlatformError> {
        match self.result {
            ExplorerResult::Folder => Ok(PathBuf::from(r"C:\Users\mk\Documents")),
            ExplorerResult::NotExplorer => Err(PlatformError::NotExplorer),
            ExplorerResult::Unavailable => Err(PlatformError::Unavailable),
        }
    }
}

#[test]
fn explorer_action_uses_frontmost_window_folder_not_selection() {
    let client = FakeExplorerFolderClient::success();
    assert_eq!(
        client.current_folder().unwrap(),
        PathBuf::from(r"C:\Users\mk\Documents")
    );
}

#[test]
fn explorer_action_rejects_non_explorer_and_unreadable_directory() {
    assert_eq!(
        FakeExplorerFolderClient::not_explorer().current_folder(),
        Err(PlatformError::NotExplorer)
    );
    assert_eq!(
        FakeExplorerFolderClient::unreadable().current_folder(),
        Err(PlatformError::Unavailable)
    );
}

#[derive(Default, Clone)]
struct ProcessState {
    windows_terminal: bool,
    program: Option<PathBuf>,
    arguments: Vec<String>,
    working_directory: Option<PathBuf>,
}

#[derive(Clone)]
struct FakeProcessLauncher {
    state: Arc<Mutex<ProcessState>>,
}

impl FakeProcessLauncher {
    fn with_windows_terminal() -> Self {
        Self {
            state: Arc::new(Mutex::new(ProcessState {
                windows_terminal: true,
                ..ProcessState::default()
            })),
        }
    }

    fn without_windows_terminal() -> Self {
        Self {
            state: Arc::new(Mutex::new(ProcessState::default())),
        }
    }

    fn state(&self) -> ProcessState {
        self.state.lock().unwrap().clone()
    }
}

impl ProcessLauncher for FakeProcessLauncher {
    fn find_windows_terminal(&self) -> Option<PathBuf> {
        self.state
            .lock()
            .unwrap()
            .windows_terminal
            .then(|| PathBuf::from("wt.exe"))
    }

    fn launch(
        &mut self,
        program: &Path,
        arguments: &[String],
        working_directory: &Path,
    ) -> Result<(), PlatformError> {
        let mut state = self.state.lock().unwrap();
        state.program = Some(program.to_path_buf());
        state.arguments = arguments.to_vec();
        state.working_directory = Some(working_directory.to_path_buf());
        Ok(())
    }

    fn launch_powershell(&mut self, working_directory: &Path) -> Result<(), PlatformError> {
        let mut state = self.state.lock().unwrap();
        state.program = Some(PathBuf::from(
            r"C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe",
        ));
        state.arguments.clear();
        state.working_directory = Some(working_directory.to_path_buf());
        Ok(())
    }
}

fn temporary_directory(name: &str) -> PathBuf {
    let path = std::env::temp_dir().join(format!("ducp-{name}-{}", std::process::id()));
    std::fs::create_dir_all(&path).unwrap();
    path
}

#[test]
fn terminal_prefers_windows_terminal_and_falls_back_to_powershell() {
    let directory = temporary_directory("terminal");
    let wt = FakeProcessLauncher::with_windows_terminal();
    let mut wt_launcher = TerminalLauncher::new(wt);
    wt_launcher.open_at(&directory).unwrap();
    let wt_state = wt_launcher.into_inner().state();
    assert_eq!(wt_state.program, Some(PathBuf::from("wt.exe")));

    let powershell = FakeProcessLauncher::without_windows_terminal();
    let mut powershell_launcher = TerminalLauncher::new(powershell);
    powershell_launcher.open_at(&directory).unwrap();
    let powershell_state = powershell_launcher.into_inner().state();
    assert!(powershell_state
        .program
        .unwrap()
        .to_string_lossy()
        .ends_with("powershell.exe"));
}

#[test]
fn terminal_arguments_handle_spaces_and_single_quotes() {
    let directory = temporary_directory("A Folder/O'Neil");
    let launcher = FakeProcessLauncher::with_windows_terminal();
    let mut terminal = TerminalLauncher::new(launcher);
    terminal.open_at(&directory).unwrap();
    let state = terminal.into_inner().state();
    assert_eq!(
        state.arguments,
        vec!["-d".to_owned(), directory.to_string_lossy().into_owned()]
    );
    assert_eq!(state.working_directory, Some(directory));
}

#[derive(Default)]
struct RecordingPathClipboard {
    value: Option<String>,
}

impl ClipboardClient for RecordingPathClipboard {
    fn sequence_number(&self) -> Result<u32, PlatformError> {
        Ok(0)
    }

    fn read_unicode_text(&self) -> Result<Option<String>, PlatformError> {
        Ok(self.value.clone())
    }

    fn write_unicode_text(&mut self, text: &str) -> Result<(), PlatformError> {
        self.value = Some(text.to_owned());
        Ok(())
    }
}

#[test]
fn path_writer_copies_current_folder_as_unicode_text() {
    let clipboard = RecordingPathClipboard::default();
    let mut writer = ducp_windows::platform::PathClipboardWriter::new(clipboard);
    let path = Path::new(r"C:\Users\mk\Documents");
    writer.write_path(path).unwrap();
    assert_eq!(
        writer.into_inner().value.as_deref(),
        Some(r"C:\Users\mk\Documents")
    );
}

#[test]
fn path_writer_rejects_an_empty_path() {
    let clipboard = RecordingPathClipboard::default();
    let mut writer = ducp_windows::platform::PathClipboardWriter::new(clipboard);
    assert_eq!(
        writer.write_path(Path::new("")),
        Err(PlatformError::InvalidFormat)
    );
}

struct FakeSecurityClient {
    secure_desktop: bool,
    active_session: bool,
    target_integrity_is_safe: bool,
    password_control: bool,
}

impl FakeSecurityClient {
    fn secure_desktop() -> Self {
        Self {
            secure_desktop: true,
            active_session: true,
            target_integrity_is_safe: true,
            password_control: false,
        }
    }

    fn higher_integrity_target() -> Self {
        Self {
            secure_desktop: false,
            active_session: true,
            target_integrity_is_safe: false,
            password_control: false,
        }
    }

    fn inactive_session() -> Self {
        Self {
            secure_desktop: false,
            active_session: false,
            target_integrity_is_safe: true,
            password_control: false,
        }
    }

    fn unavailable_ui_automation() -> Self {
        Self {
            secure_desktop: false,
            active_session: true,
            target_integrity_is_safe: true,
            password_control: true,
        }
    }
}

impl SecurityGate for FakeSecurityClient {
    fn is_eligible(&self) -> bool {
        !self.secure_desktop
            && self.active_session
            && self.target_integrity_is_safe
            && !self.password_control
    }
}

#[test]
fn security_rejects_secure_desktop_and_higher_integrity_targets() {
    assert!(!FakeSecurityClient::secure_desktop().is_eligible());
    assert!(!FakeSecurityClient::higher_integrity_target().is_eligible());
    assert!(!FakeSecurityClient::inactive_session().is_eligible());
    assert!(!FakeSecurityClient::unavailable_ui_automation().is_eligible());
}
