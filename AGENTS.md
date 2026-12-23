This is a Blood workspace: `macml` is the library, `fm` is the package `macml.fm`, `tools/embed` embeds the Swift helper, and `examples` has four commands.

- Run `blood guide` for the language and `blood guide list` for its topics.
- Run `blood pkg fetch` once after cloning, then `make check` after edits. It runs the type checker, both linters and the tests.
- Tests tagged `live` need macOS 27, Apple Intelligence and downloaded language models. Elsewhere, run `blood test --skip-tag live`.
- Don't edit `macml/helper_image.blood` or `helper/macml-helper`. Change the sources in `swift` and run `make helper`, which writes both.
