# macml-blood

[![CI](https://github.com/pottekkat/macml-blood/actions/workflows/ci.yml/badge.svg)](https://github.com/pottekkat/macml-blood/actions/workflows/ci.yml)
[![BloodPkg](https://bloodpkg.org/badge/pottekkat/macml-blood.svg)](https://bloodpkg.org/pkg/pottekkat/macml-blood/)

macml lets you use the machine learning frameworks built into macOS from [Blood](https://blood-lang.org): Vision, Translation, Speech, Natural Language and Foundation Models. It is a port of [macml for Go](https://github.com/pottekkat/macml).

For example, to print the text in an image:

```blood
provide { macml.Client.Live(macml.Config.from_env()) } {
    let page = macml.vision.recognize_text("receipt.jpg", macml.vision.TextOptions {})?
    for line in page.lines { std.sys.Stdio.write_out("${line.bounds} ${line.text}\n")? }
}
```

> [!NOTE]
> macml is new and its API may change before v1.0.0. So may Blood, which is in early development.

## Installation

Prerequisites:

- macOS 26 or later on Apple silicon
- Blood 0.0.22
- For `macml.fm`, macOS 27 with Apple Intelligence turned on, and the Foundation Models terms accepted with `sudo fm license`

To add macml to your package, run:

```sh
blood pkg add github:pottekkat/macml-blood@v0.1.0 --path macml --caps Env,Fs,Process
```

macml reads environment variables, writes its helper to a cache folder and runs it, so it needs those three capabilities.

You **don't** need Xcode or a Swift toolchain. The Swift helper that macml runs comes prebuilt inside the package. It is extracted to `$XDG_CACHE_HOME/macml`, or `~/.cache/macml` if that isn't set.

## Usage

Each framework has its own namespace:

| Namespace | Framework | What it does |
| --- | --- | --- |
| [`macml.vision`](macml/vision/vision.blood) | Vision | Text recognition (OCR) |
| [`macml.translate`](macml/translate/translate.blood) | Translation | Offline translation |
| [`macml.speech`](macml/speech/speech.blood) | Speech | Transcription with word timings |
| [`macml.nl`](macml/nl/nl.blood) | Natural Language | Language detection, named entities, tokenization |
| [`macml.fm`](fm/fm.blood) | Foundation Models | The on-device language model, through an OpenAI-compatible API |

`macml.fm` is a separate package, because it needs an HTTP client and more capabilities than the others. See [how to add it](#macmlfm).

The functions need one service, `macml.Client`. Provide `macml.Client.Live` once, near the start of your program, and every call inside shares its helper process. In tests, you can provide a layer of your own instead. Every function fails with `macml.Error`, whose variants tell you whether to fix the input, install something or give up.

For example, this is a whole `main.blood` for a package named `app`:

```blood
namespace app

pub fn main() needs { std.sys.Env, std.sys.Fs, std.sys.Process, std.sys.Stdio } fails { macml.Error, std.sys.IoError } {
    provide { macml.Client.Live(macml.Config.from_env()) } {
        let page = macml.vision.recognize_text("receipt.jpg", macml.vision.TextOptions {})?
        for line in page.lines { std.sys.Stdio.write_out("${line.text}\n")? }
    }
}
```

The examples below run inside that `provide`. For the options and errors, run `blood map --sig macml.vision`, or the same with another namespace, and `blood show macml.Error`. You can also read the sources linked above.

### macml.translate

To translate text from one language to another:

```blood
let reply = macml.translate.translate("Where is the station?", .Some("en"), "es", macml.translate.Options {})?
std.sys.Stdio.write_out("${reply.text}\n")? // ¿Dónde está la estación?
```

> [!NOTE]
> You can only translate between languages downloaded in System Settings > General > Language & Region > Translation Languages.

### macml.speech

To transcribe an audio file:

```blood
let transcript = macml.speech.transcribe("meeting.m4a", .Some("en-US"))?
std.sys.Stdio.write_out("${transcript.text}\n")?
```

Each locale needs a speech model. If it isn't on your Mac, `macml.speech.install` downloads it.

### macml.nl

To detect the language of a text and find the names in it:

```blood
let language = macml.nl.detect_language("Esto está en español")?
std.sys.Stdio.write_out("${language.tag}\n")? // es

for entity in macml.nl.entities("Maria met John at the Google office in London.", .Some("en"))? {
    std.sys.Stdio.write_out("${entity.kind} ${entity.text}\n")?
}
// EntityKind.Person Maria
// EntityKind.Person John
// EntityKind.Organization Google
// EntityKind.Place London
```

### macml.fm

macOS 27 comes with `fm serve`, an OpenAI-compatible server for Apple's on-device language model. `macml.fm.Serve` starts it on a private Unix socket and provides an `http.Client` that is connected to it:

```blood
provide { macml.fm.Serve(std.sys.temp_dir()) } {
    let request = http.ClientRequest.post("${macml.fm.BASE_URL}/chat/completions")
        .with_json_body("{\"model\":\"system\",\"messages\":[{\"role\":\"user\",\"content\":\"Name three French cheeses.\"}]}")
    let reply = http.Client.execute(request)?.filter_status_ok()?
    std.sys.Stdio.write_out(reply.text()?)?
}
```

Any code that takes an `http.Client` and a base URL can use it. The [`ask` example](examples/ask/main.blood) shows how to stream an answer.

To add it, put these in your `package.blood` and run `blood pkg lock`:

```blood
ffi: Ffi {}
deps: [
    Dep {
        name: "macml"
        source: .Git { url: "https://github.com/pottekkat/macml-blood", tag: "v0.1.0", path: "macml" }
        caps: [.Env, .Fs, .Process]
    }
    Dep {
        name: "macml.fm"
        source: .Git { url: "https://github.com/pottekkat/macml-blood", tag: "v0.1.0", path: "fm" }
        caps: [.Clock, .Env, .Fs, .Net, .Process, .Random, .Scheduler]
        allow_ffi: true
    }
    Dep { name: "http", source: .Blood, caps: [.Clock, .Fs, .Net, .Process, .Random, .Scheduler] }
]
grants: [
    Grant { via: ["http", "schedule"], caps: [.Clock] }
    Grant { via: ["http", "tls"], caps: [.Fs] }
    Grant { via: ["http", "tls.io"], caps: [.Fs, .Net] }
]
```

In a workspace, `grants` go in `workspace.blood` instead. Your `main` also needs `std.os.Libc`.

> [!NOTE]
> `macml.fm` contains no C code. It needs `ffi` because Blood's own Unix socket service can't be used from an `http.Client` layer, so it connects through `std.os.Libc`.

## Differences from macml for Go

The calls, their defaults and the Swift helper's features are the same. These parts follow Blood instead:

- **Lifetime.** `macml.Client.Live` starts the helper on the first call and stops it at the end of the `provide` block. There is no client to close, so there is no `ErrClosed`.
- **Configuration.** `macml.Config.from_env()` reads the environment. `macml.Config {}` doesn't, so it needs a `cache_dir` or a `helper_path`.
- **Cache.** The helper is extracted to `$XDG_CACHE_HOME/macml` or `~/.cache/macml`, not to `~/Library/Caches/macml`.
- **Errors.** `macml.Error` has a variant for each kind of failure, instead of an error code to compare.
- **Cancellation.** Calls take no context. They stop when their task scope is cancelled, for example by `with_timeout`.

## Examples

The [`examples/`](examples) folder has small commands. To try them, clone the repository and fetch its dependencies:

```sh
git clone https://github.com/pottekkat/macml-blood
cd macml-blood
blood pkg fetch
```

`ocr` prints the text in images:

```sh
blood run ocr.main -- macml/vision/testdata/hello.png
```

Output:

```text
Hello from macml
The quick brown fox
```

`transcribe` prints the speech in an audio file, and with `--to` translates it. To transcribe a French sample and translate it into English, run:

```sh
blood run transcribe.main -- --locale fr-FR --to en macml/speech/testdata/fr.m4a
```

Output:

```text
[0:00.2 - 0:03.4] Hello, I would like a coffee please
```

`entities` prints the language of a text and the names in it:

```sh
blood run entities.main -- "Maria met John at the Google office in London."
```

Output:

```text
language: en (0.72)
person       Maria
person       John
organization Google
place        London
```

`ask` sends a prompt to the on-device model:

```sh
blood run ask.main -- "What is the capital of Japan?"
```

Output:

```text
The capital of Japan is Tokyo.
```

## Development

The repository is a Blood workspace: [`macml/`](macml) and [`fm/`](fm) are the packages, and [`tools/embed`](tools/embed) writes the helper into `macml/helper_image.blood`. The Swift sources for the helper are in [`swift/`](swift). The Makefile has the tasks you need:

```sh
make check          # typecheck, lint, test
make helper         # rebuild the helper and embed it
make verify-helper  # check the committed helper matches the sources
```

Tests tagged `live` call the real frameworks. They pass with a note if a model they need isn't installed. To leave them out, run `blood test --skip-tag live`.

## Contributing

macml doesn't accept pull requests. If you find a bug or want a feature, please [open an issue](https://github.com/pottekkat/macml-blood/issues).

## License

[MIT](LICENSE)
