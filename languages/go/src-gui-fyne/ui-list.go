// Task: ui-list - fill a Fyne list with every line of a file, select and show the middle item,
// wait for the paint, read the control back and exit.
//
// Third-party variant gui-fyne: widget.List, Fyne's standard list control. It is virtual by
// design: the list asks its Length, CreateItem and UpdateItem callbacks for the rows it shows (the
// same model as an AppKit NSTableView data source, which the task allows). The values are read
// back through the control: Length() for the count, and UpdateItem into a fresh row template for
// an item's text; the selected index comes from the list's OnSelected callback.
//
// Paint as in ui-window.go: a transparent canvas.Raster whose generator the GL painter calls while
// painting. List.ScrollTo needs the list's laid-out height (before that it stops one row short,
// with the item just above the view), so the item is selected before the window is shown,
// scrolled to once the first frame has been painted, and read back after the frame that paints
// the scrolled list (the raster is refreshed, so its generator runs again in that frame).
package main

import (
	"bufio"
	"fmt"
	"image"
	"os"
	"strconv"
	"strings"
	"sync"
	"time"

	"fyne.io/fyne/v2"
	"fyne.io/fyne/v2/app"
	"fyne.io/fyne/v2/canvas"
	"fyne.io/fyne/v2/container"
	"fyne.io/fyne/v2/widget"
)

// paints signals paints: the function given to after runs once, after the next frame that paints
// the transparent raster stacked over the content.
type paints struct {
	mu     sync.Mutex
	next   func()
	raster *canvas.Raster
}

func newPaints() *paints {
	p := &paints{}
	p.raster = canvas.NewRaster(func(w, h int) image.Image {
		p.mu.Lock()
		f := p.next
		p.next = nil
		p.mu.Unlock()
		if f != nil {
			go fyne.Do(f)
		}
		return image.NewNRGBA(image.Rect(0, 0, 1, 1))
	})
	return p
}

func (p *paints) after(f func()) {
	p.mu.Lock()
	p.next = f
	p.mu.Unlock()
	p.raster.Refresh() // repaint the raster in the next frame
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
	data, err := os.ReadFile(os.Args[1])
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
	items := strings.Split(strings.TrimSuffix(string(data), "\n"), "\n")

	a := app.New()
	w := a.NewWindow("Bench List")
	list := widget.NewList(
		func() int { return len(items) },
		func() fyne.CanvasObject { return widget.NewLabel("Item 000000 template") },
		func(i widget.ListItemID, o fyne.CanvasObject) { o.(*widget.Label).SetText(items[i]) })
	selected := -1
	list.OnSelected = func(i widget.ListItemID) { selected = i }
	mid := len(items) / 2
	list.Select(mid)

	text := func(i int) string { // an item's text, through the list's own row callbacks
		row := list.CreateItem()
		list.UpdateItem(i, row)
		return row.(*widget.Label).Text
	}
	p := newPaints()
	p.after(func() { // first paint: the list now has its size
		list.ScrollTo(mid)
		p.after(func() { // the scrolled list has been painted
			n := list.Length()
			out := bufio.NewWriter(os.Stdout)
			fmt.Fprintf(out, "items=%d\nfirst=%s\nlast=%s\nselected=%s\n", n, text(0), text(n-1), text(selected))
			out.Flush()
			finish(a)
		})
	})
	w.SetContent(container.NewStack(list, p.raster))
	w.Resize(fyne.NewSize(480, 640))
	w.Show()
	a.Run()
}
