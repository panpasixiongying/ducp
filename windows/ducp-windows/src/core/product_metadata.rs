/// Public attribution shared by the native Windows About surface and release docs.
pub struct ProductMetadata;

impl ProductMetadata {
    pub const fn name() -> &'static str {
        "ducp"
    }

    pub const fn version() -> &'static str {
        "0.1.0"
    }

    pub const fn author() -> &'static str {
        "panpasixiongying"
    }

    pub const fn repository_url() -> &'static str {
        "https://github.com/panpasixiongying/ducp"
    }

    pub const fn code_license() -> &'static str {
        "PolyForm Noncommercial 1.0.0"
    }

    pub const fn documentation_license() -> &'static str {
        "CC BY-NC 4.0"
    }
}
