use windows::core::PCWSTR;
use windows::Win32::Foundation::{HINSTANCE, HWND, LPARAM, LRESULT, WPARAM};
use windows::Win32::UI::Shell::ShellExecuteW;
use windows::Win32::UI::WindowsAndMessaging::{
    CreateWindowExW, DefWindowProcW, DestroyWindow, RegisterClassW, ShowWindow, CW_USEDEFAULT,
    HMENU, SW_HIDE, SW_SHOW, SW_SHOWNORMAL, WINDOW_EX_STYLE, WINDOW_STYLE, WM_CLOSE, WM_COMMAND,
    WNDCLASSW, WS_OVERLAPPEDWINDOW,
};

use crate::ProductMetadata;

const REPOSITORY_BUTTON_ID: usize = 300;
const CLOSE_BUTTON_ID: usize = 301;

/// Small native About window. The repository URL is a button so users can open it in a browser.
pub struct AboutWindow {
    hwnd: HWND,
}

impl AboutWindow {
    pub fn new() -> Result<Self, crate::PlatformError> {
        let class_name = wide("ducp-about-window");
        let class = WNDCLASSW {
            lpfnWndProc: Some(window_proc),
            hInstance: HINSTANCE::default(),
            lpszClassName: PCWSTR(class_name.as_ptr()),
            ..Default::default()
        };
        unsafe { RegisterClassW(&class) };
        let hwnd = unsafe {
            CreateWindowExW(
                WINDOW_EX_STYLE(0),
                PCWSTR(class_name.as_ptr()),
                PCWSTR(wide("关于 ducp").as_ptr()),
                WS_OVERLAPPEDWINDOW & !windows::Win32::UI::WindowsAndMessaging::WS_VISIBLE,
                CW_USEDEFAULT,
                CW_USEDEFAULT,
                430,
                250,
                None,
                None,
                None,
                None,
            )
            .map_err(|error| crate::PlatformError::UnexpectedWin32(error.code().0 as u32))?
        };
        create_controls(hwnd);
        Ok(Self { hwnd })
    }

    pub fn show(&self) {
        unsafe {
            let _ = ShowWindow(self.hwnd, SW_SHOW);
        }
    }
}

impl Drop for AboutWindow {
    fn drop(&mut self) {
        unsafe {
            let _ = ShowWindow(self.hwnd, SW_HIDE);
            let _ = DestroyWindow(self.hwnd);
        }
    }
}

unsafe extern "system" fn window_proc(
    hwnd: HWND,
    message: u32,
    wparam: WPARAM,
    _lparam: LPARAM,
) -> LRESULT {
    match message {
        WM_CLOSE => {
            unsafe {
                let _ = ShowWindow(hwnd, SW_HIDE);
            }
            LRESULT(0)
        }
        WM_COMMAND => {
            let command = (wparam.0 & 0xffff) as usize;
            match command {
                REPOSITORY_BUTTON_ID => open_repository(),
                CLOSE_BUTTON_ID => unsafe {
                    let _ = ShowWindow(hwnd, SW_HIDE);
                },
                _ => {}
            }
            LRESULT(0)
        }
        _ => unsafe { DefWindowProcW(hwnd, message, wparam, _lparam) },
    }
}

fn create_controls(hwnd: HWND) {
    create_label(hwnd, "ducp", 18, 16, 370, 28, 22);
    create_label(
        hwnd,
        &format!("版本 {}", ProductMetadata::version()),
        18,
        48,
        370,
        22,
        16,
    );
    create_label(
        hwnd,
        &format!("作者：{}", ProductMetadata::author()),
        18,
        76,
        370,
        22,
        16,
    );
    create_label(
        hwnd,
        "源代码：PolyForm Noncommercial 1.0.0",
        18,
        104,
        390,
        22,
        14,
    );
    create_label(hwnd, "文档：CC BY-NC 4.0", 18, 128, 390, 22, 14);
    create_label(hwnd, "项目链接：", 18, 158, 100, 22, 14);
    create_button(
        hwnd,
        ProductMetadata::repository_url(),
        REPOSITORY_BUTTON_ID,
        105,
        155,
        285,
        26,
    );
    create_button(hwnd, "关闭", CLOSE_BUTTON_ID, 325, 194, 72, 28);
}

fn create_label(hwnd: HWND, text: &str, x: i32, y: i32, width: i32, height: i32, font_size: i32) {
    let _ = font_size;
    let _ = unsafe {
        CreateWindowExW(
            WINDOW_EX_STYLE(0),
            PCWSTR(wide("STATIC").as_ptr()),
            PCWSTR(wide(text).as_ptr()),
            WINDOW_STYLE(0x5000_0000),
            x,
            y,
            width,
            height,
            Some(hwnd),
            None,
            None,
            None,
        )
    };
}

fn create_button(hwnd: HWND, text: &str, id: usize, x: i32, y: i32, width: i32, height: i32) {
    let _ = unsafe {
        CreateWindowExW(
            WINDOW_EX_STYLE(0),
            PCWSTR(wide("BUTTON").as_ptr()),
            PCWSTR(wide(text).as_ptr()),
            WINDOW_STYLE(0x5000_0000),
            x,
            y,
            width,
            height,
            Some(hwnd),
            Some(HMENU(id as *mut std::ffi::c_void)),
            None,
            None,
        )
    };
}

fn open_repository() {
    let operation = wide("open");
    let repository = wide(ProductMetadata::repository_url());
    let empty = wide("");
    unsafe {
        let _ = ShellExecuteW(
            None,
            PCWSTR(operation.as_ptr()),
            PCWSTR(repository.as_ptr()),
            PCWSTR(empty.as_ptr()),
            PCWSTR(empty.as_ptr()),
            SW_SHOWNORMAL,
        );
    }
}

fn wide(value: &str) -> Vec<u16> {
    value.encode_utf16().chain(std::iter::once(0)).collect()
}
