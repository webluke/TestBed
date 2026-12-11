// Task: hello - print one line. Measures runtime start-up cost.
//
// TypeScript notes: Node.js and Deno run .ts files directly by stripping (Node) or transpiling
// (Deno) the type annotations at load time, so start-up includes that step. There is no
// separate compile step and no type-checking at run time.

const greeting: string = "Hello, World!";
console.log(greeting);
