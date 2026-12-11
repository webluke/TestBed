#!/usr/bin/env dotnet
// ---------------------------------------------------------------------------
// bench.cs - entry point of the language benchmark harness.
//
// This is a .NET "file-based app": no .csproj needed. Run it with
//     dotnet tools/bench/bench.cs -- <command> [options]
// (requires the .NET 11 SDK). `dotnet tools/bench/bench.cs -- help` lists commands.
//
// Everything lives in lib/*.cs:
//   Cli.cs          command-line parsing and the commands themselves
//   Paths.cs        project folders, platform detection, small helpers
//   Config.cs       loading tasks/*/task.json and languages/*/lang.json
//   Toolchain.cs    finding compilers/interpreters, MSVC environment, versions
//   ProcessRun.cs   spawning a process and measuring CPU, memory, I/O (per OS)
//   Runner.cs       build -> run -> verify loop, writes results/runs/*.json
//   HttpLoad.cs     HTTP client used to drive and measure the `http` task
//   Verify.cs       output comparison (exact / numeric tolerance / files)
//   DataGen.cs      deterministic input files (text, binary blob, PPM image)
//   CodeStats.cs    lines of code, comments, imports per implementation
//   Costs.cs        developer / AI / server cost model
//   Report*.cs      docs/index.html, docs/RESULTS.md, docs/data/results.json
//   Model.cs        result file schema + System.Text.Json source generation
// ---------------------------------------------------------------------------
#:property NoWarn=CA1416;IL2026;IL3050;IL2104;CS1998
#:property InvariantGlobalization=true
#:property Nullable=enable
#:property PublishAot=false
#:property ServerGarbageCollector=false
#:include lib/*.cs

return Bench.Cli.Run(args);
