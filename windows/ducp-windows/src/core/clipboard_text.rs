use crate::PlatformError;

/// Decodes a NUL-terminated Windows clipboard UTF-16 buffer while it is still locked.
pub fn decode_clipboard_utf16(units: &[u16]) -> Result<String, PlatformError> {
    let length = units
        .iter()
        .position(|unit| *unit == 0)
        .unwrap_or(units.len());
    String::from_utf16(&units[..length]).map_err(|_| PlatformError::InvalidFormat)
}
