#!/usr/bin/env bash
# Run the README examples against the Hex package built from this checkout.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT

block() {
  awk -v section="$1" -v language="$2" -v n="$3" '
    /^## / { active = ($0 == "## " section) }
    active && $1 == "```" language { indent = index($0, "`"); code = 1; count++; next }
    $1 == "```" { code = 0 }
    code && count == n { print substr($0, indent); found = 1 }
    END { if (!found) exit 1 }
  ' "$root/README.md"
}

mkdir -p "$tmp/priv" "$tmp/deps" "$tmp/blood/bytes" "$tmp/lib/my_app"
(cd "$root" && mix hex.build --unpack --output "$tmp/deps/bloodlet")
test -s "$tmp/deps/bloodlet/LICENSE"

cd "$tmp"
first="Your first NIF"
block "$first" blood 1 > workspace.blood
block "$first" blood 2 > blood/bytes/package.blood
block "$first" blood 3 > blood/bytes/lib.blood
block "$first" elixir 1 > lib/my_app/bytes.ex
block "$first" elixir 2 > call.exs
cat > mix.exs <<'EXS'
defmodule MyApp.MixProject do
  use Mix.Project

  def project do
    [app: :my_app, version: "0.1.0", deps: [{:bloodlet, path: "deps/bloodlet"}]]
  end
end
EXS

mix run call.exs

mkdir blood/stats
terms="Returning Elixir terms"
block "$terms" blood 1 > blood/stats/package.blood
block "$terms" blood 2 > blood/stats/lib.blood
block "$terms" elixir 1 > lib/my_app/stats.ex
block "$terms" elixir 2 >> call.exs

errors="Errors and long-running functions"
block "$errors" blood 1 >> blood/bytes/lib.blood
block "$first" elixir 1 | sed '$d' > lib/my_app/bytes.ex
block "$errors" elixir 1 >> lib/my_app/bytes.ex
echo end >> lib/my_app/bytes.ex
block "$errors" elixir 2 >> call.exs

values="Keeping values between calls"
block "$values" blood 1 >> blood/stats/lib.blood
block "$values" elixir 1 > lib/my_app/total.ex
block "$values" elixir 2 >> call.exs
mix run call.exs
echo "The README's NIFs work"

# Both environments share priv. Compiling with MIX_ENV=test must leave the development library loadable.
cp blood/bytes/lib.blood original
sed 's/let n = 0u64/let n = 200u64/' original > blood/bytes/lib.blood
MIX_ENV=test mix run -e '203 = MyApp.Bytes.count("banana", ?a)'
mv original blood/bytes/lib.blood
mix run --no-compile call.exs
echo "Two environments can share priv"

cat > reload.exs <<'EXS'
3 = MyApp.Bytes.count("banana", ?a)
total = MyApp.Total.new_total()
1.0 = MyApp.Total.add(total, 1.0)
path = "blood/bytes/lib.blood"
File.write!(path, String.replace(File.read!(path), "let n = 0u64", "let n = 100u64"))
path = "blood/stats/lib.blood"
File.write!(path, String.replace(File.read!(path), "sum: 0.0", "sum: 100.0"))
IEx.Helpers.recompile()
103 = MyApp.Bytes.count("banana", ?a)

# Keep both versions of the resource alive while checking that the new library rejects the old one.
fresh = MyApp.Total.new_total()
:refused = try do MyApp.Total.add(total, 1.0) rescue ArgumentError -> :refused end
:code.purge(MyApp.Total)
:erlang.garbage_collect()
101.0 = MyApp.Total.add(fresh, 1.0)
EXS
mix run -e 'Application.ensure_all_started(:iex); Code.eval_file("reload.exs")'
echo "A changed NIF can be reloaded"

# A library installed as a dependency uses the host project's deps directory.
mkdir -p "$tmp/library" "$tmp/host"
cp -r blood lib workspace.blood "$tmp/library"
sed "s|\"deps/bloodlet\"|\"$tmp/deps/bloodlet\"|" mix.exs > "$tmp/library/mix.exs"
cat > "$tmp/host/mix.exs" <<'EXS'
defmodule Host.MixProject do
  use Mix.Project

  def project do
    [app: :host, version: "0.1.0", deps: [{:my_app, path: "../library"}]]
  end
end
EXS
(cd "$tmp/host" && mix run -e '"ananab" = MyApp.Bytes.reverse("banana")')
echo "A library can have NIFs"

MIX_ENV=prod mix release --quiet
_build/prod/rel/my_app/bin/my_app eval '
  "ananab" = MyApp.Bytes.reverse("banana")
  "nothing to reverse" = try do MyApp.Bytes.reverse("") rescue e in Bloodlet.Error -> Exception.message(e) end
'
echo "The NIFs work in a release"
