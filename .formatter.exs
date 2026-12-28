locals_without_parens = [defnif: 1, defnif: 2]

[
  inputs: ["{mix,.formatter,.credo,.ex_dna}.exs", "{examples,lib,scripts,test}/**/*.{ex,exs}"],
  locals_without_parens: locals_without_parens,
  export: [locals_without_parens: locals_without_parens]
]
