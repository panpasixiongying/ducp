#[cfg(windows)]
mod win32 {
    use windows::core::PCWSTR;
    use windows::Win32::Foundation::{HINSTANCE, HWND, LPARAM, LRESULT, WPARAM};
    use windows::Win32::UI::WindowsAndMessaging::{
        CreateWindowExW, DefWindowProcW, DestroyWindow, GetWindowLongPtrW, SetWindowLongPtrW,
        CW_USEDEFAULT, GWLP_USERDATA, HWND_MESSAGE, WINDOW_EX_STYLE, WINDOW_STYLE,
        WM_CLIPBOARDUPDATE, WM_NCCREATE, WNDCLASSW,
    };

    use super::super::traits::PlatformError;

    pub struct MessageWindow {
        hwnd: HWND,
        callback: Option<*mut CallbackState>,
    }

    struct CallbackState {
        callback: Box<dyn FnMut() + Send>,
    }

    unsafe impl Send for MessageWindow {}

    impl MessageWindow {
        pub fn new(callback: Box<dyn FnMut() + Send>) -> Result<Self, PlatformError> {
            let class_name = widestring("ducp-message-window");
            let instance = HINSTANCE::default();
            let class = WNDCLASSW {
                lpfnWndProc: Some(window_proc),
                hInstance: instance,
                lpszClassName: PCWSTR(class_name.as_ptr()),
                ..Default::default()
            };
            let _ = unsafe { windows::Win32::UI::WindowsAndMessaging::RegisterClassW(&class) };

            let state = Box::into_raw(Box::new(CallbackState { callback }));
            let hwnd = unsafe {
                CreateWindowExW(
                    WINDOW_EX_STYLE(0),
                    PCWSTR(class_name.as_ptr()),
                    PCWSTR::null(),
                    WINDOW_STYLE(0),
                    CW_USEDEFAULT,
                    CW_USEDEFAULT,
                    CW_USEDEFAULT,
                    CW_USEDEFAULT,
                    Some(HWND_MESSAGE),
                    None,
                    Some(instance),
                    Some(state.cast()),
                )
                .map_err(|error| PlatformError::UnexpectedWin32(error.code().0 as u32))?
            };
            Ok(Self {
                hwnd,
                callback: Some(state),
            })
        }

        pub fn hwnd(&self) -> HWND {
            self.hwnd
        }
    }

    impl Drop for MessageWindow {
        fn drop(&mut self) {
            unsafe {
                let _ = DestroyWindow(self.hwnd);
                if let Some(state) = self.callback.take() {
                    let _ = SetWindowLongPtrW(self.hwnd, GWLP_USERDATA, 0);
                    drop(Box::from_raw(state));
                }
            }
        }
    }

    unsafe extern "system" fn window_proc(
        hwnd: HWND,
        message: u32,
        _wparam: WPARAM,
        lparam: LPARAM,
    ) -> LRESULT {
        if message == WM_NCCREATE {
            let create = lparam.0 as *const windows::Win32::UI::WindowsAndMessaging::CREATESTRUCTW;
            if !create.is_null() {
                let state = unsafe { (*create).lpCreateParams };
                unsafe { SetWindowLongPtrW(hwnd, GWLP_USERDATA, state as isize) };
            }
        }

        if message == WM_CLIPBOARDUPDATE {
            let state = unsafe { GetWindowLongPtrW(hwnd, GWLP_USERDATA) as *mut CallbackState };
            if !state.is_null() {
                unsafe { ((*state).callback)() };
            }
        }
        unsafe { DefWindowProcW(hwnd, message, WPARAM(0), lparam) }
    }

    fn widestring(value: &str) -> Vec<u16> {
        value.encode_utf16().chain(std::iter::once(0)).collect()
    }
}

#[cfg(windows)]
pub use win32::MessageWindow;
