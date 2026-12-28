defmodule Bloodlet.MixProject do
  use Mix.Project

  @version "0.1.0"
  @source_url "https://github.com/mjrusso/bloodlet"
  @homepage_url "https://mjrusso.github.io/bloodlet/"

  def project do
    [
      app: :bloodlet,
      version: @version,
      elixir: "~> 1.20",
      elixirc_paths: elixirc_paths(Mix.env()),
      start_permanent: Mix.env() == :prod,
      dialyzer: [plt_add_apps: [:mix]],
      deps: deps(),
      description: "Write NIFs in Blood.",
      name: "Bloodlet",
      source_url: @source_url,
      homepage_url: @homepage_url,
      package: package(),
      docs: &docs/0
    ]
  end

  def application do
    [extra_applications: [:logger]]
  end

  defp elixirc_paths(:test), do: ["lib", "examples", "test/support"]
  defp elixirc_paths(:dev), do: ["lib", "examples"]
  defp elixirc_paths(_env), do: ["lib"]

  defp deps do
    [
      {:dialyxir, "~> 1.4", only: [:dev, :test], runtime: false},
      {:credo, "~> 1.7", only: [:dev, :test], runtime: false},
      {:ex_dna, "~> 1.5", only: [:dev, :test], runtime: false},
      {:ex_slop, "~> 0.4", only: [:dev, :test], runtime: false},
      {:ex_doc, "~> 0.40", only: :dev, runtime: false}
    ]
  end

  defp package do
    [
      licenses: ["Apache-2.0"],
      links: %{"GitHub" => @source_url, "Website" => @homepage_url},
      files: ~w[lib c_src blood/bloodlet mix.exs README.md CHANGELOG.md LICENSE .formatter.exs]
    ]
  end

  # The logo and badges are for GitHub, so the documentation leaves them out.
  defp docs do
    readme_path = Path.join(Mix.Project.build_path(), "docs/README.md")
    banner = ~r{\A!\[[^\n]*\]\(site/assets/bloodlet\.png\)\n\n\[!\[Hex\][^\n]*\n+}
    readme = File.read!("README.md")

    unless readme =~ banner do
      Mix.raise(
        "README.md must start with the Bloodlet logo and badges. Update docs/0 in mix.exs if they change."
      )
    end

    File.mkdir_p!(Path.dirname(readme_path))
    File.write!(readme_path, String.replace(readme, banner, ""))

    [
      main: "readme",
      extras: [{readme_path, [source: "README.md"]}, "CHANGELOG.md", "LICENSE"],
      source_ref: "v#{@version}",
      filter_modules: fn module, _ -> not String.starts_with?(inspect(module), "Examples.") end
    ]
  end
end
