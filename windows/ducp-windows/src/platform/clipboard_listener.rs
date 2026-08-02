#[cfg(windows)]
mod win32 {
    use std::slice;

    use windows::Win32::Foundation::{HANDLE, HGLOBAL};
    use windows::Win32::System::DataExchange::{
        AddClipboardFormatListener, RemoveClipboardFormatListener,
    };
    use windows::Win32::System::DataExchange::{
        CloseClipboard, EmptyClipboard, GetClipboardData, GetClipboardSequenceNumber,
        IsClipboardFormatAvailable, OpenClipboard, SetClipboardData,
    };
    use windows::Win32::System::Memory::{
        GlobalAlloc, GlobalLock, GlobalSize, GlobalUnlock, GMEM_MOVEABLE,
    };
    use windows::Win32::System::Ole::CF_UNICODETEXT;

    use super::super::message_window::MessageWindow;
    use super::super::traits::{ClipboardClient, ClipboardListener, PlatformError};

    pub struct Win32ClipboardClient {
        owner: Option<windows::Win32::Foundation::HWND>,
    }

    // HWND is an opaque process handle; the clipboard calls do not borrow or mutate it.
    unsafe impl Send for Win32ClipboardClient {}

    impl Default for Win32ClipboardClient {
        fn default() -> Self {
            Self { owner: None }
        }
    }

    impl Win32ClipboardClient {
        pub fn with_owner(owner: windows::Win32::Foundation::HWND) -> Self {
            Self { owner: Some(owner) }
        }
    }

    impl ClipboardClient for Win32ClipboardClient {
        fn sequence_number(&self) -> Result<u32, PlatformError> {
            Ok(unsafe { GetClipboardSequenceNumber() })
        }

        fn read_unicode_text(&self) -> Result<Option<String>, PlatformError> {
            open_clipboard(self.owner)?;
            let result = (|| {
                let available = unsafe { IsClipboardFormatAvailable(CF_UNICODETEXT.0 as u32) };
                if available.is_err() {
                    return Ok(None);
                }
                let handle = unsafe { GetClipboardData(CF_UNICODETEXT.0 as u32) }
                    .map_err(map_windows_error)?;
                let handle = HGLOBAL(handle.0);
                let size = unsafe { GlobalSize(handle) };
                if size == 0 {
                    return Err(PlatformError::InvalidFormat);
                }
                let pointer = unsafe { GlobalLock(handle) };
                if pointer.is_null() {
                    return Err(PlatformError::UnexpectedWin32(unsafe {
                        windows::Win32::Foundation::GetLastError().0
                    }));
                }
                let units = unsafe { slice::from_raw_parts(pointer.cast::<u16>(), size / 2) };
                let length = units
                    .iter()
                    .position(|unit| *unit == 0)
                    .unwrap_or(units.len());
                unsafe {
                    let _ = GlobalUnlock(handle);
                }
                String::from_utf16(&units[..length])
                    .map(Some)
                    .map_err(|_| PlatformError::InvalidFormat)
            })();
            unsafe { CloseClipboard().map_err(map_windows_error)? };
            result
        }

        fn write_unicode_text(&mut self, text: &str) -> Result<(), PlatformError> {
            open_clipboard(self.owner)?;
            let result = (|| {
                let mut utf16: Vec<u16> = text.encode_utf16().collect();
                utf16.push(0);
                let bytes = utf16.len() * std::mem::size_of::<u16>();
                let handle =
                    unsafe { GlobalAlloc(GMEM_MOVEABLE, bytes) }.map_err(map_windows_error)?;
                let pointer = unsafe { GlobalLock(handle) };
                if pointer.is_null() {
                    unsafe {
                        let _ = windows::Win32::Foundation::GlobalFree(Some(handle));
                    }
                    return Err(PlatformError::UnexpectedWin32(unsafe {
                        windows::Win32::Foundation::GetLastError().0
                    }));
                }
                unsafe {
                    std::ptr::copy_nonoverlapping(
                        utf16.as_ptr().cast::<u8>(),
                        pointer.cast(),
                        bytes,
                    );
                    let _ = GlobalUnlock(handle);
                }
                if let Err(error) = unsafe { EmptyClipboard() } {
                    unsafe {
                        let _ = windows::Win32::Foundation::GlobalFree(Some(handle));
                    }
                    return Err(map_windows_error(error));
                }
                if let Err(error) =
                    unsafe { SetClipboardData(CF_UNICODETEXT.0 as u32, Some(HANDLE(handle.0))) }
                {
                    unsafe {
                        let _ = windows::Win32::Foundation::GlobalFree(Some(handle));
                    }
                    return Err(map_windows_error(error));
                }
                Ok(())
            })();
            unsafe { CloseClipboard().map_err(map_windows_error)? };
            result
        }
    }

    fn open_clipboard(
        owner: Option<windows::Win32::Foundation::HWND>,
    ) -> Result<(), PlatformError> {
        unsafe { OpenClipboard(owner).map_err(map_windows_error) }
    }

    fn map_windows_error(error: windows::core::Error) -> PlatformError {
        match error.code().0 as u32 {
            5 => PlatformError::AccessDenied,
            1418 | 170 => PlatformError::ClipboardBusy,
            code => PlatformError::UnexpectedWin32(code),
        }
    }

    pub struct Win32ClipboardListener {
        window: Option<MessageWindow>,
        baseline_sequence: Option<u32>,
    }

    impl Default for Win32ClipboardListener {
        fn default() -> Self {
            Self {
                window: None,
                baseline_sequence: None,
            }
        }
    }

    impl Win32ClipboardListener {
        pub fn baseline_sequence(&self) -> Option<u32> {
            self.baseline_sequence
        }
    }

    impl ClipboardListener for Win32ClipboardListener {
        fn start(&mut self, callback: Box<dyn FnMut() + Send>) -> Result<(), PlatformError> {
            self.stop();
            let baseline = unsafe { GetClipboardSequenceNumber() };
            let window = MessageWindow::new(callback)?;
            unsafe {
                AddClipboardFormatListener(window.hwnd())
                    .map_err(|error| PlatformError::UnexpectedWin32(error.code().0 as u32))?;
            }
            self.baseline_sequence = Some(baseline);
            self.window = Some(window);
            Ok(())
        }

        fn stop(&mut self) {
            if let Some(window) = self.window.take() {
                unsafe {
                    let _ = RemoveClipboardFormatListener(window.hwnd());
                }
                drop(window);
            }
            self.baseline_sequence = None;
        }
    }
}

#[cfg(windows)]
pub use win32::Win32ClipboardListener;

#[cfg(windows)]
pub use win32::Win32ClipboardClient;
