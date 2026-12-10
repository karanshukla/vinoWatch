# Hand-written code vs. external crates

Three components in `vinoWatch` were evaluated against external crates:

- **`--json` (`sample.rs`):** Uses `serde_json` with a custom `WireFormat` formatter so floats always print one decimal place and control characters use `\u00XX` escapes (pinned by `snapshot_json_shape`, `json_numbers_have_one_decimal_and_sizes_are_whole_mebibytes`, and `json_names_keep_their_escapes`).
- **PNG encoder (`png.rs`):** Uses the `png` crate with `Compression::NoCompression` and `Filter::NoFilter` to produce uncompressed 8-bit RGBA PNGs for `dbusmenu` hosts (pinned by `an_image_is_signature_header_data_end`, `rows_over_one_stored_block_split_into_several`, and `a_standard_decoder_reads_back_the_same_pixels`).
- **CLI parser (`cli.rs`):** Kept hand-written instead of `lexopt` or `clap` because existing error messages and `--help` output are pinned by `every_error_says_what_was_wrong` and `the_usage_text_is_pinned` (for example, `lexopt` accepts `--warn-below=25`, `-hV`, and `--`, whereas `vinoWatch` rejects them).

Smaller helpers (`driver::wait_timeout` and `tray::host::markup_escape`) also stay hand-written to avoid extra dependencies.
