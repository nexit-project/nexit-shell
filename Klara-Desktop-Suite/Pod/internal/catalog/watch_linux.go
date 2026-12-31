package catalog

import (
	"os"

	"golang.org/x/sys/unix"
)

// watcher tells when something changes in the folders (inotify).
type watcher struct {
	fd  int
	f   *os.File
	buf [64 << 10]byte
}

func newWatcher() (*watcher, error) {
	fd, err := unix.InotifyInit1(unix.IN_CLOEXEC | unix.IN_NONBLOCK)
	if err != nil {
		return nil, err
	}
	return &watcher{fd: fd, f: os.NewFile(uintptr(fd), "inotify")}, nil // uses the runtime poller
}

func (w *watcher) add(dir string) error {
	_, err := unix.InotifyAddWatch(w.fd, dir, unix.IN_CLOSE_WRITE|unix.IN_MOVED_TO|unix.IN_MOVED_FROM|unix.IN_DELETE|unix.IN_ATTRIB|
		unix.IN_DELETE_SELF|unix.IN_MOVE_SELF|unix.IN_ONLYDIR)
	return err
}

func (w *watcher) wait() error {
	_, err := w.f.Read(w.buf[:])
	return err
}

func (w *watcher) Close() error { return w.f.Close() }
