// Task: hello - print one line and exit.
//
// Approach: fmt.Println writes straight to os.Stdout (unbuffered), which is fine for one line.
//
// Go notes: every Go binary is statically linked and carries the Go runtime (garbage collector,
// goroutine scheduler), so even this program is a couple of megabytes on disk.
package main

import "fmt"

func main() {
	fmt.Println("Hello, World!")
}
