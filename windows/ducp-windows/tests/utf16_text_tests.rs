use ducp_windows::decode_clipboard_utf16;

#[test]
fn decodes_utf16_before_the_native_buffer_is_released() {
    let text = decode_clipboard_utf16(&[0x0064, 0x0075, 0x0063, 0x0070, 0]);

    assert_eq!(text, Ok("ducp".to_owned()));
}

#[test]
fn rejects_invalid_utf16_instead_of_lossy_decoding() {
    let text = decode_clipboard_utf16(&[0xD800, 0]);

    assert!(text.is_err());
}
