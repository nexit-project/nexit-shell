// Package orchestrator is appd: org.klara.Apps1 on the session bus, the
// catalog of AppImages and the running ones.
package orchestrator

import (
	"context"
	"encoding/json"
	"log"
	"path/filepath"
	"slices"
	"strings"
	"sync"
	"time"

	"github.com/godbus/dbus/v5"

	"klara/pod/internal/appimage"
	"klara/pod/internal/bus"
	"klara/pod/internal/catalog"
	"klara/pod/internal/launcher"
)

type Config struct {
	AppsDir    string   // ~/Applications
	SystemDirs []string // /opt/ShellApps
	CacheDir   string   // ~/.cache/shell
	RuntimeDir string   // $XDG_RUNTIME_DIR/shell
}

const (
	Name = "org.klara.Apps1"
	Path = "/org/klara/Apps1"
)

// AppItem is a catalog item with its live state.
type AppItem struct {
	catalog.Item
	IsRunning      bool                `json:"is_running"`
	RunningWindows []int64             `json:"running_windows"`
	Instances      []launcher.Instance `json:"instances"`
}

type window struct{ pkg, instance string }

type Service struct {
	cat *catalog.Catalog
	run *launcher.Launcher
	cfg Config

	mu      sync.Mutex
	svc     *bus.Service
	windows map[int64]window
	opts    map[string]launcher.Options // per instance, to retry
	early   map[string]launcher.Exit    // ended before launch() announced them
	known   map[string]bool             // announced instances
}

func New(cfg Config) (*Service, error) {
	s := &Service{cfg: cfg, windows: map[int64]window{}, opts: map[string]launcher.Options{},
		early: map[string]launcher.Exit{}, known: map[string]bool{}}
	var err error
	if s.run, err = launcher.New(filepath.Join(cfg.CacheDir, "run"), filepath.Join(cfg.CacheDir, "logs"),
		filepath.Join(cfg.RuntimeDir, "instances"), s.exited); err != nil {
		return nil, err
	}
	s.cat, err = catalog.New(cfg.AppsDir, cfg.SystemDirs, filepath.Join(cfg.CacheDir, "apps"), s.catalogChanged)
	return s, err
}

// Run serves on conn until ctx ends. Apps keep running after it.
func (s *Service) Run(ctx context.Context, conn *dbus.Conn) error {
	s.mu.Lock()
	s.run.Recover()
	for _, i := range s.run.Instances("") {
		s.known[i.InstanceID] = true
	}
	s.mu.Unlock()
	svc, err := bus.NewService(ctx, conn, Name, Path, s.methods(), map[string][]string{
		"AppRegistered": {"a{sv}"}, "AppUpdated": {"a{sv}"}, "AppRemoved": {"s"}, "AppInvalid": {"s", "s", "s"},
		"Installing": {"s", "s", "x", "x"}, "InstallFinished": {"s", "b"},
		"Starting": {"s"}, "Bound": {"a{sv}"}, "LaunchFailed": {"a{sv}"}, "Exited": {"a{sv}"},
	})
	if err != nil {
		return err
	}
	s.mu.Lock()
	s.svc = svc
	s.mu.Unlock()
	ctx, cancel := context.WithCancel(ctx)
	defer cancel()
	watch := make(chan error, 1)
	go func() {
		err := s.cat.Watch(ctx)
		if ctx.Err() == nil {
			watch <- bus.Errorf("watch_failed", "%v", err)
			cancel()
		}
	}()
	err = svc.Run(ctx, nil)
	select {
	case err = <-watch:
	default:
	}
	return err
}

func (s *Service) emit(signal string, args ...any) {
	s.mu.Lock()
	svc := s.svc
	s.mu.Unlock()
	if svc != nil { // whoever connects later calls List
		svc.Emit(signal, args...)
	}
}

func (s *Service) catalogChanged(e catalog.Event) {
	switch e.Kind {
	case "invalid":
		log.Printf("%s: %v", e.Item.FileName, e.Err)
		be := bus.AsError(e.Err)
		s.emit("AppInvalid", e.Item.FilePath, be.Code, be.Message)
	case "removed":
		s.emit("AppRemoved", e.Item.PackageID)
	default:
		log.Printf("%s %s %s", e.Kind, e.Item.PackageID, e.Item.Version)
		signal := "AppUpdated"
		if e.Kind == "registered" {
			signal = "AppRegistered"
		}
		s.emit(signal, bus.Dict(s.item(e.Item)))
	}
}

func (s *Service) item(it catalog.Item) AppItem {
	out := AppItem{Item: it, RunningWindows: []int64{}, Instances: s.run.Instances(it.PackageID)}
	out.IsRunning = len(out.Instances) > 0
	s.mu.Lock()
	for id, w := range s.windows {
		if w.pkg == it.PackageID {
			out.RunningWindows = append(out.RunningWindows, id)
		}
	}
	s.mu.Unlock()
	slices.Sort(out.RunningWindows)
	return out
}

type dict = map[string]dbus.Variant

func (s *Service) methods() map[string]bus.Method {
	return map[string]bus.Method{
		"List": {Apps: true, Run: func(context.Context) ([]dict, error) {
			items := []dict{}
			for _, it := range s.cat.List() {
				items = append(items, bus.Dict(s.item(it)))
			}
			return items, nil
		}},
		"Install":   {Run: s.install},
		"Launch":    {Run: s.launchCall},
		"Stop":      {Run: s.stop},
		"Uninstall": {Run: s.uninstall},
		// From the shell: which windows an instance has.
		"WindowOpened": {Run: func(_ context.Context, id int64, pkg, instance string) error {
			s.mu.Lock()
			defer s.mu.Unlock()
			s.windows[id] = window{pkg, instance}
			return nil
		}},
		"WindowClosed": {Run: func(_ context.Context, id int64) error {
			s.mu.Lock()
			defer s.mu.Unlock()
			delete(s.windows, id)
			return nil
		}},
	}
}

func (s *Service) install(ctx context.Context, path string, replace bool) (dict, error) {
	var id string
	it, err := s.cat.Install(ctx, path, replace, func(m appimage.Metadata, done, total int64) {
		id = m.PackageID
		s.emit("Installing", id, m.Name, done, total)
	})
	if id != "" { // whatever came of it
		s.emit("InstallFinished", id, err == nil)
	}
	if err != nil {
		return nil, err
	}
	return bus.Dict(s.item(it)), nil
}

func (s *Service) launchCall(_ context.Context, pkg string, options dict) (instance, cgroup string, err error) {
	var o launcher.Options
	if err := bus.Decode(options, &o); err != nil {
		return "", "", err
	}
	it, ok := s.cat.Get(pkg)
	if !ok {
		return "", "", bus.Errorf("not_found", "%s is not installed", pkg)
	}
	i, err := s.launch(it, o)
	return i.InstanceID, i.Cgroup, err
}

func (s *Service) uninstall(ctx context.Context, pkg string, force bool) error {
	if _, ok := s.cat.Get(pkg); !ok {
		return bus.Errorf("not_found", "%s is not installed", pkg)
	}
	if len(s.run.Instances(pkg)) > 0 {
		if err := s.stop(ctx, pkg, "", force); err != nil {
			return err
		}
	}
	return s.cat.Uninstall(ctx, pkg)
}

func (s *Service) launch(it catalog.Item, o launcher.Options) (launcher.Instance, error) {
	s.emit("Starting", it.PackageID)
	i, err := s.run.Launch(it, o)
	if err != nil {
		e := bus.AsError(err)
		s.emit("LaunchFailed", bus.Dict(map[string]any{"package_id": it.PackageID, "reason": e.Code, "detail": e.Message}))
		return i, err
	}
	s.mu.Lock()
	s.opts[i.InstanceID] = o
	s.mu.Unlock()
	s.emit("Bound", bus.Dict(i)) // whose cgroup this is
	// A very short-lived app may have ended already; announce in order.
	s.mu.Lock()
	s.known[i.InstanceID] = true
	e, ended := s.early[i.InstanceID]
	delete(s.early, i.InstanceID)
	s.mu.Unlock()
	if ended {
		s.report(e)
	}
	return i, nil
}

func (s *Service) exited(e launcher.Exit) {
	s.mu.Lock()
	if !s.known[e.InstanceID] {
		s.early[e.InstanceID] = e
		s.mu.Unlock()
		return
	}
	s.mu.Unlock()
	s.report(e)
}

// quickFailure: an app that fails this soon, without a window, did not start.
const quickFailure = 15 * time.Second

func (s *Service) report(e launcher.Exit) {
	s.mu.Lock()
	hadWindow := false
	for id, w := range s.windows {
		if w.instance == e.InstanceID {
			hadWindow = true
			delete(s.windows, id)
		}
	}
	opts, canRetry := s.opts[e.InstanceID]
	delete(s.opts, e.InstanceID)
	delete(s.known, e.InstanceID)
	s.mu.Unlock()
	failed := e.Code != nil && *e.Code != 0 && !e.Requested && !hadWindow && e.Uptime < quickFailure
	log.Printf("%s/%s exited (code %s)", e.PackageID, e.InstanceID, codeText(e.Code))
	if failed {
		reason := "exited"
		if e.Mode == launcher.ModeFuse && mountFailed(e.Tail) {
			reason = "fuse_unavailable"
			// The check said FUSE works, the runtime disagrees: extract, once.
			if it, ok := s.cat.Get(e.PackageID); ok && canRetry {
				s.emit("Exited", bus.Dict(e))
				opts.Extract = true
				log.Printf("%s: mounting failed, extracting instead", e.PackageID)
				s.launch(it, opts) // reports its own failure
				return
			}
		}
		s.emit("LaunchFailed", bus.Dict(map[string]any{"package_id": e.PackageID, "instance_id": e.InstanceID,
			"reason": reason, "detail": e.Tail, "exit_code": e.Code, "log": e.Log}))
	}
	s.emit("Exited", bus.Dict(e))
}

// mountFailed recognises the AppImage runtimes' own messages, not just any
// mention of FUSE by the app.
func mountFailed(log string) bool {
	for _, m := range []string{"AppImages require FUSE", "Cannot mount AppImage", "libfuse.so.2", "fusermount"} {
		if strings.Contains(log, m) {
			return true
		}
	}
	return false
}

func codeText(c *int) string {
	if c == nil {
		return "unknown"
	}
	b, _ := json.Marshal(*c)
	return string(b)
}

func (s *Service) stop(ctx context.Context, pkg, iid string, force bool) error {
	var ids []string
	for _, i := range s.run.Instances(pkg) {
		if iid == "" || i.InstanceID == iid {
			ids = append(ids, i.InstanceID)
		}
	}
	if pkg == "" || len(ids) == 0 {
		return bus.Errorf("not_running", "%s is not running", pkg)
	}
	errs := make(chan error, len(ids))
	for _, id := range ids {
		go func() { errs <- s.run.Stop(ctx, id, force) }()
	}
	var first error
	for range ids {
		if err := <-errs; err != nil && bus.AsError(err).Code != "not_running" && first == nil {
			first = err
		}
	}
	return first
}
