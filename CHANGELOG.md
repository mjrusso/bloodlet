# Changelog

## 0.1.0

Supports Linux and macOS. Requires Elixir 1.20 or later, a C compiler and
Blood 0.0.25.

During `mix compile`, Bloodlet builds native implemented functions (NIFs)
written in Blood and checks their exports against the Elixir declarations.

- NIFs take integers, floats, booleans, binaries, and lists of numbers or
  booleans. With `bloodlet.Env` they can also return atoms, lists, tuples and
  maps.
- Most traps raise `Bloodlet.TrapError` instead of ending the BEAM.
- Resources store Blood values across calls. The BEAM releases each resource
  after garbage collection reclaims its last reference.
- A NIF can ask the BEAM to send a message when a file, socket or PTY is ready to
  read or write.
- Long calls can run on dirty schedulers.
