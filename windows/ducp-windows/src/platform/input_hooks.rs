#[cfg(windows)]
mod win32 {
    use std::sync::{Mutex, OnceLock};

    use windows::Win32::Foundation::{LPARAM, LRESULT, WPARAM};
    use windows::Win32::UI::Input::KeyboardAndMouse::GetKeyState;
    use windows::Win32::UI::WindowsAndMessaging::{
        CallNextHookEx, SetWindowsHookExW, UnhookWindowsHookEx, HHOOK, MSLLHOOKSTRUCT, WH_MOUSE_LL,
        WM_LBUTTONDOWN, WM_LBUTTONUP, WM_MOUSEMOVE,
    };

    use super::super::traits::{InjectedEventTag, MouseHook, PlatformError};
    use crate::{Modifiers, MouseEvent, MouseEventKind};

    static CALLBACK: OnceLock<Mutex<Option<Box<dyn FnMut(MouseEvent) -> bool + Send>>>> =
        OnceLock::new();

    pub struct Win32MouseHook {
        handle: Option<HHOOK>,
    }

    // The hook handle is an opaque process resource and is only touched while holding &mut self.
    unsafe impl Send for Win32MouseHook {}

    impl Default for Win32MouseHook {
        fn default() -> Self {
            Self { handle: None }
        }
    }

    impl MouseHook for Win32MouseHook {
        fn start(
            &mut self,
            callback: Box<dyn FnMut(MouseEvent) -> bool + Send>,
        ) -> Result<(), PlatformError> {
            self.stop();
            let slot = CALLBACK.get_or_init(|| Mutex::new(None));
            let mut slot = slot.lock().map_err(|_| PlatformError::AccessDenied)?;
            if slot.is_some() {
                return Err(PlatformError::AccessDenied);
            }
            *slot = Some(callback);
            drop(slot);

            let handle = unsafe { SetWindowsHookExW(WH_MOUSE_LL, Some(hook_proc), None, 0) }
                .map_err(|error| PlatformError::UnexpectedWin32(error.code().0 as u32));
            match handle {
                Ok(handle) => {
                    self.handle = Some(handle);
                    Ok(())
                }
                Err(error) => {
                    if let Some(slot) = CALLBACK.get() {
                        if let Ok(mut slot) = slot.lock() {
                            *slot = None;
                        }
                    }
                    Err(error)
                }
            }
        }

        fn stop(&mut self) {
            if let Some(handle) = self.handle.take() {
                unsafe {
                    let _ = UnhookWindowsHookEx(handle);
                }
            }
            if let Some(slot) = CALLBACK.get() {
                if let Ok(mut slot) = slot.lock() {
                    *slot = None;
                }
            }
        }

        fn is_running(&self) -> bool {
            self.handle.is_some()
        }
    }

    impl Drop for Win32MouseHook {
        fn drop(&mut self) {
            self.stop();
        }
    }

    unsafe extern "system" fn hook_proc(code: i32, wparam: WPARAM, lparam: LPARAM) -> LRESULT {
        if code >= 0 {
            let message = wparam.0 as u32;
            if matches!(message, WM_LBUTTONDOWN | WM_LBUTTONUP | WM_MOUSEMOVE) {
                let data = lparam.0 as *const MSLLHOOKSTRUCT;
                if !data.is_null() {
                    let data = unsafe { &*data };
                    let event = MouseEvent {
                        kind: match message {
                            WM_LBUTTONDOWN => MouseEventKind::Down,
                            WM_LBUTTONUP => MouseEventKind::Up,
                            _ => MouseEventKind::Move,
                        },
                        timestamp_millis: u64::from(data.time),
                        x: data.pt.x,
                        y: data.pt.y,
                        modifiers: current_modifiers(),
                        injected: data.dwExtraInfo == InjectedEventTag::DUCP.0
                            || (data.flags & 1) != 0,
                    };
                    if let Some(slot) = CALLBACK.get() {
                        if let Ok(mut slot) = slot.lock() {
                            if let Some(callback) = slot.as_mut() {
                                if callback(event) {
                                    return LRESULT(1);
                                }
                            }
                        }
                    }
                }
            }
        }
        unsafe { CallNextHookEx(None, code, wparam, lparam) }
    }

    fn current_modifiers() -> Modifiers {
        let mut modifiers = Modifiers::empty();
        if key_down(0x12) {
            modifiers = Modifiers::normalized(modifiers.bits() | Modifiers::ALT.bits());
        }
        if key_down(0x11) {
            modifiers = Modifiers::normalized(modifiers.bits() | Modifiers::CTRL.bits());
        }
        if key_down(0x10) {
            modifiers = Modifiers::normalized(modifiers.bits() | Modifiers::SHIFT.bits());
        }
        if key_down(0x5b) || key_down(0x5c) {
            modifiers = Modifiers::normalized(modifiers.bits() | Modifiers::WIN.bits());
        }
        modifiers
    }

    fn key_down(key: i32) -> bool {
        unsafe { GetKeyState(key) < 0 }
    }
}

#[cfg(windows)]
pub use win32::Win32MouseHook;
