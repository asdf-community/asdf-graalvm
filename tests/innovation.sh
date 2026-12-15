#!/usr/bin/env bash
set -euo pipefail

repo=$(cd -- "$(dirname -- "$0")/.." && pwd)
cd "$repo"
fixture="$repo/tests/.innovation-$$"
mkdir "$fixture"
trap 'rm -rf -- "$fixture"' EXIT

fixture_path="${FIXTURE_PATH:-/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin}"
mkdir -p "$fixture/bin" "$fixture/home" \
  "$fixture/linux/jdk/bin" "$fixture/macos/jdk/Contents/Home/bin"
printf 'fixture java\n' | tee "$fixture/linux/jdk/bin/java" "$fixture/macos/jdk/Contents/Home/bin/java" >/dev/null
for os in linux macos; do
  tar czf "$fixture/$os.tar.gz" -C "$fixture/$os" jdk
  (cd "$fixture" && shasum -a 256 "$os.tar.gz") | cut -d ' ' -f1 >"$fixture/$os.sha256"
done

cat >"$fixture/bin/curl" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
url=
output=
head=false
auth=
while (($#)); do
  case "$1" in
    -H) auth=$2; shift ;;
    -o | -Lo) output=$2; shift ;;
    -qsI) head=true ;;
    -w | -C | --proto | --proto-redir) shift ;;
    https://*) url=$1 ;;
    -*) ;;
    *) exit 92 ;;
  esac
  shift
done
api=https://api.github.com/repos
release=https://github.com/graalvm/graalvm-ce-builds/releases/download
version=graal-25.5.5.0.3
linux_asset=graalvm-community-jdk-25i5-25.0.5.0.3_linux-x64_bin.tar.gz
mac_asset=graalvm-community-jdk-25i5-25.0.5.0.3_macos-aarch64_bin.tar.gz
case "$url" in
  "$api"/*) test "$auth" = "${FIXTURE_AUTH:-}" ;;
  *) test -z "$auth" ;;
esac
case "$url" in
  "$api/oracle/graal/releases")
    printf '%s\n' '[{"tag_name":"vm-19.2.1","prerelease":false,"assets":[{}]}]'
    ;;
  "$api/graalvm/graalvm-ce-builds/releases")
    cat <<'JSON'
[
  {"tag_name":"vm-22.3.3","prerelease":false,"assets":[{}]},
  {"tag_name":"jdk-25.0.1","prerelease":false,"assets":[{}]},
  {"tag_name":"graal-25.5.5.0.3","prerelease":false,"draft":false,"assets":[{}]},
  {"tag_name":"graal-26.1","prerelease":true,"draft":false,"assets":[{}]},
  {"tag_name":"graal-26.2","prerelease":false,"draft":false,"assets":[]},
  {"tag_name":"graal-26.3","prerelease":false,"draft":true,"assets":[{}]}
]
JSON
    ;;
  "$api/graalvm/graalvm-ce-builds/releases/tags/$version")
    jq -n --arg tag "$version" --arg base "$release/$version" \
      --arg linux "$linux_asset" --arg mac "$mac_asset" --arg mode "$FIXTURE_MODE" '
      def asset($name): {name: $name, browser_download_url: ($base + "/" + $name)};
      {tag_name: $tag, prerelease: false, draft: false,
       assets: [asset($linux), asset($linux+".sha256"), asset($mac), asset($mac+".sha256"),
                asset("graalvm-community-jdk-25i5-25.0.5.0.3_linux-aarch64_bin.tar.gz"),
                asset("graalvm-community-jdk-25i5-25.0.5.0.3_linux-x64_bin.zip")]}
      | if $mode == "ambiguous" then
          .assets += [asset("graalvm-community-jdk-25i5-25.0.5.0.4_linux-x64_bin.tar.gz")]
        elif $mode == "no-checksum" then .assets |= map(select(.name != $linux+".sha256"))
        elif $mode == "wrong-url" then .assets[1].browser_download_url |= sub($tag; "other-release")
        else . end'
    ;;
  "$release/$version/$linux_asset") cp "$FIXTURE/linux.tar.gz" "$output" ;;
  "$release/$version/$mac_asset") cp "$FIXTURE/macos.tar.gz" "$output" ;;
  "$release/$version/$linux_asset.sha256")
    if [ "$FIXTURE_MODE" = mismatch ]; then
      cat "$FIXTURE/macos.sha256" >"$output"
    else
      # Some checksum assets have no trailing newline.
      printf '%s' "$(cat "$FIXTURE/linux.sha256")" >"$output"
    fi
    ;;
  "$release/$version/$mac_asset.sha256")
    printf '%s  %s\n' "$(cat "$FIXTURE/macos.sha256")" "$mac_asset" >"$output"
    ;;
  "$release/jdk-25.0.1/graalvm-community-jdk-25.0.1_linux-x64_bin.tar.gz")
    if "$head"; then printf '302'; else cp "$FIXTURE/linux.tar.gz" "$output"; fi
    ;;
  *) printf 'Unexpected fixture URL: %s\n' "$url" >&2; exit 93 ;;
esac
STUB

cat >"$fixture/bin/uname" <<'STUB'
#!/usr/bin/env bash
case "$1" in
  -s) printf '%s\n' "$FIXTURE_OS" ;;
  -m) printf '%s\n' "$FIXTURE_ARCH" ;;
  *) exit 94 ;;
esac
STUB
cat >"$fixture/bin/mktemp" <<'STUB'
#!/usr/bin/env bash
dir="$FIXTURE/download-$$"
mkdir "$dir" && printf '%s\n' "$dir"
STUB
cat >"$fixture/bin/tar" <<'STUB'
#!/usr/bin/env bash
touch "$FIXTURE/extracted"
exec "$FIXTURE_TAR" "$@"
STUB
chmod +x "$fixture/bin/"*

plugin() {
  env -i PATH="$fixture/bin:$fixture_path" HOME="$fixture/home" LC_ALL=C \
    FIXTURE="$fixture" FIXTURE_TAR="$(command -v tar)" "$@"
}

install() {
  rm -f "$fixture/extracted"
  mkdir "$fixture/install"
  plugin FIXTURE_MODE="$1" FIXTURE_OS="$2" FIXTURE_ARCH="$3" \
    ASDF_INSTALL_TYPE=version ASDF_INSTALL_VERSION="${4:-graal-25.5.5.0.3}" \
    ASDF_INSTALL_PATH="$fixture/install" "$BASH" bin/install
}

assert_install() {
  local output
  if ! output=$(install "$@" 2>&1) || [ "$(cat "$fixture/install/bin/java")" != "fixture java" ]; then
    printf 'Expected successful install (%s):\n%s\n' "$*" "$output" >&2
    exit 1
  fi
  rm -r "$fixture/install"
}

assert_install_failure() {
  local expected=$1 output
  shift
  if output=$(install "$@" 2>&1) || [[ $output != *"$expected"* ]] || [ -e "$fixture/extracted" ]; then
    printf 'Expected failure before extraction (%s): %s\n%s\n' "$*" "$expected" "$output" >&2
    exit 1
  fi
}

assert_install normal Linux x86_64
assert_install normal Darwin arm64
assert_install normal Linux x86_64 25.0.1
assert_install_failure 'SHA-256 verification failed' mismatch Linux x86_64
assert_install_failure 'no archive for macos-x64' normal Darwin x86_64
assert_install_failure 'multiple archives for linux-x64' ambiguous Linux x86_64
assert_install_failure 'expected one checksum asset' no-checksum Linux x86_64
assert_install_failure 'unexpected download URL' wrong-url Linux x86_64

token="fixture token' with spaces"
expected='19.2.1 22.3.3-java8 22.3.3-java11 25.0.1 graal-25.5.5.0.3'
for token in '' "$token"; do
  auth=${token:+"Authorization: token $token"}
  actual=$(plugin GITHUB_API_TOKEN="$token" FIXTURE_AUTH="$auth" "$BASH" bin/list-all)
  if [ "$actual" != "$expected" ]; then
    printf 'Unexpected catalog:\n%s\nExpected:\n%s\n' "$actual" "$expected" >&2
    exit 1
  fi
done
printf 'GraalVM innovation fixtures passed\n'
