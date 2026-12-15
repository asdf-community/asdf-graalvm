# asdf-graalvm

[GraalVM](https://www.graalvm.org/) plugin for [asdf](https://github.com/asdf-vm/asdf) version manager

## Install

```shell
asdf plugin-add graalvm https://github.com/asdf-community/asdf-graalvm.git
```

## Use

Check [asdf](https://github.com/asdf-vm/asdf) readme for instructions on how to install & manage versions of Graal.

### GraalVM Community releases tagged `graal-*`

Use the full release tag, including `graal-`, as the asdf version:

```shell
asdf list all graalvm
asdf install graalvm graal-25.5.5.0.3
```

The installer selects the archive for your OS and architecture from the GitHub
release and verifies its published SHA-256 checksum before extraction. It fails
if there is no unique archive and matching checksum. For `graal-25.5.5.0.3`,
the published platforms include Linux x64, Linux AArch64, and macOS AArch64.

Listing still uses GitHub's default release page. Installing by full tag does
not depend on the tag appearing in that page. Existing version identifiers
are unchanged. This support does not establish toolchain equivalence across
environments.
