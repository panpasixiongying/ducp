use ducp_windows::{
    ClipboardHistory, GestureClassifier, GestureOutcome, GestureState, KeyContentExtractor,
    Modifiers, MouseEvent, PasteAction, PasteTrigger, ProductMetadata, Settings, SettingsStore,
    Shortcut, TextStrategy,
};

#[test]
fn product_metadata_matches_public_release_identity() {
    assert_eq!(ProductMetadata::name(), "ducp");
    assert_eq!(ProductMetadata::version(), "0.1.0");
    assert_eq!(ProductMetadata::author(), "panpasixiongying");
    assert_eq!(
        ProductMetadata::repository_url(),
        "https://github.com/panpasixiongying/ducp"
    );
    assert!(ProductMetadata::code_license().contains("PolyForm Noncommercial"));
    assert!(ProductMetadata::documentation_license().contains("CC BY-NC 4.0"));
}

fn temp_path(name: &str) -> std::path::PathBuf {
    std::env::temp_dir().join(format!("{name}-{}.json", std::process::id()))
}

#[test]
fn defaults_match_macos_behavior() {
    let settings = Settings::default();
    assert!(!settings.enabled);
    assert!(!settings.history_enabled);
    assert_eq!(settings.history_limit, 20);
    assert_eq!(settings.clipboard_shortcut, Shortcut::default_alt_v());
}

#[test]
fn settings_load_corrupt_json_as_defaults() {
    let path = temp_path("ducp-corrupt-settings");
    std::fs::write(&path, b"not-json").unwrap();
    let settings = SettingsStore::load(&path).unwrap();
    assert_eq!(settings, Settings::default());
    let _ = std::fs::remove_file(path);
}

#[test]
fn settings_load_partial_json_preserves_missing_defaults() {
    let path = temp_path("ducp-partial-settings");
    std::fs::write(&path, br#"{"enabled":true}"#).unwrap();

    let settings = SettingsStore::load(&path).unwrap();

    assert!(settings.enabled);
    assert!(!settings.history_enabled);
    assert_eq!(settings.history_limit, 20);
    assert_eq!(settings.clipboard_shortcut, Shortcut::default_alt_v());
    assert_eq!(settings.paste_trigger, PasteTrigger::NextDoubleClick);
    assert_eq!(settings.paste_action, PasteAction::Immediate);
    assert_eq!(settings.text_strategy, TextStrategy::KeyContent);
    let _ = std::fs::remove_file(path);
}

#[test]
fn settings_save_round_trips_normalized_values() {
    let path = temp_path("ducp-round-trip-settings");
    let settings = Settings {
        enabled: true,
        history_enabled: true,
        history_limit: 101,
        clipboard_shortcut: Shortcut::new(0x51, Modifiers::CTRL, "Q"),
        ..Settings::default()
    };

    SettingsStore::save(&path, &settings).unwrap();
    let loaded = SettingsStore::load(&path).unwrap();

    assert!(loaded.enabled);
    assert!(loaded.history_enabled);
    assert_eq!(loaded.history_limit, 100);
    assert_eq!(loaded.clipboard_shortcut.display_name(), "Ctrl+Q");
    let _ = std::fs::remove_file(path);
}

#[test]
fn history_uses_sequence_baseline_and_deduplicates() {
    let mut history = ClipboardHistory::new(20);
    history.start(10);
    history.refresh(10, Some("before"));
    history.refresh(11, Some("one"));
    history.refresh(12, Some("two"));
    history.refresh(13, Some("one"));
    assert_eq!(history.items(), ["one", "two"]);
}

#[test]
fn history_ignores_empty_and_non_text_payloads() {
    let mut history = ClipboardHistory::new(20);
    history.start(1);
    history.refresh(2, Some(""));
    history.refresh(3, None);
    assert!(history.items().is_empty());
}

#[test]
fn history_limit_clamps_and_drops_oldest() {
    let mut history = ClipboardHistory::new(2);
    history.start(1);
    history.refresh(2, Some("one"));
    history.refresh(3, Some("two"));
    history.refresh(4, Some("three"));
    assert_eq!(history.items(), ["three", "two"]);
    history.set_limit(0);
    assert_eq!(history.limit(), 1);
}

#[test]
fn history_stop_clears_items_and_prevents_future_refreshes() {
    let mut history = ClipboardHistory::new(20);
    history.start(1);
    history.refresh(2, Some("saved"));
    history.stop();
    history.refresh(3, Some("ignored"));

    assert!(!history.is_running());
    assert!(history.items().is_empty());
}

#[test]
fn shortcut_matches_physical_key_and_normalized_modifiers() {
    let shortcut = Shortcut::new(0x56, Modifiers::ALT, "V");
    assert!(shortcut.matches(0x56, Modifiers::ALT));
    assert!(!shortcut.matches(0x57, Modifiers::ALT));
    assert!(!shortcut.matches(0x56, Modifiers::CTRL));
    assert!(!Shortcut::new(0x56, Modifiers::empty(), "V").has_modifier());
}

#[test]
fn shortcut_display_name_uses_stable_modifier_order() {
    let modifiers = Modifiers::normalized(Modifiers::WIN.bits() | Modifiers::SHIFT.bits());
    let shortcut = Shortcut::new(0x50, modifiers, "P");

    assert_eq!(shortcut.display_name(), "Shift+Win+P");
    assert!(shortcut.matches(0x50, Modifiers::normalized(modifiers.bits() | (1 << 31))));
}

#[test]
fn next_double_click_requires_an_armed_copy_and_consumes_it() {
    let settings = Settings::default();
    let mut classifier = GestureClassifier::new(500);
    let mut state = GestureState::idle();
    state.record_successful_copy(1_000);

    assert_eq!(
        classifier.handle(
            MouseEvent::down(1_100, 0, 0, Modifiers::empty()),
            &settings,
            &mut state
        ),
        GestureOutcome::Pass
    );
    assert_eq!(
        classifier.handle(
            MouseEvent::up(1_120, 0, 0, Modifiers::empty()),
            &settings,
            &mut state
        ),
        GestureOutcome::Pass
    );
    assert_eq!(
        classifier.handle(
            MouseEvent::down(1_200, 0, 0, Modifiers::empty()),
            &settings,
            &mut state
        ),
        GestureOutcome::SuppressAndPaste
    );
    assert_eq!(
        classifier.handle(
            MouseEvent::up(1_220, 0, 0, Modifiers::empty()),
            &settings,
            &mut state
        ),
        GestureOutcome::Suppress
    );
    assert_eq!(state, GestureState::idle());
}

#[test]
fn shift_double_click_requires_shift_and_can_request_confirmation() {
    let settings = Settings {
        paste_trigger: PasteTrigger::ShiftDoubleClick,
        paste_action: PasteAction::Confirm,
        ..Settings::default()
    };
    let mut classifier = GestureClassifier::new(500);
    let mut state = GestureState::idle();

    classifier.handle(
        MouseEvent::down(10, 0, 0, Modifiers::empty()),
        &settings,
        &mut state,
    );
    classifier.handle(
        MouseEvent::up(20, 0, 0, Modifiers::empty()),
        &settings,
        &mut state,
    );
    assert_eq!(
        classifier.handle(
            MouseEvent::down(30, 0, 0, Modifiers::empty()),
            &settings,
            &mut state
        ),
        GestureOutcome::Pass
    );

    classifier.reset();
    classifier.handle(
        MouseEvent::down(100, 0, 0, Modifiers::SHIFT),
        &settings,
        &mut state,
    );
    classifier.handle(
        MouseEvent::up(120, 0, 0, Modifiers::SHIFT),
        &settings,
        &mut state,
    );
    assert_eq!(
        classifier.handle(
            MouseEvent::down(140, 0, 0, Modifiers::SHIFT),
            &settings,
            &mut state
        ),
        GestureOutcome::SuppressAndShowConfirmation
    );
}

#[test]
fn drag_past_threshold_is_a_copy_candidate_unless_confirmation_is_open() {
    let settings = Settings::default();
    let mut classifier = GestureClassifier::new(500);
    let mut state = GestureState::idle();

    classifier.handle(
        MouseEvent::down(10, 0, 0, Modifiers::empty()),
        &settings,
        &mut state,
    );
    classifier.handle(
        MouseEvent::move_to(20, 10, 0, Modifiers::empty()),
        &settings,
        &mut state,
    );
    assert_eq!(
        classifier.handle(
            MouseEvent::up(30, 0, 0, Modifiers::empty()),
            &settings,
            &mut state
        ),
        GestureOutcome::CopyCandidate
    );

    state.begin_confirmation();
    classifier.handle(
        MouseEvent::down(40, 0, 0, Modifiers::empty()),
        &settings,
        &mut state,
    );
    assert_eq!(
        classifier.handle(
            MouseEvent::up(50, 10, 0, Modifiers::empty()),
            &settings,
            &mut state
        ),
        GestureOutcome::Pass
    );
}

#[test]
fn key_content_keeps_short_or_entire_selection_and_extracts_explicit_values() {
    let extractor = KeyContentExtractor;
    assert_eq!(
        extractor.resolved_text("Key: preserve", TextStrategy::KeyContent),
        "Key: preserve"
    );

    let long = format!(
        "{}\nKey: ducp-42\nURL: https://example.com/path",
        "字".repeat(121)
    );
    assert_eq!(
        extractor.resolved_text(&long, TextStrategy::KeyContent),
        "ducp-42\nhttps://example.com/path"
    );
    assert_eq!(
        extractor.resolved_text(&long, TextStrategy::EntireSelection),
        long
    );
}

#[test]
fn key_content_keeps_code_blocks_whole_and_deduplicates_in_source_order() {
    let extractor = KeyContentExtractor;
    let filler = "说明文字".repeat(31);
    let text = format!(
        "{filler}\n```rust\nlet url = \"https://example.com/nested\";\n```\nhttps://example.com/a\nhttps://example.com/a"
    );

    assert_eq!(
        extractor.resolved_text(&text, TextStrategy::KeyContent),
        "let url = \"https://example.com/nested\";\nhttps://example.com/a"
    );
}

#[test]
fn key_content_handles_windows_crlf_code_fences() {
    let extractor = KeyContentExtractor;
    let filler = "说明文字".repeat(31);
    let text = format!("{filler}\r\n```rust\r\nlet value = 42;\r\n```\r\nKey: ducp-42\r\n");

    assert_eq!(
        extractor.resolved_text(&text, TextStrategy::KeyContent),
        "let value = 42;\nducp-42"
    );
}
