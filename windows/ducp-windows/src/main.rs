#[cfg(not(windows))]
fn main() {}

#[cfg(windows)]
fn main() {
    if let Err(error) = run() {
        eprintln!("ducp failed to start: {error}");
    }
}

#[cfg(windows)]
fn run() -> Result<(), ducp_windows::PlatformError> {
    use std::sync::{Arc, Mutex};

    use ducp_windows::app::about_window::AboutWindow;
    use ducp_windows::app::history_window::{HistoryEvent, HistoryWindow};
    use ducp_windows::app::popup_window::{PopupEvent, PopupWindow};
    use ducp_windows::app::{AppState, NoopLocalShortcutHandler};
    use ducp_windows::platform::{
        Win32ClipboardClient, Win32ClipboardListener, Win32ExplorerFolderClient, Win32InputPoster,
        Win32MouseHook, Win32SecurityClient,
    };
    use ducp_windows::{
        DucpController, PasteAction, PasteTrigger, Settings, SettingsStore, TextStrategy,
        EXIT_COMMAND_ID,
    };
    use windows::Win32::UI::WindowsAndMessaging::{
        DispatchMessageW, GetMessageW, PostQuitMessage, TranslateMessage, MSG,
    };

    let settings_path = std::env::var_os("APPDATA")
        .map(std::path::PathBuf::from)
        .map(|path| path.join("ducp").join("settings.json"))
        .ok_or(ducp_windows::PlatformError::Unavailable)?;
    let settings = SettingsStore::load(&settings_path).unwrap_or_else(|_| Settings::default());
    let controller = DucpController::with_security(
        settings.clone(),
        Box::new(Win32ClipboardClient::default()),
        Box::new(Win32InputPoster),
        Box::new(Win32ClipboardListener::default()),
        Box::new(Win32MouseHook::default()),
        Box::new(Win32SecurityClient),
    );
    let app = Arc::new(Mutex::new(AppState::new(
        settings,
        controller,
        Box::new(Win32ClipboardClient::default()),
        Box::new(Win32ExplorerFolderClient),
        Box::new(ducp_windows::platform::PathClipboardWriter::new(
            Win32ClipboardClient::default(),
        )),
        Box::new(ducp_windows::platform::Win32ProcessLauncher),
        Box::new(NoopLocalShortcutHandler),
    )));

    let history_app = Arc::clone(&app);
    let history = Arc::new(Mutex::new(HistoryWindow::new(Box::new(
        move |event| match event {
            HistoryEvent::Close => {
                if let Ok(mut app) = history_app.lock() {
                    app.close_history();
                    app.close_menu();
                }
                false
            }
            HistoryEvent::Select(index) => {
                let Ok(mut app) = history_app.lock() else {
                    return false;
                };
                let Some(item) = app.history_items().get(index).cloned() else {
                    return false;
                };
                let accepted = app.select_history_item(&item);
                if accepted {
                    app.close_menu();
                }
                accepted
            }
        },
    ))?));

    let about = AboutWindow::new()?;

    let popup_app = Arc::clone(&app);
    let popup_history = Arc::clone(&history);
    let popup = PopupWindow::new(Box::new(move |event| {
        let Ok(mut app) = popup_app.lock() else {
            return;
        };
        match event {
            PopupEvent::About => about.show(),
            PopupEvent::TrayActivate => {
                let _ = app.open_menu();
            }
            PopupEvent::Activate(false) => {
                if !app.history_is_open() {
                    app.close_menu();
                }
            }
            PopupEvent::Close => app.close_menu(),
            PopupEvent::Key(key) => {
                if app.handle_key(key) && app.history_is_open() {
                    if let Ok(history) = popup_history.lock() {
                        history.show_items(app.history_items());
                    }
                }
            }
            PopupEvent::Command(100) => {
                let mut settings = app.settings().clone();
                settings.enabled = !settings.enabled;
                let _ = app.apply_settings(settings);
            }
            PopupEvent::Command(101) => {
                let mut settings = app.settings().clone();
                settings.paste_trigger = PasteTrigger::NextDoubleClick;
                let _ = app.apply_settings(settings);
            }
            PopupEvent::Command(102) => {
                let mut settings = app.settings().clone();
                settings.paste_trigger = PasteTrigger::ShiftDoubleClick;
                let _ = app.apply_settings(settings);
            }
            PopupEvent::Command(103) => {
                let mut settings = app.settings().clone();
                settings.paste_action = PasteAction::Immediate;
                let _ = app.apply_settings(settings);
            }
            PopupEvent::Command(104) => {
                let mut settings = app.settings().clone();
                settings.paste_action = PasteAction::Confirm;
                let _ = app.apply_settings(settings);
            }
            PopupEvent::Command(105) => {
                let mut settings = app.settings().clone();
                settings.text_strategy = TextStrategy::KeyContent;
                let _ = app.apply_settings(settings);
            }
            PopupEvent::Command(106) => {
                let mut settings = app.settings().clone();
                settings.text_strategy = TextStrategy::EntireSelection;
                let _ = app.apply_settings(settings);
            }
            PopupEvent::Command(107) => {
                let mut settings = app.settings().clone();
                settings.history_enabled = !settings.history_enabled;
                let _ = app.apply_settings(settings);
            }
            PopupEvent::Command(108) => app.begin_recording(),
            PopupEvent::Command(109) => {
                let _ = app.copy_explorer_path();
            }
            PopupEvent::Command(110) => {
                let _ = app.open_terminal();
            }
            PopupEvent::Command(111) => {
                app.open_history();
                if let Ok(history) = popup_history.lock() {
                    history.show_items(app.history_items());
                }
            }
            PopupEvent::Command(EXIT_COMMAND_ID) => {
                app.shutdown();
                unsafe { PostQuitMessage(0) };
            }
            PopupEvent::Activate(true) | PopupEvent::Command(_) => {}
        }
    }))?;

    let _tray = ducp_windows::app::tray_icon::TrayIcon::new(popup.hwnd())?;

    let mut message = MSG::default();
    while unsafe { GetMessageW(&mut message, None, 0, 0) }.as_bool() {
        unsafe {
            let _ = TranslateMessage(&message);
            DispatchMessageW(&message);
        }
    }
    if let Ok(mut app) = app.lock() {
        let _ = app.save_settings(&settings_path);
        app.shutdown();
    }
    drop(history);
    drop(popup);
    Ok(())
}
