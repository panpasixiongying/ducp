use windows::core::PCWSTR;
use windows::Win32::Foundation::{HINSTANCE, HWND, LPARAM, LRESULT, WPARAM};
use windows::Win32::UI::WindowsAndMessaging::{
    CreateWindowExW, DefWindowProcW, DestroyWindow, GetDlgItem, GetWindowLongPtrW, RegisterClassW,
    SetWindowLongPtrW, ShowWindow, CREATESTRUCTW, CW_USEDEFAULT, GWLP_USERDATA, HMENU, SW_HIDE,
    SW_SHOW, WINDOW_EX_STYLE, WINDOW_STYLE, WM_CLOSE, WM_COMMAND, WM_NCCREATE, WNDCLASSW,
    WS_OVERLAPPEDWINDOW, WS_VISIBLE,
};

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum HistoryEvent {
    Close,
    Select(usize),
}

pub struct HistoryWindow {
    hwnd: HWND,
    callback: Option<*mut CallbackState>,
}

struct CallbackState {
    callback: Box<dyn FnMut(HistoryEvent) -> bool>,
}

impl HistoryWindow {
    pub fn new(
        callback: Box<dyn FnMut(HistoryEvent) -> bool>,
    ) -> Result<Self, crate::PlatformError> {
        let class_name = wide("ducp-history-window");
        let class = WNDCLASSW {
            lpfnWndProc: Some(window_proc),
            hInstance: HINSTANCE::default(),
            lpszClassName: PCWSTR(class_name.as_ptr()),
            ..Default::default()
        };
        unsafe { RegisterClassW(&class) };
        let state = Box::into_raw(Box::new(CallbackState { callback }));
        let hwnd = unsafe {
            CreateWindowExW(
                WINDOW_EX_STYLE(0),
                PCWSTR(class_name.as_ptr()),
                PCWSTR(wide("剪贴板历史").as_ptr()),
                WS_OVERLAPPEDWINDOW & !WS_VISIBLE,
                CW_USEDEFAULT,
                CW_USEDEFAULT,
                420,
                360,
                None,
                None,
                None,
                Some(state.cast()),
            )
            .map_err(|error| crate::PlatformError::UnexpectedWin32(error.code().0 as u32))?
        };
        Ok(Self {
            hwnd,
            callback: Some(state),
        })
    }

    pub fn show_items(&self, items: &[String]) {
        for id in 200..210 {
            let child = unsafe { GetDlgItem(Some(self.hwnd), id) }.ok();
            if let Some(child) = child.filter(|child| !child.0.is_null()) {
                unsafe {
                    let _ = DestroyWindow(child);
                }
            }
        }
        for (index, item) in items.iter().take(10).enumerate() {
            let text = wide(item);
            let _ = unsafe {
                CreateWindowExW(
                    WINDOW_EX_STYLE(0),
                    PCWSTR(wide("BUTTON").as_ptr()),
                    PCWSTR(text.as_ptr()),
                    WINDOW_STYLE(0x5000_0000),
                    12,
                    12 + index as i32 * 30,
                    380,
                    26,
                    Some(self.hwnd),
                    Some(HMENU((200 + index) as usize as *mut std::ffi::c_void)),
                    None,
                    None,
                )
            };
        }
        unsafe {
            let _ = ShowWindow(self.hwnd, SW_SHOW);
        }
    }

    pub const fn hwnd(&self) -> HWND {
        self.hwnd
    }

    pub fn hide(&self) {
        unsafe {
            let _ = ShowWindow(self.hwnd, SW_HIDE);
        }
    }
}

impl Drop for HistoryWindow {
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
    wparam: WPARAM,
    lparam: LPARAM,
) -> LRESULT {
    if message == WM_NCCREATE {
        let create = lparam.0 as *const CREATESTRUCTW;
        if !create.is_null() {
            unsafe { SetWindowLongPtrW(hwnd, GWLP_USERDATA, (*create).lpCreateParams as isize) };
        }
    }
    let state = unsafe { GetWindowLongPtrW(hwnd, GWLP_USERDATA) as *mut CallbackState };
    if !state.is_null() {
        let event = match message {
            WM_CLOSE => {
                unsafe {
                    let _ = ShowWindow(hwnd, SW_HIDE);
                }
                Some(HistoryEvent::Close)
            }
            WM_COMMAND => {
                let id = (wparam.0 & 0xffff) as usize;
                (200..210)
                    .contains(&id)
                    .then_some(HistoryEvent::Select(id - 200))
            }
            _ => None,
        };
        if let Some(event) = event {
            let selected = matches!(event, HistoryEvent::Select(_));
            let accepted = unsafe { ((*state).callback)(event) };
            if selected && accepted {
                unsafe {
                    let _ = ShowWindow(hwnd, SW_HIDE);
                }
            }
            return LRESULT(0);
        }
    }
    unsafe { DefWindowProcW(hwnd, message, wparam, lparam) }
}

fn wide(value: &str) -> Vec<u16> {
    value.encode_utf16().chain(std::iter::once(0)).collect()
}
