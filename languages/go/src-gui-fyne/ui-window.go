// Task: ui-window - open a window with a label and a button, wait for the first paint, read the
// widgets back and exit.
//
// Third-party variant gui-fyne: Fyne 2 (OpenGL through GLFW, cgo): a Window with a Label and a
// Button in a VBox. Fyne has no "painted" callback. The GL painter calls a canvas.Raster's
// generator only while it paints the window, so a transparent raster stacked over the content
// signals the first paint; the next step then runs through fyne.Do, on a later turn of Fyne's
// loop, after that frame has been swapped to the screen. Widget values are read from the widgets.
package main

import (
	"fmt"
	"image"
	"os"
	"strconv"
	"sync"
	"time"

	"fyne.io/fyne/v2"
	"fyne.io/fyne/v2/app"
	"fyne.io/fyne/v2/canvas"
	"fyne.io/fyne/v2/container"
	"fyne.io/fyne/v2/widget"
)

// firstPaint returns a transparent raster to stack over the content; then runs once, after the
// first frame that painted it.
func firstPaint(then func()) fyne.CanvasObject {
	var once sync.Once
	return canvas.NewRaster(func(w, h int) image.Image {
		once.Do(func() { go fyne.Do(then) })
		return image.NewNRGBA(image.Rect(0, 0, 1, 1))
	})
}

// finish quits the app, or, for screenshots only (bench shots), keeps the window up with Fyne's
// loop running for BENCH_HOLD_MS first.
func finish(a fyne.App) {
	if ms, err := strconv.Atoi(os.Getenv("BENCH_HOLD_MS")); err == nil {
		time.AfterFunc(time.Duration(ms)*time.Millisecond, func() { fyne.Do(a.Quit) })
		return
	}
	a.Quit()
}

func main() {
	a := app.New()
	w := a.NewWindow("Bench")
	label := widget.NewLabel("Hello, World!")
	button := widget.NewButton("Quit", a.Quit)
	w.SetContent(container.NewStack(container.NewVBox(label, button), firstPaint(func() {
		fmt.Printf("window=%s\nlabel=%s\nbutton=%s\n", w.Title(), label.Text, button.Text)
		os.Stdout.Sync()
		finish(a)
	})))
	w.Resize(fyne.NewSize(480, 320))
	w.Show()
	a.Run()
}
