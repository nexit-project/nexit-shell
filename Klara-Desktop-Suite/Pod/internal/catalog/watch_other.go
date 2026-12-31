//go:build !linux

package catalog

import (
	"fmt"
	"os"
	"slices"
	"strings"
	"sync"
	"time"
)

// watcher looks at the folders every two seconds. kqueue would need every
// file open to notice that a copy has ended.
type watcher struct {
	mu     sync.Mutex
	dirs   []string
	seen   map[string]string
	closed chan struct{}
}

func newWatcher() (*watcher, error) {
	return &watcher{seen: map[string]string{}, closed: make(chan struct{})}, nil
}

func (w *watcher) add(dir string) error {
	_, err := os.Stat(dir)
	w.mu.Lock()
	defer w.mu.Unlock()
	if !slices.Contains(w.dirs, dir) {
		w.dirs = append(w.dirs, dir)
	}
	w.seen[dir] = listing(dir)
	return err
}

func (w *watcher) wait() error {
	tick := time.NewTicker(2 * time.Second)
	defer tick.Stop()
	for {
		select {
		case <-w.closed:
			return os.ErrClosed
		case <-tick.C:
		}
		if w.changed() {
			return nil
		}
	}
}

func (w *watcher) changed() (any bool) {
	w.mu.Lock()
	defer w.mu.Unlock()
	for _, d := range w.dirs {
		if now := listing(d); now != w.seen[d] {
			w.seen[d], any = now, true
		}
	}
	return
}

func (w *watcher) Close() error {
	close(w.closed)
	return nil
}

func listing(dir string) string {
	list, err := os.ReadDir(dir)
	if err != nil {
		return "missing"
	}
	var b strings.Builder
	for _, e := range list {
		if i, err := e.Info(); err == nil {
			fmt.Fprintf(&b, "%q %d %d %v\n", e.Name(), i.Size(), i.ModTime().UnixNano(), i.Mode())
		}
	}
	return b.String()
}
