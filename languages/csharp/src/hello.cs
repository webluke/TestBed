// Task: hello - print one line. Measures runtime start-up, baseline memory and artifact size.
//
// C# notes: a top-level statement program. With the `jit` variant the apphost starts the CoreCLR
// runtime and JIT-compiles Main; with the `aot` variant this is a self-contained native exe.
Console.WriteLine("Hello, World!");
